import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart';

import 'file_utils.dart' show stripHtml;
import 'l10n.dart';

/// 所有网络操作的最长等待时间，避免弱网下无限转圈。
const Duration kMailTimeout = Duration(seconds: 40);

/// 根据端口推断正确的加密方式。
///
/// 993 / 465 / 995 属于「隐式 SSL」：TCP 连接一建立就必须进行 TLS 握手，
/// 不能用 STARTTLS 升级，否则服务器一直等待 TLS ClientHello、客户端却发
/// 明文命令，最终表现为连接超时（TimeoutException）。
/// 587 / 143 / 25 等端口先以明文连接，再用 STARTTLS 升级到加密。
SocketType socketTypeForPort(int port) =>
    (port == 993 || port == 465 || port == 995)
        ? SocketType.ssl
        : SocketType.starttls;

/// 底层 IMAP 登录探测结果。
///
/// enough_mail 2.1.1 在 LOGIN 被服务器拒绝时，异常 message 恒为 null
/// （CommandTask.parse 不写 details，CapabilityParser 失败时也不写），
/// 导致用户只看到 "null: null"。这里用 dart:io 直接读服务器原始响应，
/// 拿到真实原因。只用于诊断，不替代 MailClient 的正常收发连接。
class ImapProbeResult {
  /// 服务器是否返回 LOGIN OK
  final bool ok;
  /// 服务器返回的原始响应行（如 'a001 NO [AUTHENTICATIONFAILED] ...'）
  final String raw;
  /// 网络层/解析层异常（非服务器拒绝）
  final String? error;

  ImapProbeResult({required this.ok, required this.raw, this.error});
}

/// 用底层安全 socket 直接登录 IMAP，返回服务器原始响应文本。
///
/// 完全不依赖 enough_mail 的异常封装，因此能拿到被它吞掉的错误详情。
Future<ImapProbeResult> probeImapLogin({
  required String host,
  required int port,
  required String email,
  required String password,
}) async {
  SecureSocket socket;
  try {
    socket = await SecureSocket.connect(host, port, timeout: kMailTimeout);
  } catch (e) {
    return ImapProbeResult(ok: false, raw: '', error: e.toString());
  }

  final greeting = Completer<void>();
  final result = Completer<String>();
  var pending = '';

  void handleLine(String line) {
    final upper = line.toUpperCase();
    if (line.startsWith('*') && !greeting.isCompleted) {
      greeting.complete();
    }
    if (upper.startsWith('A001 OK') ||
        upper.startsWith('A001 NO') ||
        upper.startsWith('A001 BAD')) {
      if (!result.isCompleted) result.complete(line);
    }
  }

  socket.listen(
    (data) {
      pending += String.fromCharCodes(data);
      while (true) {
        final idx = pending.indexOf('\r\n');
        if (idx < 0) break;
        final line = pending.substring(0, idx);
        pending = pending.substring(idx + 2);
        handleLine(line);
      }
    },
    onError: (Object e, StackTrace s) {
      if (!result.isCompleted) result.completeError(e, s);
    },
    onDone: () {
      if (!result.isCompleted) result.complete('');
    },
    cancelOnError: false,
  );

  try {
    await greeting.future.timeout(kMailTimeout);
    socket.write('a001 LOGIN "$email" "$password"\r\n');
    final line = await result.future.timeout(kMailTimeout);
    return ImapProbeResult(
      ok: line.toUpperCase().startsWith('A001 OK'),
      raw: line,
    );
  } catch (e) {
    return ImapProbeResult(ok: false, raw: '', error: e.toString());
  } finally {
    try {
      socket.destroy();
    } catch (_) {}
  }
}

/// 真实邮箱内核服务。
///
/// 基于 IMAP 收信 + SMTP 发信，屏蔽底层细节，向 UI 层提供简洁的异步接口。
/// 每个邮箱账号对应一个 [MailClient]，连接建立后复用，支持断线自动重连。
class MailService {
  final Map<String, MailClient> _clients = {};
  final Map<String, DateTime> _lastConnect = {};
  bool _logEnabled = false;

  void setLogging(bool enabled) => _logEnabled = enabled;

  MailAccount _buildAccount({
    required String email,
    required String password,
    required String imapHost,
    required int imapPort,
    required String smtpHost,
    required int smtpPort,
  }) {
    final domain = email.contains('@') ? email.split('@').last : 'enough.de';
    return MailAccount.fromManualSettings(
      'Amail',
      email,
      imapHost,
      smtpHost,
      password,
      incomingPort: imapPort,
      outgoingPort: smtpPort,
      incomingSocketType: socketTypeForPort(imapPort),
      outgoingSocketType: socketTypeForPort(smtpPort),
      outgoingClientDomain: domain,
    );
  }

