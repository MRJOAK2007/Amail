import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:enough_mail/enough_mail.dart' show MimeMessage;
import 'mail_service.dart';
import 'file_utils.dart';
import 'mail_html_view.dart';
import 'notification_service.dart' as notify;
import 'l10n.dart';
import 'theme_engine.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 任何构建异常降级为可读错误占位，避免整 App 闪退（release 默认灰屏后会退出）。
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Text(
            trf('内容显示异常：{0}', [details.exceptionAsString()]),
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
        ),
      ),
    );
  };
  final prefs = await SharedPreferences.getInstance();
  appLanguageNotifier.value = prefs.getString(kLanguagePref) ?? 'system';
  final themeNotifier = ValueNotifier<ThemeMode>(_loadThemeMode(prefs));
  final seedColor = prefs.getInt(_kSeedColor);
  if (seedColor != null) seedColorNotifier.value = Color(seedColor);
  colorStyleNotifier.value = colorStyleFromName(prefs.getString(kColorStylePref));
  amoledNotifier.value = prefs.getBool(_kAmoled) ?? false;
  // 初始化通知渠道与后台轮询（失败不影响主流程）。
  try {
    await notify.initNotifications();
    if (prefs.getBool(notify.kNotifyEnabledPref) ?? false) {
      await notify.setBackgroundCheckEnabled(true);
    }
  } catch (_) {}
  runApp(AmailApp(prefs: prefs, themeNotifier: themeNotifier));
}

const String appName = 'Amail';
const String appVersion = '1.0.3';
const String githubUrl = 'https://github.com/MRJOAK2007/Amail';
const String _kThemeMode = 'theme_mode';
const String _kSeedColor = 'theme_seed_color';
const String _kAmoled = 'theme_amoled';

// Google Material You 风格主色
const Color gBlue = Color(0xFF1A73E8);
const Color gBlueDark = Color(0xFF8AB4F8);
const Color gRed = Color(0xFFEA4335);
const Color gGreen = Color(0xFF34A853);
const Color gYellow = Color(0xFFFBBC04);

/// 主题种子色（Material You 动态取色）与纯黑 AMOLED 开关。
/// 主题设置页修改后通知整个 App 重建配色。
final ValueNotifier<Color> seedColorNotifier = ValueNotifier<Color>(gBlue);
final ValueNotifier<bool> amoledNotifier = ValueNotifier<bool>(false);

/// 可选主题色（种子色），第一项为默认蓝。
/// 只保留三个预置色，第四个位置是调色板，任意颜色都能自定义。
const List<Color> kThemeSeedColors = [
  Color(0xFF1A73E8), // 蓝
  Color(0xFF6750A4), // 紫
  Color(0xFFC5221F), // 红
];

/// 解析十六进制颜色（如 `#C5221F`、`1A73E8`），格式不正确时返回 null。
Color? parseHexColor(String input) {
  var s = input.trim();
  if (s.startsWith('#')) s = s.substring(1);
  if (s.length != 6 || !RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(s)) return null;
  return Color(int.parse('FF$s', radix: 16));
}

/// 颜色转 6 位大写十六进制（不带 #），用于调色板里的颜色值显示。
String colorToHex(Color color) {
  final v = color.value & 0xFFFFFF;
  return v.toRadixString(16).toUpperCase().padLeft(6, '0');
}

ThemeMode _loadThemeMode(SharedPreferences prefs) {
  final idx = prefs.getInt(_kThemeMode);
  if (idx == null || idx < 0 || idx > 2) return ThemeMode.system;
  return ThemeMode.values[idx];
}

void _saveThemeMode(SharedPreferences prefs, ThemeMode mode) {
  prefs.setInt(_kThemeMode, mode.index);
}

class AmailApp extends StatelessWidget {
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;

  const AmailApp({Key? key, required this.prefs, required this.themeNotifier}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, mode, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: seedColorNotifier,
          builder: (context, seed, _) {
            return ValueListenableBuilder<AmailColorStyle>(
              valueListenable: colorStyleNotifier,
              builder: (context, colorStyle, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: amoledNotifier,
                  builder: (context, amoled, _) {
                    return ValueListenableBuilder<String>(
                      valueListenable: appLanguageNotifier,
                      builder: (context, _, __) => MaterialApp(
                        title: appName,
                        debugShowCheckedModeBanner: false,
                        themeMode: mode,
                        theme: _buildTheme(Brightness.light, seed, colorStyle, amoled),
                        darkTheme: _buildTheme(Brightness.dark, seed, colorStyle, amoled),
                        // 界面文字由 tr() 按当前语言返回；这里同时让系统控件（对话框按钮、输入法提示等）跟随语言。
                        locale: resolvedLocale(),
                        supportedLocales: const [Locale('zh'), Locale('en')],
                        localizationsDelegates: const [
                          GlobalMaterialLocalizations.delegate,
                          GlobalWidgetsLocalizations.delegate,
                          GlobalCupertinoLocalizations.delegate,
                        ],
                        home: AmailEntry(prefs: prefs, themeNotifier: themeNotifier),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  ThemeData _buildTheme(Brightness brightness, Color seed, AmailColorStyle colorStyle, bool amoled) {
    final isDark = brightness == Brightness.dark;
    // 纯黑 AMOLED：暗色主题下背景改纯黑，减少发光像素、省电。
    final pureBlack = isDark && amoled;
    final bg = pureBlack ? const Color(0xFF000000)
        : (isDark ? const Color(0xFF121212) : Colors.white);
    final surface = pureBlack ? const Color(0xFF000000)
        : (isDark ? const Color(0xFF1E1E1E) : Colors.white);
    final scheme = buildColorScheme(seed, brightness, colorStyle);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      // 统一丝滑页面转场
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SmoothPageTransitionsBuilder(),
          TargetPlatform.iOS: _SmoothPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: bg,
        foregroundColor: isDark ? Colors.white : const Color(0xFF202124),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w500,
          color: isDark ? Colors.white : const Color(0xFF202124),
          fontFamily: 'Roboto',
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: MaterialStateProperty.resolveWith((states) => TextStyle(
          fontSize: 12,
          color: states.contains(MaterialState.selected)
              ? scheme.primary
              : (isDark ? Colors.grey.shade400 : Colors.grey.shade600),
        )),
      ),
      cardTheme: CardTheme(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        filled: true,
        fillColor: pureBlack ? const Color(0xFF121212)
            : (isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF8F9FA)),
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? Colors.white.withOpacity(0.08) : const Color(0xFFE8EAED),
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.primary,
      ),
    );
  }
}

// 丝滑页面转场：淡入 + 轻微上移，曲线顺滑且时长短
class _SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context,
      Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero)
            .animate(curved),
        child: child,
      ),
    );
  }
}

class AmailEntry extends StatefulWidget {
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;

  const AmailEntry({Key? key, required this.prefs, required this.themeNotifier}) : super(key: key);

  @override
  State<AmailEntry> createState() => _AmailEntryState();
}

class _AmailEntryState extends State<AmailEntry> {
  late final MailStore _store;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _store = MailStore(widget.prefs);
    _ready = true;
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_store.isLoggedIn) {
      return LoginScreen(store: _store, onDone: _refresh);
    }
    return MailHome(
      store: _store,
      prefs: widget.prefs,
      themeNotifier: widget.themeNotifier,
      onAuthChanged: _refresh,
    );
  }
}

enum MailFolder { inbox, sent, trash, unread, starred }

class Account {
  final String email;
  final String provider;
  final String authType;
  final String password;
  final String imapHost;
  final String imapPort;
  final String smtpHost;
  final String smtpPort;
  final Color color;

  const Account({
    required this.email,
    required this.provider,
    required this.authType,
    required this.password,
    required this.imapHost,
    required this.imapPort,
    required this.smtpHost,
    required this.smtpPort,
    this.color = gBlue,
  });

  Map<String, dynamic> toJson() => {
        'email': email,
        'provider': provider,
        'authType': authType,
        'password': password,
        'imapHost': imapHost,
        'imapPort': imapPort,
        'smtpHost': smtpHost,
        'smtpPort': smtpPort,
        'color': color.value,
      };

  factory Account.fromJson(Map<String, dynamic> m) => Account(
        email: m['email'] ?? '',
        provider: m['provider'] ?? '',
        authType: m['authType'] ?? tr('授权码'),
        password: m['password'] ?? '',
        imapHost: m['imapHost'] ?? '',
        imapPort: m['imapPort'] ?? '993',
        smtpHost: m['smtpHost'] ?? '',
        smtpPort: m['smtpPort'] ?? '465',
        color: Color(m['color'] ?? gBlue.value),
      );
}

/// 仅在简体中文界面显示的服务商（英文界面隐藏）。
const List<String> zhOnlyProviders = ['QQ 邮箱', '网易邮箱', '阿里云邮箱', '139 邮箱'];

/// 当前语言下服务商是否出现在下拉列表中。
bool isProviderVisible(String provider) =>
    currentLanguageCode() == 'zh' || !zhOnlyProviders.contains(provider);

/// 根据邮箱地址的域名识别服务商。
String providerForEmail(String email) {
  final d = email.contains('@') ? email.split('@').last.toLowerCase() : '';
  if (d == 'qq.com' || d.endsWith('.qq.com') || d == 'foxmail.com') return 'QQ 邮箱';
  if (d == '163.com' || d == '126.com' || d == 'yeah.net') return '网易邮箱';
  if (d == 'gmail.com' || d == 'googlemail.com') return 'Gmail';
  if (d == 'yahoo.com' || d == 'ymail.com' || d == 'rocketmail.com' ||
      d.endsWith('.yahoo.com')) return 'Yahoo Mail';
  if (d == 'icloud.com' || d == 'me.com' || d == 'mac.com') return 'iCloud';
  if (d == 'aol.com' || d.endsWith('.aol.com')) return 'AOL Mail';
  if (d == 'gmx.com' || d == 'gmx.net' || d == 'gmx.at' || d == 'gmx.ch' || d == 'gmx.fr' ||
      d == 'gmx.es' || d.endsWith('.gmx.com')) return 'GMX';
  if (d == 'mail.com' || d == 'email.com' || d == 'usa.com' || d == 'consultant.com' ||
      d.endsWith('.mail.com')) return 'mail.com';
  if (d == 'zoho.com' || d.endsWith('.zoho.com') || d == 'zoho.eu' || d.endsWith('.zoho.eu') ||
      d == 'zoho.in' || d.endsWith('.zoho.in') || d == 'zoho.com.cn' || d.endsWith('.zoho.com.cn')) return 'Zoho Mail';
  if (d == 'fastmail.com' || d.endsWith('.fastmail.com') || d == 'fastmail.fm') return 'Fastmail';
  if (d == 'outlook.com' || d == 'hotmail.com' || d == 'live.com' || d == 'msn.com' ||
      d.endsWith('.outlook.com') || d.endsWith('.hotmail.com') || d.endsWith('.live.com')) return 'Outlook';
  if (d == 'aliyun.com') return '阿里云邮箱';
  if (d == '139.com') return '139 邮箱';
  return '其他邮箱';
}

/// 所有服务商预设（中文显示名 → 服务器配置）。供测试校验每个服务商的预设与译文。
Map<String, Map<String, String>> get providerPresets => _LoginScreenState.presets;


/// 把服务器/网络的原始异常翻译成用户能看懂并知道怎么处理的中文提示。
/// 返回首句为原因，第二句为解决办法；末尾保留精简的原始信息便于排查。
String describeMailError(Object e) {
  final raw = e.toString()
      .replaceAll('MailException:', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final lower = raw.toLowerCase();
  String reason;
  String advice;

  // 认证失败：服务器原文里带 A1 NO / [AUTHENTICATIONFAILED] / 535 等标志。
  // 这类错误最常见，优先判断，避免被通用的 ' no ' 分支抢走。
  final authFailed = lower.contains('authenticationfailed') ||
      lower.contains('authentication failed') ||
      lower.contains('auth failed') ||
      lower.contains('authenticate failed') ||
      lower.contains('invalid credentials') ||
      lower.contains('login failed') || lower.contains('login fail') ||
      lower.contains('login error') || lower.contains('password is incorrect') ||
      lower.contains('invalid password') ||
      lower.contains('535') ||
      lower.contains('授权码') ||
      lower.contains('密码错误') ||
      lower.contains('认证失败') ||
      lower.contains('登录失败') ||
      (lower.contains('login') && lower.contains(' no '));
  final imapRejected = RegExp(r'\ba001\s+(no|bad)\b').hasMatch(lower) ||
      lower.startsWith('no ') ||
      lower.contains(' no [');

  if (lower.contains('timeout') || lower.contains('timed out')) {
    reason = tr('连接超时');
    advice = tr('请检查网络后重试');
  } else if (lower.contains('handshake') || lower.contains('certificate') ||
      lower.contains('bad certificate') || lower.contains('tls') ||
      lower.contains('ssl')) {
    reason = tr('加密连接建立失败');
    advice = tr('请检查网络环境（代理/VPN）后重试');
  } else if (lower.contains('socket') || lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') || lower.contains('connection refused') ||
      lower.contains('failed host') || lower.contains('errno')) {
    reason = tr('无法连接到邮件服务器');
    advice = tr('请检查网络，或核对高级设置里的服务器地址');
  } else if (lower.contains('unsafe login') || lower.contains('unsafe')) {
    reason = tr('被对方服务器拒绝登录');
    advice = tr('请登录网页版邮箱，在设置中开启 IMAP/SMTP 服务后再试');
  } else if (lower.contains('basic authentication is disabled') ||
      lower.contains('5.7.139') || lower.contains('oauth')) {
    reason = tr('该账号不支持密码登录');
    advice = tr('微软个人账号需使用 OAuth 授权，本版本暂不支持；请改用企业或学校账号');
  } else if (authFailed) {
    reason = tr('邮箱或授权码不正确');
    if (lower.contains('service is not open') || lower.contains('not open') ||
        lower.contains('服务未开启') || lower.contains('未开启')) {
      advice = tr('请先在邮箱网页版「设置」中开启 IMAP/SMTP 服务，并使用授权码（非登录密码）');
    } else {
      advice = tr('授权码不是登录密码，请到邮箱网页版设置中重新生成并开启 IMAP/SMTP 服务');
    }
  } else if (imapRejected || lower.contains(' no ')) {
    reason = tr('服务器拒绝了本次登录');
    advice = tr('请确认邮箱已开启 IMAP/SMTP 服务，且使用的是授权码而非登录密码');
  } else {
    reason = tr('操作失败');
    advice = tr('请稍后重试');
  }
  // 去掉响应行里的命令序号前缀（a001），只保留服务器真正的提示文本
  final detailRaw = raw.replaceFirst(RegExp(r'^a\d+\s+', caseSensitive: false), '');
  final detail = detailRaw.length > 110 ? '${detailRaw.substring(0, 110)}…' : detailRaw;
  return '$reason，$advice。（$detail）';
}

// 根据邮箱地址/服务商名自动识别服务商，返回品牌 logo 资源路径
String? providerLogo(String value) {
  final s = value.toLowerCase();
  // QQ 邮箱（含中文服务商名与域名）
  if (s.contains('qq') || s.contains('foxmail')) return 'assets/icons/qqmail.png';
  // 网易邮箱（163 / 126 / yeah）
  if (s.contains('163') || s.contains('126') || s.contains('yeah') || s.contains('网易')) {
    return 'assets/icons/163.png';
  }
  // Gmail
  if (s.contains('gmail') || s.contains('google')) return 'assets/icons/gmail.png';
  // Outlook（优先于通用 microsoft）
  if (s.contains('outlook') || s.contains('hotmail') || s.contains('office365') ||
      s.contains('live.com') || s.contains('msn')) return 'assets/icons/outlook.png';
  // Yahoo Mail
  if (s.contains('yahoo') || s.contains('ymail') || s.contains('rocketmail')) return 'assets/icons/yahoo.png';
  // iCloud
  if (s.contains('icloud') || s.contains('me.com') || s.contains('mac.com')) return 'assets/icons/icloud.png';
  // AOL Mail
  if (s.contains('aol')) return 'assets/icons/aol.png';
  // GMX
  if (s.contains('gmx')) return 'assets/icons/gmx.png';
  // mail.com
  if (s.contains('mail.com') || s.contains('email.com') || s.contains('usa.com') || s.contains('consultant.com')) return 'assets/icons/mailcom.png';
  // Zoho Mail
  if (s.contains('zoho')) return 'assets/icons/zoho.png';
  // Fastmail
  if (s.contains('fastmail')) return 'assets/icons/fastmail.png';
  // 阿里云邮箱
  if (s.contains('aliyun') || s.contains('阿里云')) return 'assets/icons/aliyun.png';
  // 139 邮箱
  if (s.contains('139') || s.contains('中国移动')) return 'assets/icons/139mail.png';
  // 通用微软（非邮箱场景）
  if (s.contains('microsoft') || s.contains('微软')) return 'assets/icons/microsoft.png';
  // 微信（保留兼容）
  if (s.contains('weixin') || s.contains('wechat') || s.contains('微信')) return 'assets/icons/wechat.png';
  return null;
}

// 服务商头像：有品牌 logo 显示 logo，否则显示首字母圆形头像
Widget providerAvatar(String value, {double size = 40, Color? fallback}) {
  final logo = providerLogo(value);
  if (logo != null) {
    return ClipOval(
      child: Image.asset(logo, width: size, height: size, fit: BoxFit.cover),
    );
  }
  final c = fallback ?? gBlue;
  final ch = value.trim().isNotEmpty ? value.trim().substring(0, 1).toUpperCase() : '?';
  return CircleAvatar(
    radius: size / 2,
    backgroundColor: c.withOpacity(0.15),
    child: Text(ch, style: TextStyle(color: c, fontWeight: FontWeight.bold, fontSize: size * 0.42)),
  );
}

/// Amail 品牌标识：自带「Amail」字样。
/// 浅色模式保留原深蓝，深色模式把图形与文字一起染成白色。
class AmailLogo extends StatelessWidget {
  const AmailLogo({super.key, this.width = 160});

  final double width;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 原图 600×651，按此比例计算高度，避免拉伸。
    final height = width * 651 / 600;
    return Image.asset(
      'assets/icons/app_logo.png',
      width: width,
      height: height,
      fit: BoxFit.contain,
      color: isDark ? Colors.white : null,
      colorBlendMode: isDark ? BlendMode.srcIn : null,
    );
  }
}

