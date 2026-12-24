// 新邮件通知：系统通知渠道、Android 13+ 权限申请、后台定时收信。
//
// 设计要点：
// - 后台回调运行在独立 isolate，必须自己初始化 SharedPreferences 与通知插件，
//   且要能访问顶层函数，因此回调与工具函数都放在文件顶层。
// - 判断"新邮件"：收信后用 Mail.fromRaw 生成与前台一致的 id，和本地已存
//   inbox 的 id 对比；只对新 id 发通知，并把新邮件写回 inbox，避免重复通知。
// - 后台收信复用 MailService.fetchInbox（纯 Dart，无 UI 依赖）。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'l10n.dart';
import 'mail_service.dart';
import 'main.dart' show Account, Mail, MailStore, kAccountsKey, kInboxKey;

/// 后台任务名（同时作为 callback 收到的 tag）。
const String kNewMailTask = 'amail_new_mail_check';

/// 是否开启新邮件通知（存 SharedPreferences）。
const String kNotifyEnabledPref = 'notify_new_mail_enabled';

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();

bool _notificationsInitialized = false;

/// 通知渠道 id。Android 8+ 必须有渠道才能显示通知。
const String _channelId = 'amail_new_mail';
const String _channelNameZh = '新邮件';
const String _channelNameEn = 'New mail';
const String _channelDescZh = '收到新邮件时显示通知';
const String _channelDescEn = 'Notifications for incoming mail';

/// 前台初始化：通知插件 + 后台任务。App 启动时调用一次。
Future<void> initNotifications() async {
  if (!_notificationsInitialized) {
    const AndroidInitializationSettings androidInit =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    await _notifications.initialize(
      const InitializationSettings(android: androidInit),
      onSelectNotification: (payload) {
        // 点通知时由 App 打开逻辑处理（此处仅占位，保证回调被注册）。
      },
    );
    _notificationsInitialized = true;
  }
  await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
}

/// 与原生侧通信的通道（权限申请 / 跳转通知设置）。
const MethodChannel _platform = MethodChannel('amail/files');

/// 申请通知权限（Android 13+ 会弹系统框，低版本直接返回 true）。
/// 返回是否拥有通知权限。
Future<bool> requestNotificationPermission() async {
  try {
    final granted = await _platform.invokeMethod<bool>('requestNotificationPermission');
    return granted ?? true;
  } catch (_) {
    return true;
  }
}

/// 打开系统通知设置页（用户拒绝权限后引导去手动开启）。
Future<void> openNotificationSettings() async {
  try {
    await _platform.invokeMethod('openNotificationSettings');
  } catch (_) {}
}

/// 检查是否已拥有通知权限（用于设置页状态显示）。
Future<bool> hasNotificationPermission() async {
  try {
    final granted = await _platform.invokeMethod<bool>('hasNotificationPermission');
    return granted ?? true;
  } catch (_) {
    return true;
  }
}

/// 设置是否开启后台新邮件通知。关闭时取消周期任务。
Future<void> setBackgroundCheckEnabled(bool enabled) async {
  if (enabled) {
    await Workmanager().registerPeriodicTask(
      kNewMailTask,
      kNewMailTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  } else {
    await Workmanager().cancelByUniqueName(kNewMailTask);
  }
}

/// workmanager 顶层回调：后台检查新邮件并发通知。
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await checkNewMailsInBackground();
    } catch (_) {
      // 后台任务失败不应崩溃，返回 false 让系统稍后重试。
      return false;
    }
    return true;
  });
}

/// 从收件箱 JSON 里提取所有已知邮件 id（纯函数，便于测试）。
Set<String> knownMailIds(List<dynamic> inboxJson) {
  final ids = <String>{};
  for (final item in inboxJson) {
    if (item is Map<String, dynamic>) {
      final id = item['id']?.toString();
      if (id != null) ids.add(id);
    }
  }
  return ids;
}