  MailClient _clientFor({
    required String email,
    required String password,
    required String imapHost,
    required int imapPort,
    required String smtpHost,
    required int smtpPort,
  }) {
    var client = _clients[email];
    if (client == null) {
      final account = _buildAccount(
        email: email,
        password: password,
        imapHost: imapHost,
        imapPort: imapPort,
        smtpHost: smtpHost,
        smtpPort: smtpPort,
      );
      // 国内邮箱（163/126/yeah 等）要求客户端登录后上报 IMAP ID，
      // 否则会以 "Unsafe Login" 拒绝。enough_mail 支持登录后自动发送。
      final clientId = Id(
        name: 'Amail',
        version: '2.0.1',
        vendor: 'Amail',
        os: 'Android',
        supportUrl: 'https://github.com/',
      );
      client = MailClient(
        account,
        isLogEnabled: _logEnabled,
        clientId: clientId,
      );
      _clients[email] = client;
    }
    return client;
  }

  /// 使用真实服务器验证账号凭据。成功返回，失败抛出异常。
  Future<void> verifyAccount({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
  }) async {
    // 先用底层探测拿到服务器的原始 LOGIN 响应。
    // enough_mail 2.1.1 会把拒绝原因吞成 null，这里保留原文用于诊断。
    final probe = await probeImapLogin(
      host: imapHost,
      port: imapPort,
      email: email,
      password: password,
    );
    if (probe.error != null) {
      // 网络层 / TLS 握手失败：抛给上层翻译
      throw probe.error!;
    }
    if (!probe.ok) {
      // 服务器明确拒绝了登录：抛带原文的字符串，让 describeMailError 翻译
      throw probe.raw.isNotEmpty ? probe.raw : tr('服务器拒绝登录（无详细信息）');
    }

    // 探测通过，再走 enough_mail 建立正常收发连接。
    final client = _clientFor(
      email: email,
      password: password,
      imapHost: imapHost,
      imapPort: imapPort,
      smtpHost: smtpHost,
      smtpPort: smtpPort,
    );
    if (!client.isConnected) {
      await client.connect().timeout(kMailTimeout);
    }
    await client.selectInbox().timeout(kMailTimeout);
    _lastConnect[email] = DateTime.now();
  }

  /// 从 IMAP 服务器拉取收件箱 recent 邮件，转换为原始邮件数据。
  Future<List<RawMail>> fetchInbox({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    int count = 40,
  }) async {
    final client = _clientFor(
      email: email,
      password: password,
      imapHost: imapHost,
      imapPort: imapPort,
      smtpHost: smtpHost,
      smtpPort: smtpPort,
    );
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.selectInbox().timeout(kMailTimeout);
    final messages = await client.fetchMessages(
      count: count,
      fetchPreference: FetchPreference.fullWhenWithinSize,
    ).timeout(kMailTimeout);
    return messages.map(RawMail.fromMime).toList();
  }

  /// 下载某个附件的二进制内容。
  /// [message] 必须是拉取时保留的原始邮件对象，[fetchId] 为附件片段的标识。
  Future<List<int>> fetchAttachmentBytes({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required MimeMessage message,
    required String fetchId,
  }) async {
    final client = _clientFor(
      email: email, password: password, imapHost: imapHost, imapPort: imapPort,
      smtpHost: smtpHost, smtpPort: smtpPort,
    );
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.selectInbox().timeout(kMailTimeout);
    final part = await client.fetchMessagePart(message, fetchId).timeout(kMailTimeout);
    final data = part.mimeData;
    if (data == null) return const [];
    final encoding = part.getHeaderValue('content-transfer-encoding');
    return data.decodeBinary(encoding);
  }

  /// 通过 SMTP 真实发送一封邮件，可附带本地文件。
  Future<void> sendMail({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required String to,
    required String subject,
    required String body,
    List<String> attachmentPaths = const [],
  }) async {
    final client = _clientFor(
      email: email,
      password: password,
      imapHost: imapHost,
      imapPort: imapPort,
      smtpHost: smtpHost,
      smtpPort: smtpPort,
    );

    final builder = MessageBuilder()
      ..from = [MailAddress(null, email)]
      ..to = [MailAddress(null, to)]
      ..subject = subject
      ..addTextPlain(body.isEmpty ? ' ' : body);

    for (final path in attachmentPaths) {
      final file = File(path);
      if (await file.exists()) {
        await builder.addFile(file, MediaSubtype.applicationOctetStream.mediaType);
      }
    }

    final mime = builder.buildMimeMessage();
    // 确保 outgoing 已连接：connect() 会同时建立收/发通道
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.sendMessage(mime).timeout(kMailTimeout);
  }