class Risk {
  final int score;
  final String level;
  final String reason;

  const Risk(this.score, this.level, this.reason);

  Color get color {
    if (score < 30) return gGreen;
    if (score < 60) return gYellow;
    if (score < 80) return const Color(0xFFFF8F00);
    return gRed;
  }

  Map<String, dynamic> toJson() => {'score': score, 'level': level, 'reason': reason};

  factory Risk.fromJson(Map<String, dynamic> m) => Risk(
        m['score'] ?? 0,
        m['level'] ?? tr('正常'),
        m['reason'] ?? '',
      );
}

class Mail {
  final String id;
  final String accountEmail;
  final String from;
  final String fromAddr;
  final String subject;
  final String body;
  /// HTML 富文本正文（含图片/排版），无 HTML 时为空。
  final String htmlBody;
  final String time;
  final Risk risk;
  bool starred;
  bool read;
  bool pinned;
  DateTime? deletedAt;
  final List<String> attachments;
  final int? serverUid;
  /// 附件文件名 → 服务器片段 fetchId（用于下载附件）。
  final Map<String, String> attachmentIds;

  Mail({
    required this.id,
    required this.accountEmail,
    required this.from,
    required this.fromAddr,
    required this.subject,
    required this.body,
    this.htmlBody = '',
    required this.time,
    required this.risk,
    this.starred = false,
    this.read = false,
    this.pinned = false,
    this.deletedAt,
    this.attachments = const [],
    this.serverUid,
    this.attachmentIds = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountEmail': accountEmail,
        'from': from,
        'fromAddr': fromAddr,
        'subject': subject,
        'body': body,
        'htmlBody': htmlBody,
        'time': time,
        'risk': risk.toJson(),
        'starred': starred,
        'read': read,
        'pinned': pinned,
        'deletedAt': deletedAt?.toIso8601String(),
        'attachments': attachments,
        'serverUid': serverUid,
        'attachmentIds': attachmentIds,
      };

  factory Mail.fromJson(Map<String, dynamic> m) => Mail(
        id: m['id'] ?? '',
        accountEmail: m['accountEmail'] ?? '',
        from: m['from'] ?? '',
        fromAddr: m['fromAddr'] ?? '',
        subject: m['subject'] ?? '',
        body: m['body'] ?? '',
        htmlBody: m['htmlBody'] ?? '',
        time: m['time'] ?? '',
        risk: Risk.fromJson(Map<String, dynamic>.from(m['risk'] ?? {})),
        starred: m['starred'] ?? false,
        read: m['read'] ?? false,
        pinned: m['pinned'] ?? false,
        deletedAt: m['deletedAt'] != null ? DateTime.tryParse(m['deletedAt']) : null,
        attachments: (m['attachments'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        serverUid: m['serverUid'],
        attachmentIds: (m['attachmentIds'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString())) ?? const {},
      );

  /// 从服务器拉取的原始数据构建本地邮件，并运行 AI 来源分析。
  factory Mail.fromRaw(RawMail raw, String accountEmail) {
    final time = _formatMailTime(raw.date);
    return Mail(
      id: 'srv_${accountEmail}_${raw.uid ?? raw.date.microsecondsSinceEpoch}',
      accountEmail: accountEmail,
      from: raw.from,
      fromAddr: raw.fromAddr,
      subject: raw.subject,
      body: raw.body,
      htmlBody: raw.htmlBody,
      time: time,
      risk: analyzeSource(raw.fromAddr, raw.from, raw.subject, raw.body),
      starred: raw.isFlagged,
      read: raw.isRead,
      attachments: raw.attachments,
      serverUid: raw.uid,
      attachmentIds: raw.attachmentIds,
    );
  }
}

String _formatMailTime(DateTime dt) {
  final now = DateTime.now();
  final sameDay = now.year == dt.year && now.month == dt.month && now.day == dt.day;
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  if (sameDay) return '$hh:$mm';
  final yesterday = now.subtract(const Duration(days: 1));
  if (yesterday.year == dt.year && yesterday.month == dt.month && yesterday.day == dt.day) {
    return tr('昨天');
  }
  return trf('{0}月{1}日', [dt.month, dt.day]);
}

Risk analyzeSource(String fromAddr, String fromName, String subject, String body) {
  final lower = fromAddr.toLowerCase();
  final domain = lower.contains('@') ? lower.split('@').last : lower;
  int score = 0;
  final reasons = <String>[];

  const trusted = [
    'gmail.com', 'qq.com', '163.com', 'outlook.com',
    'github.com', 'apple.com', 'company.com', '10086.cn'
  ];
  if (trusted.any((d) => domain.endsWith(d))) {
    score += 5;
    reasons.add(tr('发信域名为常见可信服务商'));
  } else {
    score += 28;
    reasons.add(tr('发信域名非主流服务商，需留意'));
  }

  const suspicious = ['urgent', 'verify', 'password', 'bank', 'pay', 'invoice', 'win', 'prize', 'login'];
  final text = '$subject $body'.toLowerCase();
  for (final k in suspicious) {
    if (text.contains(k)) {
      score += 12;
      reasons.add(trf('包含敏感词“{0}”', [k]));
    }
  }

  if ((fromName.contains('银行') || fromName.toLowerCase().contains('bank')) &&
      !domain.contains('bank')) {
    score += 22;
    reasons.add(tr('显示名声称银行，但发信域名不匹配'));
  }

  if (score > 100) score = 100;
  if (score < 0) score = 0;

  late final String level;
  if (score < 30) {
    level = tr('正常');
  } else if (score < 60) {
    level = tr('关注');
  } else if (score < 80) {
    level = tr('可疑');
  } else {
    level = tr('高危');
  }
  return Risk(score, level, reasons.join('；'));
}

/// 本地存储键。公开给后台通知服务复用（后台 isolate 里独立读取账号与收件箱）。
const String kAccountsKey = 'accounts';
const String kInboxKey = 'inbox';

class MailStore {
  static const int autoDeleteDays = 15;
  static const String _kLoggedIn = 'logged_in';
  static const String _kAccounts = kAccountsKey;
  static const String _kInbox = kInboxKey;
  static const String _kSent = 'sent';
  static const String _kTrash = 'trash';

  final SharedPreferences _prefs;
  final List<Account> accounts = [];
  final List<Mail> inbox = [];
  final List<Mail> sent = [];
  final List<Mail> trash = [];
  bool isLoggedIn = false;

  /// 真实邮箱内核服务（IMAP 收信 + SMTP 发信）。
  final MailService mailService = MailService();

  /// 原始邮件缓存：mail.id → MimeMessage，用于附件下载与服务器标记操作。
  final Map<String, MimeMessage> mimeCache = {};

  /// 正式版只允许真实账号：必须有密码（授权码）与收信服务器。
  /// 登录时已用真实服务器验证过凭据。
  static bool isRealAccount(Account a) =>
      a.password.isNotEmpty && a.imapHost.isNotEmpty;

  // 兼容旧的内部调用
  static bool _isRealAccount(Account a) => isRealAccount(a);

  /// 正式版账号全部为真实账号。
  bool get hasRealAccount => accounts.isNotEmpty;

  /// 旧版"快捷登录"留下的演示账号（假邮箱、无授权码）。
  static bool _isLegacyDemoAccount(Account a) =>
      a.authType == '快捷登录' || a.provider.contains('快捷登录');

  /// 旧版塞入的演示邮件，ID 形如 "12d3"。
  static final RegExp _legacyDemoMailId = RegExp(r'^\d{2}d[1-8]$');

  MailStore(this._prefs) {
    _load();
  }

  void _load() {
    isLoggedIn = _prefs.getBool(_kLoggedIn) ?? false;
    _decodeList(_prefs.getString(_kAccounts)).forEach((m) => accounts.add(Account.fromJson(m)));
    _decodeList(_prefs.getString(_kInbox)).forEach((m) => inbox.add(Mail.fromJson(m)));
    _decodeList(_prefs.getString(_kSent)).forEach((m) => sent.add(Mail.fromJson(m)));
    _decodeList(_prefs.getString(_kTrash)).forEach((m) => trash.add(Mail.fromJson(m)));
    _purgeLegacyDemo();
    purgeExpired();
    save();
  }

  /// 从旧版本升级：清除演示账号与演示邮件，正式版不再保留任何假数据。
  void _purgeLegacyDemo() {
    final demoMails = accounts.where(_isLegacyDemoAccount).map((a) => a.email).toSet();
    accounts.removeWhere(_isLegacyDemoAccount);
    bool isDemoMail(Mail m) =>
        demoMails.contains(m.accountEmail) || _legacyDemoMailId.hasMatch(m.id);
    inbox.removeWhere(isDemoMail);
    sent.removeWhere(isDemoMail);
    trash.removeWhere(isDemoMail);
    // 没有任何账号时不保留登录状态
    if (accounts.isEmpty) isLoggedIn = false;
  }

  List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {}
    return [];
  }

  void save() {
    _prefs.setBool(_kLoggedIn, isLoggedIn);
    _prefs.setString(_kAccounts, jsonEncode(accounts.map((a) => a.toJson()).toList()));
    _prefs.setString(_kInbox, jsonEncode(inbox.map((m) => m.toJson()).toList()));
    _prefs.setString(_kSent, jsonEncode(sent.map((m) => m.toJson()).toList()));
    _prefs.setString(_kTrash, jsonEncode(trash.map((m) => m.toJson()).toList()));
  }

  /// 登录成功。凭据在进入此方法前已通过真实服务器验证。
  void completeLogin(List<Account> newAccounts) {
    accounts
      ..clear()
      ..addAll(newAccounts);
    isLoggedIn = true;
    save();
  }

  /// 添加一个已验证的真实账号。
  void addAccount(Account account) {
    if (accounts.any((a) => a.email == account.email)) return;
    accounts.add(account);
    save();
  }

  /// 移除账号及其本地缓存，并断开与服务器的连接。
  void removeAccount(String email) {
    accounts.removeWhere((a) => a.email == email);
    inbox.removeWhere((m) => m.accountEmail == email);
    sent.removeWhere((m) => m.accountEmail == email);
    trash.removeWhere((m) => m.accountEmail == email);
    mailService.disconnect(email);
    if (accounts.isEmpty) isLoggedIn = false;
    save();
  }

  void logout() {
    isLoggedIn = false;
    save();
  }

  void toggleStar(Mail mail) { mail.starred = !mail.starred; save(); }
  void toggleStarIfNeeded(Mail mail) { if (!mail.starred) { mail.starred = true; save(); } }
  /// 批量设置星标状态：内存里一次改完，只序列化保存一次。
  /// 多选星标/取消星标时若每封都 save()，大邮件正文会让主线程卡顿。
  void setStarredBatch(List<Mail> mails, {required bool starred}) {
    if (mails.isEmpty) return;
    for (final m in mails) { m.starred = starred; }
    save();
  }
  void togglePin(Mail mail) { mail.pinned = !mail.pinned; save(); }
  void markRead(Mail mail) { mail.read = true; save(); }

  void deleteMail(Mail mail) {
    inbox.remove(mail);
    sent.remove(mail);
    mail.deletedAt = DateTime.now();
    trash.insert(0, mail);
    save();
  }

  void restoreMail(Mail mail) {
    trash.remove(mail);
    mail.deletedAt = null;
    if (!inbox.contains(mail)) inbox.insert(0, mail);
    save();
  }

  void permanentlyDelete(Mail mail) { trash.remove(mail); save(); }

  int purgeExpired() {
    final now = DateTime.now();
    final before = trash.length;
    trash.removeWhere((m) {
      final d = m.deletedAt;
      return d != null && now.difference(d).inDays >= autoDeleteDays;
    });
    if (before != trash.length) save();
    return before - trash.length;
  }

  int daysLeft(Mail mail) {
    final d = mail.deletedAt;
    if (d == null) return autoDeleteDays;
    final left = autoDeleteDays - DateTime.now().difference(d).inDays;
    return left < 0 ? 0 : left;
  }

  // ---------------- 真实邮箱内核 ----------------

  /// 最近一次同步失败的账号与原因，供界面提示。
  String lastSyncError = '';

  /// 服务器同步状态，供 UI 观察。
  final ValueNotifier<String> syncStatus = ValueNotifier<String>('');

  void _setStatus(String text) {
    syncStatus.value = text;
  }

  Account? _accountByEmail(String email) {
    for (final a in accounts) {
      if (a.email == email) return a;
    }
    return null;
  }

  /// 用真实服务器验证账号凭据。成功返回 null，失败返回错误信息。
  Future<String?> verifyAccount(Account account) async {
    try {
      _setStatus(trf('正在连接 {0} …', [account.imapHost]));
      await mailService.verifyAccount(
        email: account.email,
        password: account.password,
        imapHost: account.imapHost,
        imapPort: int.tryParse(account.imapPort) ?? 993,
        smtpHost: account.smtpHost,
        smtpPort: int.tryParse(account.smtpPort) ?? 465,
      );
      _setStatus(tr('验证成功'));
      return null;
    } catch (e) {
      _setStatus(tr('验证失败'));
      return describeMailError(e);
    }
  }

  /// 从真实服务器拉取某个账号的收件箱，合并进本地缓存。
  /// 返回拉取到的邮件数量，失败抛出异常。
  Future<int> fetchAccountInbox(Account account, {int count = 40}) async {
    _setStatus(trf('正在收取 {0} …', [account.email]));
    final raws = await mailService.fetchInbox(
      email: account.email,
      password: account.password,
      imapHost: account.imapHost,
      imapPort: int.tryParse(account.imapPort) ?? 993,
      smtpHost: account.smtpHost,
      smtpPort: int.tryParse(account.smtpPort) ?? 465,
      count: count,
    );
    int added = 0;
    for (final raw in raws) {
      final mail = Mail.fromRaw(raw, account.email);
      // 保留原始邮件对象，供附件下载与服务器标记操作复用
      if (raw.source != null) mimeCache[mail.id] = raw.source!;
      final idx = inbox.indexWhere((m) => m.id == mail.id);
      if (idx == -1) {
        inbox.insert(0, mail);
        added++;
      } else {
        // 保留本地状态（星标/置顶/已读），仅更新服务器返回的基础信息
        final old = inbox[idx];
        mail.starred = old.starred || mail.starred;
        mail.pinned = old.pinned;
        mail.read = old.read || mail.read;
        inbox[idx] = mail;
      }
    }
    save();
    _setStatus(trf('已同步 {0} 封新邮件', [added]));
    return added;
  }

  /// 实时推送收到一封新邮件：转换、去重、合并进内存收件箱并持久化。
  /// 返回新插入的 Mail；若已存在（重复推送）返回 null。
  Mail? addRealtimeMail(MimeMessage message, String accountEmail) {
    final raw = RawMail.fromMime(message);
    final mail = Mail.fromRaw(raw, accountEmail);
    if (inbox.any((m) => m.id == mail.id)) return null;
    if (raw.source != null) mimeCache[mail.id] = raw.source!;
    inbox.insert(0, mail);
    save();
    return mail;
  }

  /// 从真实服务器拉取所有真实账号的收件箱。
  Future<int> fetchAll({int count = 40}) async {
    var total = 0;
    lastSyncError = '';
    for (final a in accounts) {
      try {
        total += await fetchAccountInbox(a, count: count);
      } catch (e) {
        lastSyncError = '${a.email}：${describeMailError(e)}';
      }
    }
    if (lastSyncError.isNotEmpty) _setStatus(tr('同步失败'));
    return total;
  }

  /// 真实 SMTP 发信。成功返回 null，失败返回错误信息。
  Future<String?> sendMailAsync({
    required String to,
    required String subject,
    required String body,
    required String accountEmail,
    List<String> attachmentPaths = const [],
    List<String> attachmentNames = const [],
  }) async {
    final account = _accountByEmail(accountEmail);
    if (account == null) return trf('找不到发件账号 {0}', [accountEmail]);
    try {
      _setStatus(tr('正在发送 …'));
      await mailService.sendMail(
        email: account.email,
        password: account.password,
        imapHost: account.imapHost,
        imapPort: int.tryParse(account.imapPort) ?? 993,
        smtpHost: account.smtpHost,
        smtpPort: int.tryParse(account.smtpPort) ?? 465,
        to: to,
        subject: subject.isEmpty ? tr('(无主题)') : subject,
        body: body,
        attachmentPaths: attachmentPaths,
      );
      final names = attachmentNames.isNotEmpty
          ? attachmentNames
          : attachmentPaths.map((p) => p.split(RegExp(r'[\\/]')).last).toList();
      sent.insert(0, Mail(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        accountEmail: accountEmail,
        from: tr('我'),
        fromAddr: accountEmail,
        subject: subject.isEmpty ? tr('(无主题)') : subject,
        body: trf('收件人：{0}\n\n{1}', [to, body]),
        time: tr('刚刚'),
        risk:  Risk(0, tr('正常'), tr('本机发出邮件')),
        read: true,
        attachments: names,
      ));
      save();
      _setStatus(tr('发送成功'));
      return null;
    } catch (e) {
      _setStatus(tr('发送失败'));
      return describeMailError(e);
    }
  }

  /// 标记已读同步到服务器（真实账号）。
  void markReadSync(Mail mail) {
    markRead(mail);
    _syncSeenToServer(mail);
  }

  /// 只把已读状态同步到服务器（不改本地状态、不保存）。批量操作时复用。
  void _syncSeenToServer(Mail mail) {
    final a = _accountByEmail(mail.accountEmail);
    if (a == null || !_isRealAccount(a) || mail.serverUid == null) return;
    mailService.markSeen(
      email: a.email, password: a.password,
      imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
      smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
      uid: mail.serverUid!,
    );
  }

  /// 全部已读：把收件箱（或指定账号的收件箱）里的未读邮件一次标为已读，
  /// 本地只保存一次（避免大正文邮件逐封序列化卡顿），再逐封同步到服务器。
  /// 返回本次改为已读的邮件数。
  int markAllRead({String? accountEmail}) {
    final targets = inbox
        .where((m) => !m.read && (accountEmail == null || m.accountEmail == accountEmail))
        .toList();
    if (targets.isEmpty) return 0;
    for (final m in targets) {
      m.read = true;
    }
    save();
    for (final m in targets) {
      _syncSeenToServer(m);
    }
    return targets.length;
  }

  /// 只把当前星标状态同步到服务器（不改本地状态、不保存）。批量操作时复用。
  void syncStarToServer(Mail mail) {
    final a = _accountByEmail(mail.accountEmail);
    if (a == null || !_isRealAccount(a) || mail.serverUid == null) return;
    mailService.setStarred(
      email: a.email, password: a.password,
      imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
      smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
      uid: mail.serverUid!, starred: mail.starred,
    );
  }

  /// 星标同步到服务器（真实账号）。
  void toggleStarSync(Mail mail) {
    toggleStar(mail);
    syncStarToServer(mail);
  }

  /// 删除同步到服务器：真实账号移到服务器回收站（可恢复），不永久删除。
  void deleteMailSync(Mail mail) {
    deleteMail(mail);
    final a = _accountByEmail(mail.accountEmail);
    final source = mimeCache[mail.id];
    if (a == null || !_isRealAccount(a) || source == null) return;
    mailService.deleteMail(
      email: a.email, password: a.password,
      imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
      smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
      message: source,
    ).catchError((_) {});
  }

  /// 恢复同步到服务器：从回收站移回收件箱。
  void restoreMailSync(Mail mail) {
    restoreMail(mail);
    final a = _accountByEmail(mail.accountEmail);
    final source = mimeCache[mail.id];
    if (a == null || !_isRealAccount(a) || source == null) return;
    mailService.restoreMail(
      email: a.email, password: a.password,
      imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
      smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
      message: source,
    ).catchError((_) {});
  }

  /// 下载邮件附件到本地，返回保存路径；失败抛出异常。
  Future<String?> downloadAttachment(Mail mail, String fileName) async {
    final a = _accountByEmail(mail.accountEmail);
    final fetchId = mail.attachmentIds[fileName];
    if (a == null || fetchId == null) return null;
    var source = mimeCache[mail.id];
    // 缓存未命中（如应用重启后）：先重新同步该账号，重建原始邮件缓存
    if (source == null) {
      await fetchAccountInbox(a);
      source = mimeCache[mail.id];
    }
    if (source == null) return null;
    final bytes = await mailService.fetchAttachmentBytes(
      email: a.email, password: a.password,
      imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
      smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
      message: source, fetchId: fetchId,
    );
    if (bytes.isEmpty) return null;
    return await saveAttachment(fileName, bytes);
  }

  /// 收件箱列表：置顶邮件在前，其余保持本地保存的先后顺序。
  /// 注意不能直接用 List.sort：它不是稳定排序，邮件一多（超过 32 封）就会把
  /// 同一优先级的邮件重新打乱，删掉一封后其他邮件会"跳"到别的位置。
  List<Mail> sortedInbox({String? accountEmail}) {
    final list = accountEmail == null
        ? List<Mail>.from(inbox)
        : inbox.where((m) => m.accountEmail == accountEmail).toList();
    return [
      ...list.where((m) => m.pinned),
      ...list.where((m) => !m.pinned),
    ];
  }

  int unreadCount({String? accountEmail}) => inbox
      .where((m) => !m.read && (accountEmail == null || m.accountEmail == accountEmail))
      .length;
}

// ---------------- 登录界面 ----------------

class LoginScreen extends StatefulWidget {
  final MailStore store;
  final bool addMode;
  final VoidCallback onDone;

  const LoginScreen({Key? key, required this.store, this.addMode = false, required this.onDone}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _imapHost = TextEditingController();
  final _imapPort = TextEditingController(text: '993');
  final _smtpHost = TextEditingController();
  final _smtpPort = TextEditingController(text: '465');
  /// 始终保存 presets 的中文键（与服务商识别、已存账号一致）；
  /// 显示时再用 tr() 翻译。不能存译文，否则英文环境下 presets 里查不到会导致空断言崩溃。
  /// 初始值也必须是当前语言下可见的项，否则 DropdownButtonFormField 会触发空断言。
  String _provider = currentLanguageCode() == 'zh' ? 'QQ 邮箱' : 'Gmail';
  bool _obscure = true;
  bool _advanced = false;
  bool _busy = false;
  bool _manualProvider = false;

  /// 服务商预设：显示名 → 收发服务器与密码框标签、授权码获取说明。
  /// 服务器地址均已实测可建立加密连接。
  static const Map<String, Map<String, String>> presets = {
    'QQ 邮箱': {
      'imap': 'imap.qq.com', 'iport': '993', 'smtp': 'smtp.qq.com', 'sport': '465',
      'auth': '授权码',
      'help': '1. 电脑浏览器打开 mail.qq.com 并登录\n2. 进入「设置」→「账号」\n3. 开启「IMAP/SMTP 服务」\n4. 按提示用手机发短信验证，生成授权码（16 位字母）\n5. 把授权码填到上方密码框（不是 QQ 登录密码）',
    },
    '网易邮箱': {
      'imap': 'imap.163.com', 'iport': '993', 'smtp': 'smtp.163.com', 'sport': '465',
      'auth': '授权码',
      'help': '1. 电脑浏览器打开 mail.163.com（126 邮箱为 mail.126.com）并登录\n2. 进入「设置」→「POP3/SMTP/IMAP」\n3. 开启 IMAP/SMTP 服务\n4. 新增授权码并复制\n5. 把授权码填到上方密码框（不是邮箱登录密码）',
    },
    'Gmail': {
      'imap': 'imap.gmail.com', 'iport': '993', 'smtp': 'smtp.gmail.com', 'sport': '465',
      'auth': '应用专用密码',
      'help': '1. 打开 myaccount.google.com/security\n2. 开启「两步验证」\n3. 搜索并进入「应用专用密码」，生成一个（16 位）\n4. 去掉空格后填到上方密码框',
    },
    'Outlook': {
      'imap': 'outlook.office365.com', 'iport': '993', 'smtp': 'smtp.office365.com', 'sport': '587',
      'auth': '密码',
      'help': '微软个人账号（@outlook / @hotmail / @live）自 2024 年 9 月 16 日起不再支持用密码登录 IMAP/SMTP，只接受 OAuth 授权，本版本暂不支持。\n\n企业或学校账号在管理员允许 IMAP 基本身份验证时可用账号密码登录。',
    },
    'Yahoo Mail': {
      'imap': 'imap.mail.yahoo.com', 'iport': '993', 'smtp': 'smtp.mail.yahoo.com', 'sport': '465',
      'auth': '应用专用密码',
      'help': '1. 电脑浏览器打开 login.yahoo.com/account/security 并登录\n2. 开启「两步验证」\n3. 进入「应用密码 / App passwords」生成一个\n4. 填到上方密码框（不是 Yahoo 登录密码）',
    },
    'iCloud': {
      'imap': 'imap.mail.me.com', 'iport': '993', 'smtp': 'smtp.mail.me.com', 'sport': '587',
      'auth': '应用专用密码',
      'help': '1. 电脑浏览器打开 appleid.apple.com 并登录 Apple 账户\n2. 进入「登录与安全」→「App 专用密码」，生成一个\n3. 填到上方密码框（不是 Apple ID 密码）',
    },
    'AOL Mail': {
      'imap': 'imap.aol.com', 'iport': '993', 'smtp': 'smtp.aol.com', 'sport': '465',
      'auth': '应用专用密码',
      'help': '1. 电脑浏览器打开 login.aol.com 的「账户安全」页面并登录\n2. 开启「两步验证」\n3. 生成「应用密码」后填到上方密码框（不是 AOL 登录密码）',
    },
    'GMX': {
      'imap': 'imap.gmx.com', 'iport': '993', 'smtp': 'smtp.gmx.com', 'sport': '587',
      'auth': '密码',
      'help': '登录网页版 GMX，在「设置」→「POP3 & IMAP」中开启 IMAP，然后填写邮箱登录密码。',
    },
    'mail.com': {
      'imap': 'imap.mail.com', 'iport': '993', 'smtp': 'smtp.mail.com', 'sport': '587',
      'auth': '密码',
      'help': '登录网页版 mail.com，在「设置」→「POP3 & IMAP」中开启 IMAP，然后填写邮箱登录密码。',
    },
    'Zoho Mail': {
      'imap': 'imap.zoho.com', 'iport': '993', 'smtp': 'smtp.zoho.com', 'sport': '465',
      'auth': '应用专用密码',
      'help': '1. 电脑浏览器打开 accounts.zoho.com 并登录\n2. 进入「安全」→「应用专用密码」，生成一个并填到上方密码框\n3. 注意：Zoho Mail 个人免费版不提供 IMAP/SMTP，需为付费账户（ Forever Free 计划仅支持网页版）',
    },
    'Fastmail': {
      'imap': 'imap.fastmail.com', 'iport': '993', 'smtp': 'smtp.fastmail.com', 'sport': '465',
      'auth': '应用专用密码',
      'help': '1. 登录 Fastmail 网页版，进入「设置」→「隐私与安全」\n2. 在「应用密码」中为「邮件客户端」生成一个\n3. 填到上方密码框（不是 Fastmail 登录密码）',
    },
    '阿里云邮箱': {
      'imap': 'imap.aliyun.com', 'iport': '993', 'smtp': 'smtp.aliyun.com', 'sport': '465',
      'auth': '密码',
      'help': '登录网页版阿里邮箱，在「设置」中开启 IMAP/SMTP 服务，然后填写邮箱登录密码。',
    },
    '139 邮箱': {
      'imap': 'imap.139.com', 'iport': '993', 'smtp': 'smtp.139.com', 'sport': '465',
      'auth': '客户端授权码',
      'help': '打开中国移动 139 邮箱 App 或网页版，在「设置」→「账户与安全」中开启 IMAP/SMTP 服务并设置客户端授权码，然后填到上方密码框。',
    },
    '其他邮箱': {
      'imap': '', 'iport': '993', 'smtp': '', 'sport': '465',
      'auth': '密码 / 授权码',
      'help': '选择「其他邮箱」后，展开下方「高级：服务器设置」，填写该邮箱服务商提供的 IMAP 与 SMTP 服务器地址。',
    },
  };

  /// 填入服务商的服务器配置。网易系按域名区分 163 / 126 / yeah。
  void _applyPreset(String provider, {String? email}) {
    final p = _presetOf(provider);
    var imap = p['imap'] ?? '';
    var smtp = p['smtp'] ?? '';
    final d = (email ?? '').contains('@') ? email!.split('@').last.toLowerCase() : '';
    if (provider == '网易邮箱' && (d == '126.com' || d == 'yeah.net')) {
      imap = 'imap.$d';
      smtp = 'smtp.$d';
    }
    // Zoho 欧洲区账户：按邮箱域名换成欧盟服务器。
    if (provider == 'Zoho Mail' && (d.endsWith('.zoho.eu') || d == 'zoho.eu')) {
      imap = 'imap.zoho.eu';
      smtp = 'smtp.zoho.eu';
    }
    _imapHost.text = imap;
    _imapPort.text = p['iport'] ?? '993';
    _smtpHost.text = smtp;
    _smtpPort.text = p['sport'] ?? '465';
  }

  /// 按 key 取服务商预设；key 不是预设里的名字时回退到「其他邮箱」，避免空断言让整页崩溃。
  Map<String, String> _presetOf(String provider) =>
      presets[provider] ?? presets['其他邮箱']!;

  void _selectProvider(String provider) {
    if (!isProviderVisible(provider)) return;
    setState(() {
      _manualProvider = provider == '其他邮箱';
      // 选择"其他邮箱"时需要手动填服务器，自动展开高级设置
      if (provider == '其他邮箱') _advanced = true;
      _provider = provider;
      _applyPreset(provider, email: _email.text.trim());
    });
  }

  /// 输入邮箱地址时自动识别服务商；用户手动点选后不再自动切换。
  void _onEmailChanged(String value) {
    if (_manualProvider || value.isEmpty) return;
    final detected = providerForEmail(value.trim());
    // 英文界面隐藏了国内服务商：下拉值回退到「其他邮箱」，但仍按识别出的预设填服务器。
    final visible = isProviderVisible(detected) ? detected : '其他邮箱';
    if (visible != _provider || detected != _provider) {
      setState(() {
        _provider = visible;
        // 用户已展开高级设置自行填写服务器时，只切换服务商名称，不覆盖其填写内容
        if (!_advanced) _applyPreset(detected, email: value.trim());
      });
    }
  }

  Future<void> _showHelp() async {
    final p = _presetOf(_provider);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('如何获取{0}', [tr(p['auth']!)])),
        content: SingleChildScrollView(child: Text(tr(p['help']!), style: const TextStyle(height: 1.6))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child:  Text(tr('知道了'))),
        ],
      ),
    );
  }

  Future<void> _showError(String title, String message) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message, style: const TextStyle(height: 1.5))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child:  Text(tr('确定'))),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _applyPreset(_provider);
  }

  Account _makeAccount({required String email, required String provider, required String authType,
      required String password, required String imapHost, required String imapPort,
      required String smtpHost, required String smtpPort}) {
    return Account(
      email: email,
      provider: provider,
      authType: authType,
      password: password,
      imapHost: imapHost,
      imapPort: imapPort,
      smtpHost: smtpHost,
      smtpPort: smtpPort,
      color: Colors.primaries[email.hashCode.abs() % Colors.primaries.length],
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final email = _email.text.trim();
    final account = _makeAccount(
      email: email,
      provider: _provider,
      authType: _presetOf(_provider)['auth']!,
      password: _password.text.trim(),
      imapHost: _imapHost.text.trim(),
      imapPort: _imapPort.text.trim(),
      smtpHost: _smtpHost.text.trim(),
      smtpPort: _smtpPort.text.trim(),
    );

    if (_imapHost.text.trim().isEmpty || _smtpHost.text.trim().isEmpty) {
      setState(() => _busy = false);
      await _showError(tr('服务器地址不完整'), tr('请填写 IMAP 与 SMTP 服务器地址，可在服务商官网的帮助中心查到。'));
      return;
    }

    // 必须通过真实邮件服务器验证，才会登录或保存账号。
    final error = await widget.store.verifyAccount(account);
    if (!mounted) return;
    if (error != null) {
      setState(() => _busy = false);
      await _showError(widget.addMode ? tr('添加失败') : tr('登录失败'), error);
      return;
    }

    if (widget.addMode) {
      widget.store.addAccount(account);
    } else {
      widget.store.completeLogin([account]);
    }
    String? fetchError;
    try {
      await widget.store.fetchAccountInbox(account);
    } catch (e) {
      fetchError = describeMailError(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onDone();
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(widget.addMode ? trf('已添加 {0}', [email]) : trf('已登录 {0}', [email]))));
    if (fetchError != null) {
      messenger.showSnackBar(SnackBar(
        content: Text(trf('已登录，但收取邮件失败：{0}', [fetchError])),
        backgroundColor: gRed,
        duration: const Duration(seconds: 6),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: widget.addMode
          ? AppBar(title:  Text(tr('添加邮箱')), leading: IconButton(
              icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)))
          : null,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.addMode) ...[
                    const SizedBox(height: 24),
                    const AmailLogo(width: 170),
                    const SizedBox(height: 12),
                    Text(tr('一个 App，收下所有邮箱'), textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline)),
                    const SizedBox(height: 28),
                  ],
                  DropdownButtonFormField<String>(
                    value: _provider,
                    decoration:  InputDecoration(
                        labelText: tr('邮箱服务商'), prefixIcon: const Icon(Icons.mail_outline)),
                    isExpanded: true,
                    items: presets.keys.where(isProviderVisible).map((k) => DropdownMenuItem<String>(
                      value: k,
                      child: Row(children: [
                        providerAvatar(k, size: 22),
                        const SizedBox(width: 12),
                        Expanded(child: Text(tr(k), overflow: TextOverflow.ellipsis)),
                      ]),
                    )).toList(),
                    onChanged: (v) { if (v != null) _selectProvider(v); },
                  ),
                  if (_provider == 'Outlook')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        tr('个人 Outlook 账号已不支持密码登录，仅企业/学校账号可用。'),
                        style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
                      ),
                    ),
                  if (_provider == '其他邮箱')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        tr('请展开下方「高级：服务器设置」填写 IMAP / SMTP 地址。'),
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration:  InputDecoration(
                        labelText: tr('邮箱地址'), prefixIcon: const Icon(Icons.alternate_email)),
                    validator: (v) => (v == null || !v.contains('@')) ? tr('请输入有效的邮箱地址') : null,
                    onChanged: _onEmailChanged,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: tr(_presetOf(_provider)['auth']!),
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? trf('请输入{0}', [tr(_presetOf(_provider)['auth']!)]) : null,
                  ),
                  TextButton.icon(
                    icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
                    label: Text(_advanced ? tr('收起服务器设置') : tr('高级：服务器设置')),
                    onPressed: () => setState(() => _advanced = !_advanced),
                  ),
                  if (_advanced) ...[
                    Row(children: [
                      Expanded(child: TextFormField(controller: _imapHost,
                          decoration:  InputDecoration(labelText: tr('IMAP 主机')))),
                      const SizedBox(width: 8),
                      SizedBox(width: 80, child: TextFormField(controller: _imapPort,
                          keyboardType: TextInputType.number,
                          decoration:  InputDecoration(labelText: tr('端口')))),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: TextFormField(controller: _smtpHost,
                          decoration:  InputDecoration(labelText: tr('SMTP 主机')))),
                      const SizedBox(width: 8),
                      SizedBox(width: 80, child: TextFormField(controller: _smtpPort,
                          keyboardType: TextInputType.number,
                          decoration:  InputDecoration(labelText: tr('端口')))),
                    ]),
                  ],
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _busy ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                    ),
                    child: _busy
                        ? const SizedBox(height: 20, width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(widget.addMode ? tr('添加账号') : tr('登录'), style: const TextStyle(fontSize: 16)),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 12),
                    ValueListenableBuilder<String>(
                      valueListenable: widget.store.syncStatus,
                      builder: (_, s, __) => Text(s, textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
                    ),
                  ],
                  TextButton.icon(
                    onPressed: _showHelp,
                    icon: const Icon(Icons.help_outline, size: 18),
                    label: Text(trf('如何获取{0}？', [tr(_presetOf(_provider)['auth']!)])),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('凭据仅保存在本机，不会上传到任何服务器。登录时将直接连接你的邮箱服务器验证。'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
// ---------------- 主界面 ----------------

class MailHome extends StatefulWidget {
  final MailStore store;
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;
  final VoidCallback onAuthChanged;

  const MailHome({
    Key? key,
    required this.store,
    required this.prefs,
    required this.themeNotifier,
    required this.onAuthChanged,
  }) : super(key: key);

  @override
  State<MailHome> createState() => _MailHomeState();
}

class _MailHomeState extends State<MailHome> with WidgetsBindingObserver {
  int _tab = 0;
  // IMAP IDLE 实时推送：每个账号一个订阅，进入前台时建立，离开/销毁时释放。
  final List<dynamic> _realtimeSubs = [];
  bool _realtimeStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startRealtimeSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopRealtimeSync();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App 回到前台时重连 IDLE；进入后台时释放订阅，由后台轮询接管。
    if (state == AppLifecycleState.resumed && !_realtimeStarted) {
      _startRealtimeSync();
    } else if (state == AppLifecycleState.paused) {
      _stopRealtimeSync();
      _realtimeStarted = false;
    }
  }

  Future<void> _startRealtimeSync() async {
    if (_realtimeStarted) return;
    _realtimeStarted = true;
    final store = widget.store;
    for (final a in store.accounts) {
      if (!MailStore.isRealAccount(a)) continue;
      try {
        final sub = await store.mailService.listenForNewMail(
          email: a.email, password: a.password,
          imapHost: a.imapHost, imapPort: int.tryParse(a.imapPort) ?? 993,
          smtpHost: a.smtpHost, smtpPort: int.tryParse(a.smtpPort) ?? 465,
          onNewMail: (message) {
            final mail = store.addRealtimeMail(message, a.email);
            if (mail == null) return; // 重复推送，忽略
            notify.showNewMailNotifications([mail], isZh: _localeIsZh());
            if (mounted) _refresh();
          },
        );
        if (sub != null) _realtimeSubs.add(sub);
      } catch (_) {
        // 单个账号 IDLE 失败不影响其它账号与正常收信（后台轮询兜底）。
      }
    }
  }

  void _stopRealtimeSync() {
    for (final sub in _realtimeSubs) {
      try { (sub as dynamic).cancel(); } catch (_) {}
    }
    _realtimeSubs.clear();
    for (final a in widget.store.accounts) {
      widget.store.mailService.stopListening(a.email);
    }
  }

  bool _localeIsZh() {
    final lang = appLanguageNotifier.value;
    if (lang == 'zh') return true;
    if (lang == 'en') return false;
    try {
      return WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'zh';
    } catch (_) {
      return true;
    }
  }

  void _refresh() => setState(() {});

  Future<void> _compose({Mail? replyTo, String? accountEmail}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ComposeScreen(store: widget.store, replyTo: replyTo, accountEmail: accountEmail)),
    );
    _refresh();
  }

  void _logout() {
    widget.store.logout();
    widget.onAuthChanged();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeScreen(store: store, onChanged: _refresh, onCompose: _compose, onGoTab: (i) => setState(() => _tab = i)),
          MailListScreen(store: store, folder: MailFolder.inbox, onChanged: _refresh, onCompose: _compose),
          MailListScreen(store: store, folder: MailFolder.sent, onChanged: _refresh, onCompose: _compose),
          SettingsScreen(
            store: store,
            prefs: widget.prefs,
            themeNotifier: widget.themeNotifier,
            onLogout: _logout,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations:  [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: tr('主页')),
          NavigationDestination(icon: const Icon(Icons.inbox_outlined), selectedIcon: const Icon(Icons.inbox), label: tr('总收件箱')),
          NavigationDestination(icon: const Icon(Icons.send_outlined), selectedIcon: const Icon(Icons.send), label: tr('已发送')),
          NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings), label: tr('设置')),
        ],
      ),
    );
  }
}