/// 把新邮件（JSON）合并到已有收件箱 JSON 前面，去重（纯函数，便于测试）。
List<Map<String, dynamic>> mergeNewMails(
  List<Map<String, dynamic>> newMailJson,
  List<dynamic> inboxJson,
) {
  final seen = <String>{};
  final merged = <Map<String, dynamic>>[];
  for (final m in newMailJson) {
    final id = m['id']?.toString();
    if (id != null && !seen.contains(id)) {
      seen.add(id);
      merged.add(m);
    }
  }
  for (final item in inboxJson) {
    if (item is Map<String, dynamic>) {
      final id = item['id']?.toString();
      if (id != null && !seen.contains(id)) {
        seen.add(id);
        merged.add(item);
      }
    }
  }
  return merged;
}

/// 后台实际收信逻辑，独立成顶层函数便于测试。
Future<int> checkNewMailsInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  // 初始化通知插件（后台 isolate 里需重新初始化）。
  const AndroidInitializationSettings androidInit =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  await _notifications.initialize(const InitializationSettings(android: androidInit));

  // 读取语言，决定通知渠道名与文案。
  final lang = prefs.getString(kLanguagePref) ?? 'system';
  bool localeIsZh() {
    try {
      return WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'zh';
    } catch (_) {
      return true;
    }
  }
  final isZh = lang == 'zh' || (lang == 'system' && localeIsZh());

  final accountsRaw = prefs.getString(kAccountsKey);
  final inboxRaw = prefs.getString(kInboxKey);
  if (accountsRaw == null || accountsRaw.isEmpty) return 0;

  List<dynamic> accountsJson;
  List<dynamic> inboxJson;
  try {
    accountsJson = jsonDecode(accountsRaw) as List<dynamic>;
    inboxJson = inboxRaw == null || inboxRaw.isEmpty
        ? <dynamic>[]
        : jsonDecode(inboxRaw) as List<dynamic>;
  } catch (_) {
    return 0;
  }

  final knownIds = knownMailIds(inboxJson);

  final service = MailService();
  final newMails = <Mail>[];

  for (final item in accountsJson) {
    if (item is! Map<String, dynamic>) continue;
    final account = Account.fromJson(item);
    if (!MailStore.isRealAccount(account)) continue;
    try {
      final raws = await service.fetchInbox(
        email: account.email,
        password: account.password,
        imapHost: account.imapHost,
        imapPort: int.tryParse(account.imapPort) ?? 993,
        smtpHost: account.smtpHost,
        smtpPort: int.tryParse(account.smtpPort) ?? 465,
        count: 20,
      );
      for (final raw in raws) {
        final mail = Mail.fromRaw(raw, account.email);
        if (!knownIds.contains(mail.id)) {
          knownIds.add(mail.id);
          newMails.add(mail);
        }
      }
    } catch (_) {
      // 单个账号失败不影响其它账号。
    }
  }

  if (newMails.isEmpty) return 0;

  // 把新邮件合并进本地 inbox（存到最前），避免下次重复通知。
  final merged = mergeNewMails(
    newMails.reversed.map((m) => m.toJson()).toList(),
    inboxJson,
  );
  await prefs.setString(kInboxKey, jsonEncode(merged));

  await showNewMailNotifications(newMails, isZh: isZh);
  return newMails.length;
}

/// 显示新邮件系统通知（前台实时推送与后台轮询共用）。
/// 每条一封；超过 3 封汇总为一条，避免刷屏。
Future<void> showNewMailNotifications(List<Mail> mails, {required bool isZh}) async {
  if (mails.isEmpty) return;
  final androidDetails = AndroidNotificationDetails(
    _channelId,
    isZh ? _channelNameZh : _channelNameEn,
    channelDescription: isZh ? _channelDescZh : _channelDescEn,
    importance: Importance.high,
    priority: Priority.high,
    playSound: true,
  );
  final details = NotificationDetails(android: androidDetails);

  if (mails.length <= 3) {
    for (final m in mails) {
      await _notifications.show(
        m.id.hashCode,
        isZh ? '新邮件 · ${m.from}' : 'New mail · ${m.from}',
        m.subject,
        details,
      );
    }
  } else {
    await _notifications.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      isZh ? '${mails.length} 封新邮件' : '${mails.length} new messages',
      mails.first.subject,
      details,
    );
  }
}