  /// 标记已读同步到服务器（尽力而为，失败不阻断 UI）。
  Future<void> markSeen({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required int uid,
  }) async {
    try {
      final client = _clientFor(
        email: email, password: password, imapHost: imapHost, imapPort: imapPort,
        smtpHost: smtpHost, smtpPort: smtpPort,
      );
      if (!client.isConnected) await client.connect().timeout(kMailTimeout);
      await client.selectInbox().timeout(kMailTimeout);
      await client.markSeen(MessageSequence.fromId(uid, isUid: true));
    } catch (_) {}
  }

  /// 标记/取消星标同步到服务器。
  Future<void> setStarred({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required int uid,
    required bool starred,
  }) async {
    try {
      final client = _clientFor(
        email: email, password: password, imapHost: imapHost, imapPort: imapPort,
        smtpHost: smtpHost, smtpPort: smtpPort,
      );
      if (!client.isConnected) await client.connect().timeout(kMailTimeout);
      await client.selectInbox().timeout(kMailTimeout);
      if (starred) {
        await client.markFlagged(MessageSequence.fromId(uid, isUid: true));
      } else {
        await client.markUnflagged(MessageSequence.fromId(uid, isUid: true));
      }
    } catch (_) {}
  }

  /// 删除邮件：移动到服务器回收站（可恢复），不做永久删除。
  Future<void> deleteMail({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required MimeMessage message,
  }) async {
    final client = _clientFor(
      email: email, password: password, imapHost: imapHost, imapPort: imapPort,
      smtpHost: smtpHost, smtpPort: smtpPort,
    );
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.listMailboxes().timeout(kMailTimeout);
    await client.moveMessageToFlag(message, MailboxFlag.trash).timeout(kMailTimeout);
  }

  /// 把邮件从服务器回收站恢复到收件箱。
  Future<void> restoreMail({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required MimeMessage message,
  }) async {
    final client = _clientFor(
      email: email, password: password, imapHost: imapHost, imapPort: imapPort,
      smtpHost: smtpHost, smtpPort: smtpPort,
    );
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.listMailboxes().timeout(kMailTimeout);
    await client.moveMessageToInbox(message).timeout(kMailTimeout);
  }

  /// 订阅某账号的 IMAP IDLE 实时推送：服务器支持 IDLE 时，新邮件到达会秒级回调。
  /// [onNewMail] 收到新邮件的原始 MIME 对象。返回订阅对象，调用方在退出时 cancel。
  /// 内部用 MailClient.startPolling()，它在支持 IDLE 的服务器上走 IDLE 长连接，
  /// 否则退化为定时轮询；因此无论服务器是否支持 IDLE 都能工作。
  Future<StreamSubscription<MailEvent>?> listenForNewMail({
    required String email,
    required String password,
    required String imapHost,
    int imapPort = 993,
    required String smtpHost,
    int smtpPort = 465,
    required void Function(MimeMessage message) onNewMail,
  }) async {
    final client = _clientFor(
      email: email, password: password, imapHost: imapHost, imapPort: imapPort,
      smtpHost: smtpHost, smtpPort: smtpPort,
    );
    if (!client.isConnected) await client.connect().timeout(kMailTimeout);
    await client.selectInbox().timeout(kMailTimeout);
    final sub = client.eventBus.on<MailLoadEvent>().listen((event) {
      onNewMail(event.message);
    });
    await client.startPolling();
    return sub;
  }

  /// 停止某账号的 IDLE 实时推送（保留连接，供收发信复用）。
  Future<void> stopListening(String email) async {
    final client = _clients[email];
    if (client != null) {
      try { await client.stopPolling(); } catch (_) {}
    }
  }

  /// 断开并移除某个账号的连接。
  Future<void> disconnect(String email) async {
    final client = _clients.remove(email);
    if (client != null) {
      try {
        await client.disconnect();
      } catch (_) {}
    }
    _lastConnect.remove(email);
  }

  Future<void> disconnectAll() async {
    for (final email in List<String>.from(_clients.keys)) {
      await disconnect(email);
    }
  }
}