// ---------------- 主页（多账号管理） ----------------

class HomeScreen extends StatelessWidget {
  final MailStore store;
  final VoidCallback onChanged;
  final Future<void> Function({Mail? replyTo, String? accountEmail}) onCompose;
  final ValueChanged<int> onGoTab;

  const HomeScreen({
    Key? key,
    required this.store,
    required this.onChanged,
    required this.onCompose,
    required this.onGoTab,
  }) : super(key: key);

  void _openFolder(BuildContext context, MailFolder folder, {String? accountEmail}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MailListScreen(
        store: store,
        folder: folder,
        accountEmail: accountEmail,
        onChanged: onChanged,
        onCompose: ({replyTo}) => onCompose(replyTo: replyTo, accountEmail: accountEmail),
      )),
    );
  }

  Future<void> _addAccount(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LoginScreen(store: store, addMode: true, onDone: onChanged)),
    );
  }

  Widget _folderTile(BuildContext context, {
    required IconData icon, required Color color, required String label,
    required int count, required VoidCallback onTap,
  }) {
    return ListTile(
      leading: CircleAvatar(backgroundColor: color.withOpacity(0.12),
          child: Icon(icon, color: color, size: 22)),
      title: Text(label),
      trailing: count > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
              child: Text('$count', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            )
          : null,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final totalUnread = store.unreadCount();
    final totalInbox = store.inbox.length;
    final totalSent = store.sent.length;
    final starred = store.inbox.where((m) => m.starred).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text(appName),
        actions: [
          IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => onCompose(), tooltip: tr('写邮件')),
        ],
      ),
      body: ListView(
        children: [
          // 搜索框
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: tr('搜索邮件'),
                prefixIcon: const Icon(Icons.search, size: 20),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                filled: true,
                fillColor: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF1F3F4),
              ),
              onSubmitted: (q) {
                final query = q.trim();
                if (query.isEmpty) return;
                Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    SearchResultScreen(store: store, query: query, onChanged: onChanged)));
              },
            ),
          ),
           Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(tr('常用文件夹'), style: const TextStyle(fontSize: 13, color: Colors.grey, fontWeight: FontWeight.w500)),
          ),
          _folderTile(context, icon: Icons.all_inbox, color: cs.primary, label: tr('全部收件箱'),
              count: totalInbox, onTap: () => _openFolder(context, MailFolder.inbox)),
          _folderTile(context, icon: Icons.mail_outline, color: cs.secondary, label: tr('全部未读邮件'),
              count: totalUnread, onTap: () => _openFolder(context, MailFolder.unread)),
          _folderTile(context, icon: Icons.send, color: cs.tertiary, label: tr('全部已发邮件'),
              count: totalSent, onTap: () => onGoTab(2)),
          _folderTile(context, icon: Icons.star, color: gYellow, label: tr('全部星标邮件'),
              count: starred, onTap: () => _openFolder(context, MailFolder.starred)),
          _folderTile(context, icon: Icons.delete_outline, color: cs.error, label: tr('回收站'),
              count: store.trash.length, onTap: () => _openFolder(context, MailFolder.trash)),

           Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(tr('我的邮箱'), style: const TextStyle(fontSize: 13, color: Colors.grey, fontWeight: FontWeight.w500)),
          ),
          ...store.accounts.map((a) => ListTile(
                leading: providerAvatar(a.email, size: 32, fallback: a.color),
                title: Text(a.email, overflow: TextOverflow.ellipsis),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(color: cs.primary.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                  child: Text('${store.unreadCount(accountEmail: a.email)}',
                      style: TextStyle(color: cs.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                onTap: () => _openFolder(context, MailFolder.inbox, accountEmail: a.email),
              )),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF1F3F4),
              child: const Icon(Icons.add, color: Colors.grey),
            ),
            title: Text(tr('添加邮箱账号'), style: TextStyle(color: theme.colorScheme.primary)),
            onTap: () => _addAccount(context),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ---------------- 搜索结果 ----------------

class SearchResultScreen extends StatelessWidget {
  final MailStore store;
  final String query;
  final VoidCallback onChanged;

  const SearchResultScreen({
    Key? key,
    required this.store,
    required this.query,
    required this.onChanged,
  }) : super(key: key);

  List<Mail> get _results {
    final q = query.toLowerCase();
    return store.inbox.where((m) =>
        m.subject.toLowerCase().contains(q) ||
        m.from.toLowerCase().contains(q) ||
        m.fromAddr.toLowerCase().contains(q) ||
        m.body.toLowerCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Scaffold(
      appBar: AppBar(title: Text(trf('“{0}” · {1} 封', [query, results.length]))),
      body: results.isEmpty
          ?  Center(child: Text(tr('没有找到匹配的邮件')))
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: results.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final m = results[i];
                return ListTile(
                  leading: providerAvatar(m.fromAddr, size: 40),
                  title: Text(m.subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: m.read ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text('${m.from} · ${m.accountEmail}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(m.time, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  onTap: () async {
                    store.markReadSync(m);
                    await Navigator.push(context, MaterialPageRoute(builder: (_) =>
                        DetailScreen(mail: m, store: store, onChanged: onChanged)));
                    onChanged();
                  },
                );
              },
            ),
    );
  }
}

// ---------------- 邮件列表 ----------------

/// 列表页标题：从首页某个邮箱进入时是「收件箱」（只含该账号的邮件），
/// 从「全部收件箱」进入时才是「总收件箱」。
String mailFolderTitle(MailFolder folder, {String? accountEmail}) {
  switch (folder) {
    case MailFolder.inbox:
      return accountEmail == null ? tr('总收件箱') : tr('收件箱');
    case MailFolder.unread: return tr('未读邮件');
    case MailFolder.starred: return tr('星标邮件');
    case MailFolder.sent: return tr('已发送');
    case MailFolder.trash: return tr('回收站');
  }
}

class MailListScreen extends StatefulWidget {
  final MailStore store;
  final MailFolder folder;
  final String? accountEmail;
  final VoidCallback onChanged;
  final Future<void> Function({Mail? replyTo}) onCompose;

  const MailListScreen({
    Key? key,
    required this.store,
    required this.folder,
    this.accountEmail,
    required this.onChanged,
    required this.onCompose,
  }) : super(key: key);

  @override
  State<MailListScreen> createState() => _MailListScreenState();
}

class _MailListScreenState extends State<MailListScreen> {
  bool _multiSelect = false;
  final Set<String> _selected = {};

  List<Mail> get _mails {
    switch (widget.folder) {
      case MailFolder.inbox:
        return widget.store.sortedInbox(accountEmail: widget.accountEmail);
      case MailFolder.unread:
        return widget.store.inbox.where((m) => !m.read && (widget.accountEmail == null || m.accountEmail == widget.accountEmail)).toList();
      case MailFolder.starred:
        return widget.store.inbox.where((m) => m.starred && (widget.accountEmail == null || m.accountEmail == widget.accountEmail)).toList();
      case MailFolder.sent:
        return widget.accountEmail == null
            ? widget.store.sent
            : widget.store.sent.where((m) => m.accountEmail == widget.accountEmail).toList();
      case MailFolder.trash:
        return widget.store.trash;
    }
  }

  String get _title => mailFolderTitle(widget.folder, accountEmail: widget.accountEmail);

  void _enterMulti() => setState(() { _multiSelect = true; _selected.clear(); });
  void _exitMulti() => setState(() { _multiSelect = false; _selected.clear(); });

  /// 操作后同时刷新本页和首页。本页是通过路由独立打开的，只通知首页不会让这里的列表重绘，
  /// 否则滑动删除后邮件仍停留在列表里。
  void _changed() {
    if (mounted) setState(() {});
    widget.onChanged();
  }

  /// 删除 / 恢复动画：先让邮件行平滑收起，全部收起后再真正改动数据。
  final Set<String> _vanishing = {};
  final List<Mail> _collapsing = [];
  List<Mail> _batch = [];
  void Function(Mail mail)? _commit;
  void Function(List<Mail> done)? _afterAll;

  void _collapseThen(List<Mail> targets,
      {required void Function(Mail mail) commit, required void Function(List<Mail> done) afterAll}) {
    final fresh = targets.where((m) => !_vanishing.contains(m.id)).toList();
    if (fresh.isEmpty) return;
    setState(() => _vanishing.addAll(fresh.map((m) => m.id)));
    _collapsing.addAll(fresh);
    _batch.addAll(fresh);
    _commit = commit;
    _afterAll = afterAll;
  }

  /// 单个邮件行的收起动画播完后调用；一批全部播完才提示。
  /// 同一行可能收到两次"播完"通知，这里只处理第一次，避免提示"已将 0 封邮件移入回收站"。
  void _onCollapsed(Mail mail) {
    if (!mounted) return;
    if (!_collapsing.contains(mail)) return;
    _commit?.call(mail);
    _vanishing.remove(mail.id);
    _collapsing.remove(mail);
    _changed();
    if (_collapsing.isEmpty) {
      final done = _batch;
      _batch = [];
      if (done.isNotEmpty) _afterAll?.call(done);
    }
  }

  void _deleteAnimated(List<Mail> targets) => _collapseThen(targets,
      commit: widget.store.deleteMailSync,
      afterAll: (done) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(done.length == 1
              ? tr('已移入回收站，15 天后自动清除')
              : trf('已将 {0} 封邮件移入回收站，15 天后自动清除', [done.length])),
          action: SnackBarAction(label: tr('撤销'), onPressed: () {
            for (final m in done) {
              widget.store.restoreMailSync(m);
            }
            _changed();
          }),
        ));
      });

  void _restoreAnimated(Mail mail) => _restoreAnimatedList([mail]);

  void _restoreAnimatedList(List<Mail> targets) => _collapseThen(targets,
      commit: widget.store.restoreMailSync,
      afterAll: (done) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(done.length == 1
              ? tr('已恢复到收件箱')
              : trf('已将 {0} 封邮件恢复到收件箱', [done.length])),
        ));
      });

  bool _syncing = false;

  /// 全部已读：当前文件夹（或当前账号）里的未读邮件一次标为已读，并提示数量。
  void _markAllRead() {
    final n = widget.store.markAllRead(accountEmail: widget.accountEmail);
    _changed();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(n == 0
          ? tr('没有未读邮件')
          : (n == 1 ? tr('已将 1 封邮件标为已读') : trf('已将 {0} 封邮件标为已读', [n]))),
    ));
  }

  Future<void> _sync() async {
    if (_syncing || !widget.store.hasRealAccount) return;
    setState(() => _syncing = true);
    int count = 0;
    if (widget.accountEmail != null) {
      final a = widget.store.accounts.where((x) => x.email == widget.accountEmail);
      if (a.isNotEmpty) {
        try { count = await widget.store.fetchAccountInbox(a.first); } catch (_) {}
      }
    } else {
      count = await widget.store.fetchAll();
    }
    if (!mounted) return;
    setState(() => _syncing = false);
    _changed();
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(count > 0 ? trf('已收到 {0} 封新邮件', [count]) : tr('已是最新'))));
  }

  void _toggle(Mail m) => setState(() {
        if (_selected.contains(m.id)) {
          _selected.remove(m.id);
        } else {
          _selected.add(m.id);
        }
      });

  void _starSelected() {
    final targets = _mails.where((m) => _selected.contains(m.id) && !m.starred).toList();
    // 批量改内存 + 只保存一次，避免逐封 save() 全量序列化大邮件正文导致卡顿。
    widget.store.setStarredBatch(targets, starred: true);
    for (final m in targets) {
      widget.store.syncStarToServer(m);
    }
    _changed();
    final n = targets.length;
    _exitMulti();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trf('已星标 {0} 封邮件', [n]))));
  }

  /// 回收站多选：批量恢复到收件箱。
  void _restoreSelected() {
    _restoreAnimatedList(_mails.where((m) => _selected.contains(m.id)).toList());
    _exitMulti();
  }

  /// 星标文件夹多选：把已星标的选中邮件取消星标。
  void _unstarSelected() {
    final targets = _mails.where((m) => _selected.contains(m.id) && m.starred).toList();
    // 批量改内存 + 只保存一次，避免逐封 save() 全量序列化大邮件正文导致卡顿。
    widget.store.setStarredBatch(targets, starred: false);
    for (final m in targets) {
      widget.store.syncStarToServer(m);
    }
    _changed();
    final n = targets.length;
    _exitMulti();
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('已取消星标 {0} 封邮件', [n]))));
  }

  void _deleteSelected() {
    _deleteAnimated(_mails.where((m) => _selected.contains(m.id)).toList());
    _exitMulti();
  }

  /// 多选操作按钮：按文件夹决定第二个按钮的语义。
  /// 星标文件夹显示「取消星标」，回收站显示「恢复」，其余显示「星标」。
  Widget? _multiActionButton() {
    if (widget.folder == MailFolder.trash) {
      return IconButton(icon: const Icon(Icons.restore), onPressed: _restoreSelected, tooltip: tr('恢复'));
    }
    if (widget.folder == MailFolder.starred) {
      return IconButton(icon: const Icon(Icons.star), onPressed: _unstarSelected, tooltip: tr('取消星标'));
    }
    return IconButton(icon: const Icon(Icons.star_border), onPressed: _starSelected, tooltip: tr('星标'));
  }

  Widget _buildTile(BuildContext context, Mail mail) {
    if (_multiSelect) {
      final checked = _selected.contains(mail.id);
      return ListTile(
        selected: checked,
        selectedTileColor: Theme.of(context).colorScheme.primary.withOpacity(0.08),
        leading: Icon(checked ? Icons.check_box : Icons.check_box_outline_blank,
            color: checked ? Theme.of(context).colorScheme.primary : Colors.grey),
        title: Text(mail.from, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(mail.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text(mail.time, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        onTap: () => _toggle(mail),
      );
    }
    if (widget.folder == MailFolder.trash) {
      return _trashTile(context, mail);
    }
    return SwipeableMailTile(
      key: ValueKey(mail.id),
      mail: mail,
      store: widget.store,
      onChanged: widget.onChanged,
      onReply: () => widget.onCompose(replyTo: mail),
      onOpen: () async {
        widget.store.markReadSync(mail);
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DetailScreen(
            mail: mail, store: widget.store, onChanged: widget.onChanged,
          )),
        );
        _changed();
      },
      onTogglePin: () { widget.store.togglePin(mail); _changed(); },
      onToggleFlag: () { widget.store.toggleStarSync(mail); _changed(); },
      onDelete: () => _deleteAnimated([mail]),
    );
  }

  Widget _trashTile(BuildContext context, Mail mail) {
    final left = widget.store.daysLeft(mail);
    return ListTile(
      leading: const CircleAvatar(backgroundColor: Color(0xFFF1F3F4),
          child: Icon(Icons.delete_outline, color: Colors.grey, size: 20)),
      title: Text(mail.from, style: const TextStyle(fontSize: 14)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(mail.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(trf('剩余 {0} 天后自动清除', [left]), style: const TextStyle(fontSize: 11, color: gRed)),
      ]),
      isThreeLine: true,
      trailing: TextButton(onPressed: () => _restoreAnimated(mail), child:  Text(tr('恢复'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mails = _mails;
    final allSelected = mails.isNotEmpty && _selected.length == mails.length;
    return Scaffold(
      appBar: AppBar(
        leading: _multiSelect
            ? IconButton(icon: const Icon(Icons.close), onPressed: _exitMulti, tooltip: tr('退出多选'))
            : null,
        title: Text(_multiSelect ? trf('已选 {0} 项', [_selected.length]) : _title),
        // 从首页点某个邮箱进入时，在标题下方标明当前邮箱，避免与总收件箱混淆。
        bottom: (!_multiSelect && widget.accountEmail != null)
            ? PreferredSize(
                preferredSize: const Size.fromHeight(30),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Row(children: [
                    providerAvatar(widget.accountEmail!, size: 18),
                    const SizedBox(width: 8),
                    Text(widget.accountEmail!,
                        style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.outline)),
                  ]),
                ),
              )
            : null,
        actions: _multiSelect
            ? [
                IconButton(
                  icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
                  onPressed: () => setState(() {
                    if (allSelected) {
                      _selected.clear();
                    } else {
                      _selected.addAll(mails.map((m) => m.id));
                    }
                  }),
                  tooltip: allSelected ? tr('取消全选') : tr('全选'),
                ),
                if (_multiActionButton() != null) _multiActionButton()!,
                IconButton(icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected, tooltip: tr('删除')),
              ]
            : [
                if (widget.store.hasRealAccount && widget.folder == MailFolder.inbox)
                  IconButton(
                    icon: _syncing
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync),
                    onPressed: _syncing ? null : _sync,
                    tooltip: tr('同步邮件'),
                  ),
                // 收件箱 / 未读邮件文件夹有未读时显示「全部已读」
                if ((widget.folder == MailFolder.inbox || widget.folder == MailFolder.unread) &&
                    mails.any((m) => !m.read))
                  IconButton(
                    icon: const Icon(Icons.mark_email_read_outlined),
                    onPressed: _markAllRead,
                    tooltip: tr('全部已读'),
                  ),
                IconButton(icon: const Icon(Icons.checklist), onPressed: _enterMulti, tooltip: tr('多选')),
              ],
      ),
      body: Column(children: [
        if (widget.folder == MailFolder.inbox && !_multiSelect)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children:  [
              const Icon(Icons.swipe, size: 14, color: Colors.grey),
              const SizedBox(width: 4),
              Text(tr('左滑：置顶 / 星标 / 删除    右滑：回信'),
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ]),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _sync,
            child: mails.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 120),
                      Center(child: Icon(Icons.mail_outline, size: 60, color: Colors.grey.withOpacity(0.5))),
                      const SizedBox(height: 20),
                       Center(child: Text(tr('收件箱还没有邮件'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                      const SizedBox(height: 8),
                       Center(child: Text(
                        tr('下拉即可从服务器收取邮件\n也可以点右上角的同步按钮'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: Colors.grey, height: 1.5),
                      )),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 16),
                    // 邮件行内部自带滑动位移与收起动画，不再为每一行单独开重绘层，
                    // 避免部分安卓机在动画时复用到过期的缓存画面。
                    addRepaintBoundaries: false,
                    itemCount: mails.length,
                    // 正在收起的邮件行，其下方分隔线同步变矮，避免收起后留下一条线。
                    separatorBuilder: (_, i) => AnimatedContainer(
                      duration: _CollapseTile.duration,
                      curve: Curves.easeInOutCubic,
                      height: _vanishing.contains(mails[i].id) ? 0 : 1,
                      child: const Divider(height: 1),
                    ),
                    itemBuilder: (context, index) {
                      final mail = mails[index];
                      return _CollapseTile(
                        key: ValueKey('collapse_${mail.id}'),
                        collapsing: _vanishing.contains(mail.id),
                        onCollapsed: () => _onCollapsed(mail),
                        child: _buildTile(context, mail),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

/// 删除 / 恢复时的收起动画：邮件行的高度和透明度同时降到 0，播完后通知外部真正移除。
class _CollapseTile extends StatefulWidget {
  const _CollapseTile({Key? key, required this.collapsing, required this.onCollapsed, required this.child})
      : super(key: key);

  static const Duration duration = Duration(milliseconds: 260);

  final bool collapsing;
  final VoidCallback onCollapsed;
  final Widget child;

  @override
  State<_CollapseTile> createState() => _CollapseTileState();
}

class _CollapseTileState extends State<_CollapseTile> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: _CollapseTile.duration, value: 1);
  // 控制器从 1 走到 0，正好对应高度与透明度从完整到消失。
  late final CurvedAnimation _factor =
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      // 收起是倒放，播完时状态是 dismissed（归零），而不是 completed。
      if ((status == AnimationStatus.dismissed || status == AnimationStatus.completed) && _notified) {
        widget.onCollapsed();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _CollapseTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collapsing && !oldWidget.collapsing) {
      // 先启动再置位：启动倒放时系统会先同步上报一次「已完成」，不能把它当成动画结束。
      _controller.reverse();
      _notified = true;
    }
  }

  @override
  void dispose() {
    _factor.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 只用高度收起（布局裁切），不再叠加透明度渐隐。
    // 半透明图层 + 每项独立的重绘层在部分安卓机上会残留上一帧的像素，
    // 表现为删除后下一封邮件被"重复画了一遍"。
    return SizeTransition(
      axisAlignment: -1.0,
      sizeFactor: _factor,
      child: IgnorePointer(ignoring: widget.collapsing, child: widget.child),
    );
  }
}

// 滑动邮件项：操作按钮只在滑动时显示，静态时完全隐藏，避免叠层透出
class SwipeableMailTile extends StatefulWidget {
  final Mail mail;
  final MailStore store;
  final VoidCallback onChanged;
  final VoidCallback onReply;
  final VoidCallback onOpen;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleFlag;
  final VoidCallback onDelete;

  const SwipeableMailTile({
    Key? key,
    required this.mail,
    required this.store,
    required this.onChanged,
    required this.onReply,
    required this.onOpen,
    required this.onTogglePin,
    required this.onToggleFlag,
    required this.onDelete,
  }) : super(key: key);

  @override
  State<SwipeableMailTile> createState() => _SwipeableMailTileState();
}

class _SwipeableMailTileState extends State<SwipeableMailTile> {
  static const double actionWidth = 74;
  static const double replyWidth = 88;
  static const double totalActionWidth = actionWidth * 3;

  @override
  Widget build(BuildContext context) {
    return SlidableMailBody(
      leftWidth: replyWidth,
      rightWidth: totalActionWidth,
      onSlideReply: widget.onReply,
      onTogglePin: widget.onTogglePin,
      onToggleFlag: widget.onToggleFlag,
      onDelete: widget.onDelete,
      mail: widget.mail,
      child: _buildMailContent(context),
    );
  }

  Widget _buildMailContent(BuildContext context) {
    final mail = widget.mail;
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: mail.risk.color.withOpacity(0.15),
          child: Text(mail.from.substring(0, 1), style: TextStyle(color: mail.risk.color)),
        ),
        title: Row(children: [
          if (mail.pinned) Icon(Icons.push_pin, size: 13, color: Theme.of(context).colorScheme.primary),
          if (mail.pinned) const SizedBox(width: 3),
          Expanded(child: Text(mail.from,
              style: TextStyle(fontWeight: mail.read ? FontWeight.normal : FontWeight.bold),
              overflow: TextOverflow.ellipsis)),
          Text(mail.time, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ]),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(mail.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(mail.body, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 4),
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: mail.risk.color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('${mail.risk.level} ${mail.risk.score}',
                    style: TextStyle(fontSize: 11, color: mail.risk.color)),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(mail.accountEmail,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                  overflow: TextOverflow.ellipsis)),
              if (mail.starred) const Icon(Icons.star, color: gYellow, size: 18),
            ]),
          ],
        ),
        isThreeLine: true,
        onTap: widget.onOpen,
      ),
    );
  }
}

// 滑动手势 + 操作按钮（按钮层叠在内容下方，仅当 |offset|>0 时显示，静态时完全透明）
class SlidableMailBody extends StatefulWidget {
  final double leftWidth;
  final double rightWidth;
  final VoidCallback onSlideReply;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleFlag;
  final VoidCallback onDelete;
  final Mail mail;
  final Widget child;

  const SlidableMailBody({
    Key? key,
    required this.leftWidth,
    required this.rightWidth,
    required this.onSlideReply,
    required this.onTogglePin,
    required this.onToggleFlag,
    required this.onDelete,
    required this.mail,
    required this.child,
  }) : super(key: key);

  @override
  State<SlidableMailBody> createState() => _SlidableMailBodyState();
}

class _SlidableMailBodyState extends State<SlidableMailBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _offset = 0;
  double _animStart = 0;
  double _animEnd = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
    // 只注册一次监听，避免每次滑动累积 listener 导致越用越卡
    _controller.addListener(() {
      if (!mounted) return;
      final t = Curves.easeOutCubic.transform(_controller.value);
      setState(() => _offset = _animStart + (_animEnd - _animStart) * t);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _animStart = _offset;
    _animEnd = target;
    _controller.forward(from: 0);
  }

  /// 立即归位滑动，不做回弹动画。删除前用它替代 [_animateTo]，
  /// 避免回弹与外层收起动画并行时按钮层在真机上残留像素。
  void _resetImmediately() {
    if (!mounted) return;
    _controller.stop();
    _animStart = 0;
    _animEnd = 0;
    setState(() => _offset = 0);
  }

  Widget _action(IconData icon, String label, Color color, double width, VoidCallback onTap) {
    return SizedBox(
      width: width,
      child: Material(
        color: color,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 10), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sliding = _offset.abs() > 0.5;
    // 按钮层只在滑动时才加入树中（而不是用透明度隐藏），避免半透明图层残影。
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        if (sliding)
          Positioned.fill(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _action(Icons.reply, tr('回信'), gGreen, widget.leftWidth, () {
                  _animateTo(0);
                  widget.onSlideReply();
                }),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _action(Icons.push_pin, widget.mail.pinned ? tr('取消置顶') : tr('置顶'), Theme.of(context).colorScheme.primary, 74, () {
                    widget.onTogglePin(); _animateTo(0);
                  }),
                  _action(Icons.star, widget.mail.starred ? tr('取消星标') : tr('星标'), gYellow, 74, () {
                    widget.onToggleFlag(); _animateTo(0);
                  }),
                  _action(Icons.delete, tr('删除'), gRed, 74, () {
                    // 立即归位滑动（无动画），再交给外部做收起动画。
                    // 若这里也跑回弹动画，按钮层会和收起动画并行，真机上残留像素。
                    _resetImmediately();
                    widget.onDelete();
                  }),
                ]),
              ],
            ),
          ),
        GestureDetector(
          onHorizontalDragUpdate: (details) {
            setState(() {
              _offset += details.delta.dx;
              if (_offset > widget.leftWidth) _offset = widget.leftWidth;
              if (_offset < -widget.rightWidth) _offset = -widget.rightWidth;
            });
          },
          onHorizontalDragEnd: (details) {
            // 右滑（回信方向）超过一半也要保持展开，否则回信按钮一闪而过点不到。
            if (_offset > widget.leftWidth / 2) {
              _animateTo(widget.leftWidth);
            } else if (_offset < -widget.rightWidth / 2) {
              _animateTo(-widget.rightWidth);
            } else {
              _animateTo(0);
            }
          },
          child: Transform.translate(offset: Offset(_offset, 0), child: widget.child),
        ),
      ],
    );
  }
}