/// 把邮件 HTML 里的 cid: 内嵌图片替换为 data URI，使富文本渲染器能直接显示。
///
/// 例如 <img src="cid:abc123"> 中 abc123 对应某个 MIME part 的 Content-ID。
/// 远程 http(s) 图片无需处理，渲染器可直接加载。
String _inlineCidImages(String html, MimeMessage m) {
  // 普通字符串：排除引号、空白和 '>'；反斜杠需转义。
  final matches = RegExp("cid:([^\\\"'\\s>]+)", caseSensitive: false).allMatches(html).toList();
  if (matches.isEmpty) return html;

  // 建立 Content-ID -> data URI 映射
  final Map<String, String> cidToData = {};
  for (final part in m.allPartsFlat) {
    final cidHeader = part.getHeaderValue('content-id');
    if (cidHeader == null || cidHeader.isEmpty) continue;
    final bytes = part.decodeContentBinary();
    if (bytes == null || bytes.isEmpty) continue;
    final ct = part.getHeaderValue('content-type') ?? 'image/png';
    final mimeType = ct.split(';').first.trim().replaceAll('"', '');
    final dataUri = 'data:$mimeType;base64,${base64Encode(bytes)}';
    // 同时登记带尖括号和不带尖括号两种形式
    cidToData[cidHeader.toLowerCase()] = dataUri;
    final stripped = cidHeader.replaceAll('<', '').replaceAll('>', '').toLowerCase();
    cidToData[stripped] = dataUri;
  }

  var result = html;
  for (final match in matches) {
    final key = match.group(1) ?? '';
    final uri = cidToData[key.toLowerCase()] ?? cidToData['<$key>'.toLowerCase()];
    if (uri != null) {
      result = result.replaceAll(match.group(0) ?? '', uri);
    }
  }
  return result;
}

/// 从服务器拉取的邮件原始数据（不含本地状态）。
class RawMail {
  final int? uid;
  final String from;
  final String fromAddr;
  final String subject;
  final String body;
  /// 邮件 HTML 原文（富文本，含图片/排版）。无 HTML 时为空。
  final String htmlBody;
  final DateTime date;
  final List<String> attachments;
  final bool isRead;
  final bool isFlagged;

  /// 原始邮件对象（仅内存，用于附件下载与服务器标记操作）。
  final MimeMessage? source;

  /// 附件文件名 → 片段 fetchId 的映射，用于按需下载附件。
  final Map<String, String> attachmentIds;

  RawMail({
    this.uid,
    required this.from,
    required this.fromAddr,
    required this.subject,
    required this.body,
    this.htmlBody = '',
    required this.date,
    this.attachments = const [],
    this.isRead = false,
    this.isFlagged = false,
    this.source,
    this.attachmentIds = const {},
  });

  factory RawMail.fromMime(MimeMessage m) {
    final fromAddr = m.fromEmail ?? '';
    final fromName = (m.from != null && m.from!.isNotEmpty)
        ? (m.from!.first.personalName ?? fromAddr)
        : fromAddr;
    final subject = m.decodeSubject() ?? tr('(无主题)');
    final plain = m.decodeTextPlainPart();
    final html = m.decodeTextHtmlPart();
    // 保留 HTML 原文（含图片/排版），详情页用它渲染富文本。
    // cid 内嵌图片转成 data URI，远程图片保持原 URL 由渲染器加载。
    final htmlBody = (html != null && html.isNotEmpty)
        ? _inlineCidImages(html, m)
        : '';
    // 纯文本用于列表预览与 AI 分析：有纯文本用纯文本，否则从 HTML 提取。
    final text = plain ??
        (html != null && html.isNotEmpty
            ? stripHtml(html)
            : (m.decodeContentText() ?? ''));
    final infos = m.findContentInfo(disposition: ContentDisposition.attachment);
    final attachments = <String>[];
    final attachmentIds = <String, String>{};
    for (final c in infos) {
      final name = c.fileName ?? '';
      if (name.isEmpty) continue;
      attachments.add(name);
      attachmentIds[name] = c.fetchId;
    }
    return RawMail(
      uid: m.uid,
      from: fromName,
      fromAddr: fromAddr,
      subject: subject,
      body: text,
      htmlBody: htmlBody,
      date: m.decodeDate() ?? DateTime.now(),
      attachments: attachments,
      isRead: m.isSeen,
      isFlagged: m.isFlagged,
      source: m,
      attachmentIds: attachmentIds,
    );
  }
}