/// 构建邮件正文：有 HTML 原文则渲染富文本（含图片/链接/排版），否则纯文本。
/// 渲染实现见 mail_html_view.dart（独立组件，便于用真实邮件做自动化测试）。
Widget _buildMailBody(Mail mail, BuildContext context) =>
    MailHtmlBody(htmlBody: mail.htmlBody, plainBody: mail.body);

class DetailScreen extends StatelessWidget {
  final Mail mail;
  final MailStore store;
  final VoidCallback onChanged;

  const DetailScreen({Key? key, required this.mail, required this.store, required this.onChanged})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    void done() { onChanged(); Navigator.pop(context); }
    void doDelete() {
      final messenger = ScaffoldMessenger.of(context);
      store.deleteMailSync(mail);
      onChanged();
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content:  Text(tr('已移入回收站，15 天后自动清除')),
          action: SnackBarAction(label: tr('撤销'), onPressed: () {
            store.restoreMailSync(mail);
            onChanged();
          }),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title:  Text(tr('邮件详情')),
        actions: [
          IconButton(icon: Icon(mail.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              color: mail.pinned ? Theme.of(context).colorScheme.primary : null, tooltip: mail.pinned ? tr('取消置顶') : tr('置顶'),
              onPressed: () { store.togglePin(mail); done(); }),
          IconButton(icon: Icon(mail.starred ? Icons.star : Icons.star_border),
              color: mail.starred ? gYellow : null, tooltip: mail.starred ? tr('取消星标') : tr('星标'),
              onPressed: () { store.toggleStarSync(mail); done(); }),
          IconButton(icon: const Icon(Icons.shortcut),
              tooltip: tr('转发'), onPressed: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    ComposeScreen(store: store, forward: mail)));
              }),
          IconButton(icon: const Icon(Icons.delete_outline),
              color: gRed, tooltip: tr('删除'), onPressed: doDelete),
        ],
      ),
      // 布局：头部信息固定 → 正文占满剩余空间自行滚动 → 附件 → 底部按钮。
      // 正文高度由父级给定而不是靠测量，内容再多也不会被截断。
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(mail.subject,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            Text(trf('发件人：{0} <{1}>', [mail.from, mail.fromAddr])),
            Text(trf('账号：{0}', [mail.accountEmail])),
            Text(trf('时间：{0}', [mail.time])),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: mail.risk.color.withOpacity(0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: mail.risk.color.withOpacity(0.4)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.shield_outlined, color: mail.risk.color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(trf('AI 来源分析：{0}（{1} 分）', [mail.risk.level, mail.risk.score]),
                        style: TextStyle(fontWeight: FontWeight.bold, color: mail.risk.color)),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(trf('判断依据：{0}', [mail.risk.reason]), style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                 Text(tr('提示：AI 仅做来源风险提示，请自行核实后再操作。'),
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ]),
            ),
          ]),
        ),
        Expanded(child: _buildMailBody(mail, context)),
        if (mail.attachments.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            height: 64,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                 Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(tr('附件'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ),
                ...mail.attachments.map((name) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: Icon(Icons.insert_drive_file_outlined, size: 18,
                        color: Theme.of(context).colorScheme.primary),
                    label: Text(name, overflow: TextOverflow.ellipsis),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      messenger.showSnackBar(SnackBar(content: Text(trf('正在下载 {0} …', [name]))));
                      try {
                        final path = await store.downloadAttachment(mail, name);
                        if (path == null) {
                          messenger.showSnackBar( SnackBar(content: Text(tr('下载失败：附件信息缺失，请先同步邮箱'))));
                          return;
                        }
                        await FileOpener.open(path);
                        messenger.showSnackBar(SnackBar(content: Text(trf('已保存：{0}', [path]))));
                      } catch (e) {
                        messenger.showSnackBar(SnackBar(content: Text(trf('下载失败：{0}', [e]))));
                      }
                    },
                  ),
                )),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (mail.risk.score >= 60) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.star_border), label:  Text(tr('星标这封邮件')),
                onPressed: () { store.toggleStarIfNeeded(mail); done(); },
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              icon: const Icon(Icons.delete_outline), label:  Text(tr('删除（移入回收站）')),
              style: OutlinedButton.styleFrom(foregroundColor: gRed),
              onPressed: doDelete,
            ),
          ]),
        ),
      ]),
    );
  }
}

class ComposeScreen extends StatefulWidget {
  final MailStore store;
  final Mail? replyTo;
  final Mail? forward;
  final String? accountEmail;

  const ComposeScreen({Key? key, required this.store, this.replyTo, this.forward, this.accountEmail}) : super(key: key);

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final TextEditingController _to;
  late final TextEditingController _subject;
  late final TextEditingController _body;
  String? _fromEmail;
  final List<String> _attachments = [];
  final List<String> _attachmentPaths = [];
  bool _sending = false;

  Future<void> _pickAttachments() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    setState(() {
      for (final f in result.files) {
        if (!_attachments.contains(f.name)) {
          _attachments.add(f.name);
          if (f.path != null) _attachmentPaths.add(f.path!);
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final reply = widget.replyTo;
    final fwd = widget.forward;
    _fromEmail = widget.accountEmail ??
        reply?.accountEmail ??
        (widget.store.accounts.isNotEmpty ? widget.store.accounts.first.email : null);
    if (fwd != null) {
      _to = TextEditingController();
      _subject = TextEditingController(
          text: fwd.subject.startsWith('Fwd:') ? fwd.subject : 'Fwd: ${fwd.subject}');
      _body = TextEditingController(
          text: trf('\n\n---------- 转发邮件 ----------\n发件人：{0} <{1}>\n时间：{2}\n主题：{3}\n\n{4}', [fwd.from, fwd.fromAddr, fwd.time, fwd.subject, fwd.body]));
    } else {
      _to = TextEditingController(text: reply != null ? reply.fromAddr : '');
      _subject = TextEditingController(
          text: reply != null ? (reply.subject.startsWith('Re:') ? reply.subject : 'Re: ${reply.subject}') : '');
      _body = TextEditingController(
          text: reply != null ? trf('\n\n---------- 原邮件 ----------\n发件人：{0} <{1}>\n{2}', [reply.from, reply.fromAddr, reply.body]) : '');
    }
  }

  Widget _buildFromPicker(BuildContext context) {
    final accounts = widget.store.accounts;
    if (accounts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    // 确保当前发件邮箱在账号列表中
    String? value = _fromEmail;
    if (value == null || !accounts.any((a) => a.email == value)) {
      value = accounts.first.email;
      _fromEmail = value;
    }
    return InkWell(
      onTap: () async {
        final picked = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr('选择发件邮箱'), style: theme.textTheme.titleMedium),
              ),
              ...accounts.map((a) => ListTile(
                    leading: providerAvatar(a.email, size: 28, fallback: a.color),
                    title: Text(a.email),
                    trailing: a.email == _fromEmail
                        ? Icon(Icons.check, color: theme.colorScheme.primary)
                        : null,
                    onTap: () => Navigator.pop(ctx, a.email),
                  )),
              const SizedBox(height: 8),
            ]),
          ),
        );
        if (picked != null) setState(() => _fromEmail = picked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceVariant.withOpacity(0.5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          providerAvatar(value, size: 20),
          const SizedBox(width: 10),
          Text(tr('发件人：'), style: TextStyle(fontSize: 14, color: theme.colorScheme.outline)),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis),
          ),
          const Icon(Icons.expand_more, size: 20),
        ]),
      ),
    );
  }

  /// 全屏编辑正文：收起发件人/收件人/主题等字段，正文占满整屏，写完返回把内容写回。
  Future<void> _editFullScreen() async {
    FocusScope.of(context).unfocus();
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => FullScreenEditor(
        title: tr('编辑正文'), initialText: _body.text, hint: tr('正文……'),
      )),
    );
    if (result != null) _body.text = result;
  }

  /// 发送：一律通过所选账号的 SMTP 服务器真实投递。
  Future<void> _send() async {
    if (_to.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar( SnackBar(content: Text(tr('请填写收件人'))));
      return;
    }
    if (widget.store.accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
           SnackBar(content: Text(tr('请先登录一个邮箱账号再发信'))));
      return;
    }
    final from = _fromEmail ?? widget.store.accounts.first.email;

    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final error = await widget.store.sendMailAsync(
      to: _to.text.trim(),
      subject: _subject.text.trim(),
      body: _body.text.trim(),
      accountEmail: from,
      attachmentPaths: List<String>.from(_attachmentPaths),
      attachmentNames: List<String>.from(_attachments),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (error != null) {
      messenger.showSnackBar(SnackBar(
        content: Text(trf('发送失败：{0}', [error])),
        backgroundColor: gRed,
        duration: const Duration(seconds: 6),
      ));
      return;
    }
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(trf('已通过 {0} 发送', [from]))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.replyTo != null
            ? tr('回复邮件')
            : (widget.forward != null ? tr('转发邮件') : tr('写邮件'))),
        actions: [
          _sending
              ? const Padding(padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Center(child: SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))))
              : IconButton(icon: const Icon(Icons.send), onPressed: _send, tooltip: tr('发送')),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(children: [
            _buildFromPicker(context),
            const SizedBox(height: 18),
            TextField(controller: _to,
                decoration:  InputDecoration(labelText: tr('收件人'), prefixIcon: const Icon(Icons.person_outline))),
            const SizedBox(height: 16),
            TextField(controller: _subject,
                decoration:  InputDecoration(labelText: tr('主题'), prefixIcon: const Icon(Icons.subject))),
            const SizedBox(height: 16),
            Expanded(child: TextField(controller: _body, maxLines: null, expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  hintText: tr('正文……'),
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.fullscreen),
                    tooltip: tr('全屏编辑'),
                    onPressed: _editFullScreen,
                  ),
                ))),
            if (_attachments.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _attachments.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => Chip(
                    avatar: Icon(Icons.attach_file, size: 16, color: theme.colorScheme.primary),
                    label: Text(_attachments[i], overflow: TextOverflow.ellipsis),
                    onDeleted: () => setState(() => _attachments.removeAt(i)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(children: [
              TextButton.icon(
                onPressed: _pickAttachments,
                icon: const Icon(Icons.attach_file),
                label:  Text(tr('添加附件')),
              ),
              if (_attachments.isNotEmpty)
                Text(trf('{0} 个附件', [_attachments.length]),
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.outline)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 全屏文本编辑页：正文占满整屏（输入法弹出时自动避让），返回时把当前文字带回上一页。
class FullScreenEditor extends StatefulWidget {
  final String title;
  final String initialText;
  final String hint;

  const FullScreenEditor({Key? key, required this.title, required this.initialText, required this.hint})
      : super(key: key);

  @override
  State<FullScreenEditor> createState() => _FullScreenEditorState();
}

class _FullScreenEditorState extends State<FullScreenEditor> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialText);

  @override
  void initState() {
    super.initState();
    // 打开后光标直接落到文末，键盘弹出即可接着写
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return WillPopScope(
      // 返回键也把已编辑的文字带回，不会丢内容
      onWillPop: () async { Navigator.pop(context, _controller.text); return false; },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            TextButton(onPressed: _done, child: Text(tr('完成'))),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _controller,
              autofocus: true,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: TextStyle(fontSize: 16, height: 1.6, color: theme.colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: widget.hint,
                border: InputBorder.none,
                filled: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- 设置界面 ----------------

/// 版本比较：把 "2.0.3" 这类版本号拆成数字逐段比较，忽略前导 v。
int _compareVersion(String a, String b) {
  List<int> parse(String s) => s.replaceFirst(RegExp(r'^v'), '').split('.')
      .map((p) => int.tryParse(p) ?? 0).toList();
  final x = parse(a), y = parse(b);
  final n = x.length > y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final xv = i < x.length ? x[i] : 0;
    final yv = i < y.length ? y[i] : 0;
    if (xv != yv) return xv > yv ? 1 : -1;
  }
  return 0;
}

/// 版本检测源：直接读取 GitHub 仓库的 pubspec.yaml（随源码提交、必定存在）。
/// 走 jsdelivr CDN 镜像（国内可访问），单一数据源 + 5 秒短超时，
/// 检查更新一次请求即可返回，不再串行探测 api.github.com 造成长时间等待。
const String _versionSourceUrl =
    'https://cdn.jsdelivr.net/gh/MRJOAK2007/Amail@main/pubspec.yaml';

/// 通用 HTTP GET，返回响应体；非 200 或任何异常返回 null。
/// 超时 5 秒：网络不佳时也能快速给出结果，避免卡住界面。
Future<String?> _httpGetString(String url) async {
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 5);
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 5));
    final resp = await req.close().timeout(const Duration(seconds: 5));
    if (resp.statusCode != 200) return null;
    return await utf8.decodeStream(resp).timeout(const Duration(seconds: 5));
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// 从 GitHub 仓库的 pubspec.yaml 读取版本号（形如 version: 1.0.3+1）。
/// 只用一次请求，快速拿到仓库版本与本地对比；失败返回 null，由调用方给出友好提示。
Future<Map<String, String>?> _fetchLatestRelease() async {
  final body = await _httpGetString(_versionSourceUrl);
  if (body != null) {
    final m = RegExp(r'^\s*version:\s*([0-9]+(?:\.[0-9]+)*)')
        .firstMatch(body);
    final tag = m?.group(1) ?? '';
    if (tag.isNotEmpty) {
      return {'version': tag, 'url': githubUrl};
    }
  }
  return null;
}

/// 点击「检查更新」：查询最新版本并弹窗反馈。
Future<void> checkForUpdate(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  messenger.showSnackBar( SnackBar(
    content: Text(tr('正在检查更新…')), duration: const Duration(seconds: 1)));

  final latest = await _fetchLatestRelease();
  if (!navigator.mounted) return;

  if (latest == null) {
    // 网络受限时不再只弹一句「检查网络」，而是给出当前版本并提供手动查看入口。
    await showDialog<void>(
      context: navigator.context,
      builder: (ctx) => AlertDialog(
        title:  Text(tr('检查更新')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trf('当前版本：v{0}', [appVersion])),
            const SizedBox(height: 8),
            Text(tr('暂时无法连接版本服务器。你可前往 GitHub 仓库查看最新版本。')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child:  Text(tr('取消'))),
          TextButton(
            onPressed: () async {
              final nav = Navigator.of(ctx);
              try { await launchUrl(Uri.parse(githubUrl), mode: LaunchMode.externalApplication); } catch (_) {}
              if (nav.mounted) nav.pop();
            },
            child:  Text(tr('前往仓库')),
          ),
        ],
      ),
    );
    return;
  }

  final remote = latest['version']!;
  final url = latest['url']!;
  final hasNew = _compareVersion(remote, appVersion) > 0;

  if (!navigator.mounted) return;
  await showDialog<void>(
    context: navigator.context,
    builder: (ctx) => AlertDialog(
      title: Text(hasNew ? tr('发现新版本') : tr('已是最新版本')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trf('当前版本：v{0}', [appVersion])),
          const SizedBox(height: 4),
          Text(trf('最新版本：{0}', [remote])),
          if (hasNew) ...[
            const SizedBox(height: 12),
             Text(tr('可前往 GitHub 下载安装最新版。')),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child:  Text(tr('取消'))),
        if (hasNew)
          TextButton(
            onPressed: () async {
              final nav = Navigator.of(ctx);
              final uri = Uri.parse(url);
              try { await launchUrl(uri, mode: LaunchMode.externalApplication); } catch (_) {}
              if (nav.mounted) nav.pop();
            },
            child:  Text(tr('前往下载')),
          ),
      ],
    ),
  );
}

// ---------------- 主题设置 ----------------

/// 主题设置页：从设置页进入，内容为 [ThemeSettingsBody]。
class ThemeSettingsScreen extends StatelessWidget {
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;

  const ThemeSettingsScreen({Key? key, required this.prefs, required this.themeNotifier})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('主题设置'))),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        children: [ThemeSettingsBody(prefs: prefs, themeNotifier: themeNotifier)],
      ),
    );
  }
}

/// 主题设置内容区块：Material You 风格，参考 root 管理器主题页。
/// 顶部手机实时预览；主题模式（跟随系统/浅色/深色/纯黑）、主题色（预置色 + 调色板自定义）
/// 与色彩风格（经典/中性/鲜艳/活泼/黑白）均真实生效并持久化。配色由 theme_engine.dart 生成。
class ThemeSettingsBody extends StatelessWidget {
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;

  const ThemeSettingsBody({
    Key? key,
    required this.prefs,
    required this.themeNotifier,
  }) : super(key: key);

  void _setMode(ThemeMode mode) {
    themeNotifier.value = mode;
    _saveThemeMode(prefs, mode);
  }

  void _setSeed(Color color) {
    seedColorNotifier.value = color;
    prefs.setInt(_kSeedColor, color.value);
  }

  void _setAmoled(bool value) {
    amoledNotifier.value = value;
    prefs.setBool(_kAmoled, value);
  }

  void _setColorStyle(AmailColorStyle style) {
    colorStyleNotifier.value = style;
    prefs.setString(kColorStylePref, style.name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 手机实时预览：用当前配色模拟 App 首页，所见即所得。
          const _PhonePreview(),
          const SizedBox(height: 8),
          // 预览说明：圆点为当前主色，后缀为当前色彩风格名。
          ValueListenableBuilder<AmailColorStyle>(
            valueListenable: colorStyleNotifier,
            builder: (context, style, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
                ),
                const SizedBox(width: 6),
                Text(
                  trf('预览 · {0}', [colorStyleLabel(style)]),
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 颜色：主题模式 + 主题色
          _SectionCard(
            icon: Icons.palette_outlined,
            title: tr('颜色'),
            subtitle: tr('主题模式、强调色与配色'),
            children: [
              // 模式切换：跟随系统 / 浅色 / 深色 / 纯黑，四选一。
              ValueListenableBuilder<ThemeMode>(
                valueListenable: themeNotifier,
                builder: (context, mode, _) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: amoledNotifier,
                    builder: (context, amoled, _) {
                      final items = <_ModeItem>[
                        _ModeItem(ThemeMode.system, Icons.brightness_auto, tr('跟随系统')),
                        _ModeItem(ThemeMode.light, Icons.light_mode, tr('浅色')),
                        _ModeItem(ThemeMode.dark, Icons.dark_mode, tr('深色')),
                        _ModeItem(null, Icons.contrast, tr('纯黑')),
                      ];
                      return Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: scheme.surfaceVariant.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            for (final item in items)
                              Expanded(
                                child: _modeButton(item, mode, amoled, scheme),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 22),

              // 主题色：每个色块用当前色彩风格实时生成，上半为容器色、下半为主色。
              // 预置色之外还有「自定义」色块，点开调色板可任选颜色。
              Text(tr('主题色'), style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              ValueListenableBuilder<Color>(
                valueListenable: seedColorNotifier,
                builder: (context, seed, _) {
                  final isPreset = kThemeSeedColors.any((c) => c.value == seed.value);
                  return ValueListenableBuilder<AmailColorStyle>(
                    valueListenable: colorStyleNotifier,
                    builder: (context, style, _) => Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final color in kThemeSeedColors)
                          _colorSwatch(color, seed, style, scheme),
                        // 当前选中的是自定义颜色时，自定义色块显示该颜色并处于选中态
                        _customSwatch(
                          isPreset ? null : seed,
                          style,
                          scheme,
                          onPick: () => _pickCustomColor(context, seed),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 色彩风格：决定种子色如何展开为整套配色
          _SectionCard(
            icon: Icons.auto_awesome_outlined,
            title: tr('色彩风格'),
            subtitle: tr('决定主题色如何展开为整套配色'),
            children: [
              ValueListenableBuilder<AmailColorStyle>(
                valueListenable: colorStyleNotifier,
                builder: (context, style, _) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in AmailColorStyle.values)
                      ChoiceChip(
                        label: Text(colorStyleLabel(s)),
                        selected: s == style,
                        avatar: s == style
                            ? Icon(Icons.check, size: 16, color: scheme.onSecondaryContainer)
                            : null,
                        backgroundColor: scheme.surfaceVariant.withOpacity(0.5),
                        selectedColor: scheme.secondaryContainer,
                        labelStyle: TextStyle(
                          color: s == style ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                        ),
                        onSelected: (_) => _setColorStyle(s),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: scheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('主题色会根据所选颜色自动生成整套配色，改变后立即应用到整个应用。'),
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeButton(_ModeItem item, ThemeMode mode, bool amoled, ColorScheme scheme) {
    final selected = item.mode == null
        ? (mode == ThemeMode.dark && amoled)
        : (mode == item.mode && !(item.mode == ThemeMode.dark && amoled));
    return InkWell(
      onTap: () {
        if (item.mode == null) {
          _setMode(ThemeMode.dark);
          _setAmoled(true);
        } else {
          _setMode(item.mode!);
          _setAmoled(false);
        }
      },
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(item.icon, size: 22,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
            const SizedBox(height: 6),
            // 英文等长文案（如 Follow system）在窄屏或大字体下自动缩小，不换行撑高按钮
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(item.label, maxLines: 1, style: TextStyle(
                fontSize: 11,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
              )),
            ),
          ],
        ),
      ),
    );
  }

  /// 主题色色块：用该种子色按当前色彩风格生成浅色配色，上半显示容器色、下半显示主色，
  /// 这样切换色彩风格时色块会同步变化。选中时显示外圈与对勾。
  Widget _colorSwatch(Color color, Color seed, AmailColorStyle style, ColorScheme scheme) {
    final selected = color.value == seed.value;
    final preview = buildColorScheme(color, Brightness.light, style);
    return GestureDetector(
      onTap: () => _setSeed(color),
      child: Container(
        width: 60,
        height: 60,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? scheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [preview.primaryContainer, preview.primary],
            ),
          ),
          alignment: Alignment.center,
          child: selected
              ? Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.surface),
                  child: Icon(Icons.check, size: 16, color: scheme.primary),
                )
              : null,
        ),
      ),
    );
  }

  /// 打开调色板自定义主题色；确定后立即应用。
  Future<void> _pickCustomColor(BuildContext context, Color current) async {
    final picked = await showModalBottomSheet<Color>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ColorPickerSheet(initialColor: current),
    );
    if (picked != null) _setSeed(picked);
  }

  /// 「自定义」色块：未自定义时显示彩虹渐变 + 调色盘图标；
  /// 已选中自定义颜色时显示该颜色（按当前色彩风格生成）并带选中态。
  Widget _customSwatch(Color? custom, AmailColorStyle style, ColorScheme scheme,
      {required VoidCallback onPick}) {
    final selected = custom != null;
    final preview = custom == null ? null : buildColorScheme(custom, Brightness.light, style);
    return Tooltip(
      message: tr('自定义颜色'),
      child: GestureDetector(
        onTap: onPick,
        child: Container(
          width: 60,
          height: 60,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outline.withOpacity(0.5),
              width: 2,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: preview == null
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFE53935), Color(0xFFFB8C00), Color(0xFFFDD835),
                        Color(0xFF43A047), Color(0xFF1E88E5), Color(0xFF8E24AA),
                      ],
                    )
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [preview.primaryContainer, preview.primary],
                    ),
            ),
            alignment: Alignment.center,
            child: selected
                ? Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.surface),
                    child: Icon(Icons.check, size: 16, color: scheme.primary),
                  )
                : Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.surface),
                    child: Icon(Icons.colorize, size: 14, color: scheme.primary),
                  ),
          ),
        ),
      ),
    );
  }
}

/// 调色板：在饱和度/明度面板上拖动选色，再拖动色相条改变色相；
/// 也可以直接输入十六进制颜色值。点「确定」返回所选颜色。
class ColorPickerSheet extends StatefulWidget {
  final Color initialColor;

  const ColorPickerSheet({Key? key, required this.initialColor}) : super(key: key);

  @override
  State<ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<ColorPickerSheet> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initialColor);
  late final TextEditingController _hexController =
      TextEditingController(text: '#${colorToHex(widget.initialColor)}');
  String? _hexError;

  Color get _color => _hsv.toColor();

  /// 当前颜色对应的色相色（饱和度与明度拉满），用于面板与色相条渐变。
  Color get _hueColor => HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();

  void _setHsv(HSVColor hsv) {
    setState(() {
      _hsv = hsv;
      _hexController.text = '#${colorToHex(_color)}';
      _hexError = null;
    });
  }

  void _applyHex() {
    final c = parseHexColor(_hexController.text);
    if (c == null) {
      setState(() => _hexError = tr('请输入 6 位十六进制颜色值'));
      return;
    }
    // 输入的是显示用的 sRGB；转 HSV 后保留色相，饱和度/明度按输入值
    setState(() {
      _hsv = HSVColor.fromColor(c);
      _hexError = null;
    });
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      // 键盘弹出时整体上移，输入框不被遮挡
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(tr('自定义颜色'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            // 饱和度 / 明度面板：横向白→色相色，纵向透明→黑
            _ColorPad(
              hueColor: _hueColor,
              hsv: _hsv,
              onChanged: _setHsv,
            ),
            const SizedBox(height: 16),
            // 色相条
            _HueSlider(
              hue: _hsv.hue,
              onChanged: (h) => _setHsv(_hsv.withHue(h)),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                // 当前颜色预览
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _color,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outline.withOpacity(0.5)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _hexController,
                    onChanged: (_) => setState(() => _hexError = null),
                    onSubmitted: (_) => _applyHex(),
                    style: const TextStyle(fontSize: 14, fontFeatures: [FontFeature.tabularFigures()]),
                    decoration: InputDecoration(
                      labelText: tr('十六进制颜色值'),
                      errorText: _hexError,
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.check_circle_outline),
                  tooltip: tr('确定'),
                  onPressed: _applyHex,
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('取消')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, _color),
                    child: Text(tr('确定')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 饱和度/明度选色面板：横向从白到色相色，纵向从透明到黑。
class _ColorPad extends StatelessWidget {
  final Color hueColor;
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  const _ColorPad({
    required this.hueColor,
    required this.hsv,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      // 面板高度随宽度变化，但限制上限，避免横屏/大屏时撑出屏幕
      final h = (w * 0.7).clamp(0.0, 260.0).toDouble();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _handle(d.localPosition, w, h),
        onPanUpdate: (d) => _handle(d.localPosition, w, h),
        child: Container(
          height: h,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Colors.white, hueColor],
            ),
          ),
          // 第二层纵向渐变用 Stack 叠加，避免只能画一层
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black],
                  ),
                ),
              ),
              // 选中的颜色指示点
              Positioned(
                left: (hsv.saturation * w - 8).clamp(0.0, w - 16).toDouble(),
                top: ((1 - hsv.value) * h - 8).clamp(0.0, h - 16).toDouble(),
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hsv.toColor(),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  void _handle(Offset local, double w, double h) {
    final s = (local.dx / w).clamp(0.0, 1.0);
    final v = (1 - local.dy / h).clamp(0.0, 1.0);
    onChanged(HSVColor.fromAHSV(1, hsv.hue, s, v));
  }
}

/// 色相条：横向彩虹渐变，拖动改变色相。
class _HueSlider extends StatelessWidget {
  final double hue;
  final ValueChanged<double> onChanged;

  const _HueSlider({required this.hue, required this.onChanged});

  static const List<Color> _rainbow = [
    Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00),
    Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF), Color(0xFFFF0000),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      const thickness = 28.0;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _handle(d.localPosition, w),
        onPanUpdate: (d) => _handle(d.localPosition, w),
        child: SizedBox(
          height: thickness,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: thickness - 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular((thickness - 8) / 2),
                  gradient: const LinearGradient(colors: _rainbow),
                ),
              ),
              Positioned(
                left: (hue / 360 * w - thickness / 2).clamp(0.0, w - thickness).toDouble(),
                child: Container(
                  width: thickness,
                  height: thickness,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  void _handle(Offset local, double w) {
    onChanged((local.dx / w * 360).clamp(0.0, 360.0));
  }
}

class _ModeItem {
  final ThemeMode? mode; // null 表示纯黑（dark + amoled）
  final IconData icon;
  final String label;
  const _ModeItem(this.mode, this.icon, this.label);
}

/// 主题页的分组卡片：圆角方底图标 + 标题/副标题 + 自定义内容。
class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 手机实时预览：按当前主题配色模拟 Amail 首页（标题栏、搜索框、文件夹、底部导航）。
class _PhonePreview extends StatelessWidget {
  const _PhonePreview();

  Widget _folderRow(ColorScheme scheme, IconData icon, String label, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurface))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('$count', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: scheme.onSecondaryContainer)),
          ),
        ],
      ),
    );
  }

  Widget _navIcon(ColorScheme scheme, IconData icon, {bool selected = false}) {
    if (selected) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 14, color: scheme.primary),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Icon(icon, size: 14, color: scheme.onSurfaceVariant),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // 预览图是固定尺寸的缩略图，不跟随系统字体放大，避免文字溢出
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaleFactor: 1.0),
      child: Center(
      child: Container(
        width: 236,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          // 手机外框：与页面背景拉开层次
          color: isDark ? const Color(0xFF2E2E2E) : const Color(0xFFE3E6EA),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Container(
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            color: scheme.background,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 标题栏
              Row(
                children: [
                  Text(appName, style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: scheme.onSurface)),
                  const Spacer(),
                  Icon(Icons.edit_outlined, size: 16, color: scheme.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 8),
              // 搜索框
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceVariant.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search, size: 13, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 5),
                    Expanded(child: Text(tr('搜索邮件'), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant))),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // 常用文件夹
              _folderRow(scheme, Icons.all_inbox, tr('全部收件箱'), 12),
              _folderRow(scheme, Icons.mail_outline, tr('未读邮件'), 3),
              _folderRow(scheme, Icons.star, tr('星标邮件'), 5),
              const SizedBox(height: 4),
              // 底部导航
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceVariant.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _navIcon(scheme, Icons.home, selected: true),
                    _navIcon(scheme, Icons.inbox_outlined),
                    _navIcon(scheme, Icons.send_outlined),
                    _navIcon(scheme, Icons.settings_outlined),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// 新邮件通知开关：申请权限、开启/关闭后台轮询。
/// 独立 StatefulWidget，避免在 Stateless 的 SettingsScreen 里管理状态。
class NotificationToggle extends StatefulWidget {
  final SharedPreferences prefs;
  const NotificationToggle({Key? key, required this.prefs}) : super(key: key);

  @override
  State<NotificationToggle> createState() => _NotificationToggleState();
}

class _NotificationToggleState extends State<NotificationToggle> {
  late bool _enabled = widget.prefs.getBool(notify.kNotifyEnabledPref) ?? false;

  Future<void> _onChanged(bool value) async {
    if (value) {
      // 先申请通知权限；被拒绝时引导去系统设置，仍允许开启开关让用户手动授权。
      final granted = await notify.requestNotificationPermission();
      if (!granted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('需要通知权限才能显示新邮件提醒，请到系统设置中开启')),
          action: SnackBarAction(
            label: tr('去设置'),
            onPressed: () => notify.openNotificationSettings(),
          ),
          duration: const Duration(seconds: 5),
        ));
      }
    }
    setState(() => _enabled = value);
    await widget.prefs.setBool(notify.kNotifyEnabledPref, value);
    try {
      await notify.setBackgroundCheckEnabled(value);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primary,
        child: const Icon(Icons.notifications_none, color: Colors.white, size: 20),
      ),
      title: Text(tr('新邮件通知')),
      subtitle: Text(tr('每 15 分钟检查一次，收到新邮件时提醒')),
      trailing: Switch(value: _enabled, onChanged: _onChanged),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  final MailStore store;
  final SharedPreferences prefs;
  final ValueNotifier<ThemeMode> themeNotifier;
  final VoidCallback onLogout;

  const SettingsScreen({
    Key? key,
    required this.store,
    required this.prefs,
    required this.themeNotifier,
    required this.onLogout,
  }) : super(key: key);

  void _setLanguage(String language) {
    appLanguageNotifier.value = language;
    prefs.setString(kLanguagePref, language);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title:  Text(tr('设置'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // 有真实账号时才能收信，才显示新邮件通知开关。
          if (store.hasRealAccount) ...[
            NotificationToggle(prefs: prefs),
            const Divider(height: 8),
          ],
           Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(tr('账号'), style: const TextStyle(fontSize: 13, color: Colors.grey, fontWeight: FontWeight.w500)),
          ),
          ...store.accounts.map(
            (a) => ListTile(
              leading: providerAvatar(a.email, size: 40, fallback: a.color),
              title: Text(a.email),
              subtitle: Text('${tr(a.provider)} · ${tr(a.authType)}'),
              trailing: IconButton(icon: const Icon(Icons.remove_circle_outline, color: gRed, size: 20),
                  tooltip: tr('移除账号'), onPressed: () {
                    store.removeAccount(a.email);
                    (context as Element).markNeedsBuild();
                  }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label:  Text(tr('添加邮箱账号')),
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    LoginScreen(store: store, addMode: true, onDone: () {})));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.logout),
              label:  Text(tr('退出登录')),
              onPressed: onLogout,
            ),
          ),
          const Divider(height: 32),

           Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(tr('语言'), style: const TextStyle(fontSize: 13, color: Colors.grey, fontWeight: FontWeight.w500)),
          ),
          ValueListenableBuilder<String>(
            valueListenable: appLanguageNotifier,
            builder: (context, lang, _) => Column(
              children: [
                for (final opt in languageOptions)
                  RadioListTile<String?>(
                    title: Text(opt.key == null ? tr('跟随系统') : opt.value),
                    secondary: const Icon(Icons.language),
                    value: opt.key,
                    groupValue: lang == 'system' ? null : lang,
                    onChanged: (v) => _setLanguage(v ?? 'system'),
                  ),
              ],
            ),
          ),
          const Divider(height: 32),

           Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tr('其他'), style: const TextStyle(fontSize: 13, color: Colors.grey, fontWeight: FontWeight.w500)),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primary,
              child: const Icon(Icons.palette_outlined, color: Colors.white, size: 20),
            ),
            title: Text(tr('主题设置')),
            subtitle: Text(tr('主题模式、强调色与配色')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ThemeSettingsScreen(
                prefs: prefs, themeNotifier: themeNotifier,
              )),
            ),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primary,
              child: const Icon(Icons.info_outline, color: Colors.white, size: 20),
            ),
            title:  Text(tr('关于软件')),
            subtitle:  Text(tr('版本、GitHub 链接')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AboutScreen()),
            ),
          ),
          if (store.hasRealAccount) ...[
            const Divider(height: 32),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.sync),
                label:  Text(tr('立即同步所有邮箱')),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  messenger.showSnackBar( SnackBar(content: Text(tr('正在同步…'))));
                  final n = await store.fetchAll();
                  final err = store.lastSyncError;
                  messenger.showSnackBar(SnackBar(
                    content: Text(err.isEmpty ? trf('同步完成，收到 {0} 封新邮件', [n]) : trf('部分邮箱同步失败：{0}', [err])),
                    backgroundColor: err.isEmpty ? null : gRed,
                    duration: Duration(seconds: err.isEmpty ? 3 : 6),
                  ));
                },
              ),
            ),
          ],
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              tr('Amail 直接连接你的邮箱服务器：通过 IMAP 收取、SMTP 发送邮件。授权码与账号仅保存在本机，不会上传到任何服务器。'),
              style: const TextStyle(fontSize: 13, color: Colors.grey, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({Key? key}) : super(key: key);

  Future<void> _openGithub() async {
    final uri = Uri.parse(githubUrl);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title:  Text(tr('关于软件'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 24),
          const AmailLogo(width: 170),
          const SizedBox(height: 16),
          Text(trf('版本 {0} · 真实邮箱内核', [appVersion]), textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline)),
          const SizedBox(height: 8),
           Text(tr('一个 App，收下所有邮箱。支持收件、发件、星标、滑动操作与 AI 来源分析。'),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.6)),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primary,
                child: const Icon(Icons.system_update, color: Colors.white, size: 20),
              ),
              title:  Text(tr('检查更新')),
              subtitle:  Text(trf('当前版本 v{0}', [appVersion])),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => checkForUpdate(context),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: ImageIcon(
                const AssetImage('assets/icons/github.png'),
                size: 28,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              title:  Text(tr('GitHub 仓库')),
              subtitle: const Text(githubUrl),
              trailing: const Icon(Icons.open_in_new),
              onTap: _openGithub,
            ),
          ),
          const SizedBox(height: 32),
           Text(
            tr('直接连接你的邮箱服务器收发邮件，凭据仅保存在本机。AI 来源分析在手机本地完成，不联网。'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.grey, height: 1.5),
          ),
        ],
      ),
    );
  }
}
