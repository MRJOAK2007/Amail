// Amail 多语言支持。
//
// 以中文原文为键：界面代码中写 tr('收件箱')，英文环境下查 [_en] 得到译文，
// 查不到时原样显示中文，因此漏译不会导致界面出现空白或键名。
//
// 新增一种语言：复制一份 [_en] 这样的字典，并在 [_dicts] 与 [languageOptions]
// 中登记即可。

import 'dart:ui' show window;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 当前语言设置：'system'（跟随系统）、'zh'（简体中文）、'en'（English）。
/// 设置页修改后通知整个 App 重建界面。
final ValueNotifier<String> appLanguageNotifier = ValueNotifier<String>('system');

const String kLanguagePref = 'app_language';

/// 可选语言（顺序即设置页显示顺序）。值为 null 表示跟随系统。
const List<MapEntry<String?, String>> languageOptions = [
  MapEntry(null, '跟随系统'),
  MapEntry('zh', '简体中文'),
  MapEntry('en', 'English'),
];

const Map<String, Map<String, String>> _dicts = {
  'en': _en,
};

/// 当前界面应使用的语言代码（'zh' 或 'en'）。
String currentLanguageCode() {
  final setting = appLanguageNotifier.value;
  // 手动选择简体中文时直接返回 zh，不能交给系统语言判断（系统为英文时会错切成英文）。
  if (setting == 'zh') return 'zh';
  if (setting != 'system' && _dicts.containsKey(setting)) return setting;
  return systemLanguageCode();
}

/// 系统语言：中文（简体/繁体及各地区）返回 'zh'，其余一律按英文显示。
String systemLanguageCode() {
  Locale? locale;
  try {
    final binding = WidgetsBinding.instance;
    locale = binding.platformDispatcher.locale;
  } catch (_) {}
  final lang = locale?.languageCode ?? 'zh';
  return lang.toLowerCase().startsWith('zh') ? 'zh' : 'en';
}

/// 应用根组件应强制使用的 Locale；跟随系统时返回 null 交给 Flutter 自行决定。
Locale? resolvedLocale() {
  final setting = appLanguageNotifier.value;
  if (setting == 'system') return null;
  if (setting == 'zh') return const Locale('zh');
  if (setting == 'en') return const Locale('en');
  return null;
}

/// 翻译一段不含变量的文字。
String tr(String zh) {
  if (currentLanguageCode() == 'zh') return zh;
  return _en[zh] ?? zh;
}

/// 翻译含变量的文字。中文里用 {0} {1} 表示变量，按顺序填入 [args]。
String trf(String zh, List<Object?> args) {
  var s = tr(zh);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// 英文翻译表。键必须与代码中的中文原文完全一致。
const Map<String, String> _en = {
  '内容显示异常：{0}': "Content failed to render: {0}",
  '授权码': "Authorization code",
  '连接超时': "Connection timed out",
  '请检查网络后重试': "Check your network and try again",
  '加密连接建立失败': "Failed to establish a secure connection",
  '请检查网络环境（代理/VPN）后重试': "Check your network (proxy/VPN) and try again",
  '无法连接到邮件服务器': "Unable to reach the mail server",
  '请检查网络，或核对高级设置里的服务器地址': "Check your network, or verify the server addresses under Advanced settings",
  '被对方服务器拒绝登录': "Login rejected by the server",
  '请登录网页版邮箱，在设置中开启 IMAP/SMTP 服务后再试': "Sign in to the web mailbox, enable IMAP/SMTP in its settings, then try again",
  '该账号不支持密码登录': "This account does not support password sign-in",
  '微软个人账号需使用 OAuth 授权，本版本暂不支持；请改用企业或学校账号': "Personal Microsoft accounts require OAuth, which is not supported in this version; use a work or school account instead",
  '邮箱或授权码不正确': "Incorrect email address or authorization code",
  '请先在邮箱网页版「设置」中开启 IMAP/SMTP 服务，并使用授权码（非登录密码）': "Enable IMAP/SMTP in the web mailbox settings first, and use an authorization code (not your sign-in password)",
  '授权码不是登录密码，请到邮箱网页版设置中重新生成并开启 IMAP/SMTP 服务': "The authorization code is not your sign-in password. Generate a new one in the web mailbox settings and enable IMAP/SMTP",
  '服务器拒绝了本次登录': "The server rejected this sign-in",
  '请确认邮箱已开启 IMAP/SMTP 服务，且使用的是授权码而非登录密码': "Make sure IMAP/SMTP is enabled for the mailbox and that you are using an authorization code, not your sign-in password",
  '服务器拒绝登录（无详细信息）': "Login rejected by the server (no details)",
  '无法打开文件': "Unable to open the file",
  '操作失败': "Operation failed",
  '请稍后重试': "Please try again later",
  '正常': "Normal",
  '昨天': "Yesterday",
  '{0}月{1}日': "{0}/{1}",
  '发信域名为常见可信服务商': "The sender domain belongs to a common trusted provider",
  '发信域名非主流服务商，需留意': "The sender domain is not a mainstream provider; stay alert",
  '包含敏感词“{0}”': "Contains the sensitive word \"{0}\"",
  '显示名声称银行，但发信域名不匹配': "The display name claims to be a bank, but the sender domain does not match",
  '关注': "Caution",
  '可疑': "Suspicious",
  '高危': "High risk",
  '正在连接 {0} …': "Connecting to {0} …",
  '验证成功': "Verified",
  '验证失败': "Verification failed",
  '正在收取 {0} …': "Fetching {0} …",
  '已同步 {0} 封新邮件': "Synced {0} new messages",
  '同步失败': "Sync failed",
  '找不到发件账号 {0}': "No sending account found for {0}",
  '正在发送 …': "Sending …",
  '(无主题)': "(No subject)",
  '我': "Me",
  '收件人：{0}\n\n{1}': "To: {0}\n\n{1}",
  '刚刚': "Just now",
  '本机发出邮件': "Sent from this device",
  '发送成功': "Sent",
  '发送失败': "Failed to send",
  'QQ 邮箱': "QQ Mail",
  '如何获取{0}': "How to get {0}",
  '知道了': "Got it",
  '确定': "OK",
  '服务器地址不完整': "Incomplete server settings",
  '请填写 IMAP 与 SMTP 服务器地址，可在服务商官网的帮助中心查到。': "Enter both the IMAP and SMTP server addresses. You can find them in the provider's help center.",
  '添加失败': "Failed to add",
  '登录失败': "Sign-in failed",
  '已添加 {0}': "Added {0}",
  '已登录 {0}': "Signed in to {0}",
  '已登录，但收取邮件失败：{0}': "Signed in, but fetching messages failed: {0}",
  '添加邮箱': "Add account",
  '一个 App，收下所有邮箱': "One app for all your mailboxes",
  '邮箱服务商': "Mail provider",
  '个人 Outlook 账号已不支持密码登录，仅企业/学校账号可用。': "Personal Outlook accounts no longer support password sign-in; only work or school accounts can be used.",
  '请展开下方「高级：服务器设置」填写 IMAP / SMTP 地址。': "Expand \"Advanced: Server settings\" below to enter the IMAP / SMTP addresses.",
  '邮箱地址': "Email address",
  '请输入有效的邮箱地址': "Enter a valid email address",
  '请输入{0}': "Enter {0}",
  '收起服务器设置': "Hide server settings",
  '高级：服务器设置': "Advanced: Server settings",
  'IMAP 主机': "IMAP host",
  '端口': "Port",
  'SMTP 主机': "SMTP host",
  '添加账号': "Add account",
  '登录': "Sign in",
  '如何获取{0}？': "How to get {0}?",
  '凭据仅保存在本机，不会上传到任何服务器。登录时将直接连接你的邮箱服务器验证。': "Credentials are stored only on this device and never uploaded. Sign-in connects directly to your mail server for verification.",
  '主页': "Home",
  '总收件箱': "All inboxes",
  '已发送': "Sent",
  '设置': "Settings",
  '写邮件': "Compose",
  '搜索邮件': "Search mail",
  '常用文件夹': "Folders",
  '全部收件箱': "All inboxes",
  '全部未读邮件': "All unread",
  '全部已发邮件': "All sent",
  '全部星标邮件': "All starred",
  '回收站': "Trash",
  '我的邮箱': "My mailboxes",
  '添加邮箱账号': "Add mailbox account",
  '“{0}” · {1} 封': "\"{0}\" · {1} messages",
  '没有找到匹配的邮件': "No matching messages",
  '收件箱': "Inbox",
  '未读邮件': "Unread",
  '星标邮件': "Starred",
  '已收到 {0} 封新邮件': "Received {0} new messages",
  '已是最新': "Up to date",
  '已标红 {0} 封邮件': "Flagged {0} messages",
  '已取消标红 {0} 封邮件': "Removed flag from {0} messages",
  '已将 {0} 封邮件恢复到收件箱': "Restored {0} messages to Inbox",
  '已将 {0} 封邮件移入回收站，15 天后自动清除': "Moved {0} messages to Trash; they will be deleted after 15 days",
  '撤销': "Undo",
  '已移入回收站，15 天后自动清除': "Moved to Trash; it will be deleted after 15 days",
  '剩余 {0} 天后自动清除': "Deleted in {0} days",
  '已恢复到收件箱': "Restored to Inbox",
  '恢复': "Restore",
  '退出多选': "Exit selection",
  '已选 {0} 项': "{0} selected",
  '取消全选': "Deselect all",
  '全选': "Select all",
  '标红': "Flag",
  '删除': "Delete",
  '同步邮件': "Sync",
  '新邮件通知': "New mail notifications",
  '每 15 分钟检查一次，收到新邮件时提醒': "Checks every 15 minutes and alerts you about new mail",
  '需要通知权限才能显示新邮件提醒，请到系统设置中开启': "Notification permission is required to show new mail alerts. Please enable it in system settings.",
  '去设置': "Open settings",
  '多选': "Select",
  '左滑：置顶 / 红标 / 删除    右滑：回信': "Swipe left: pin / flag / delete    Swipe right: reply",
  '收件箱还没有邮件': "No messages yet",
  '下拉即可从服务器收取邮件\n也可以点右上角的同步按钮': "Pull down to fetch messages from the server\nor tap the sync button in the top right",
  '回信': "Reply",
  '取消置顶': "Unpin",
  '置顶': "Pin",
  '取消红标': "Remove flag",
  '红标': "Flag",
  '邮件详情': "Message",
  '取消标红': "Remove flag",
  '转发': "Forward",
  '发件人：{0} <{1}>': "From: {0} <{1}>",
  '账号：{0}': "Account: {0}",
  '时间：{0}': "Time: {0}",
  'AI 来源分析：{0}（{1} 分）': "AI source analysis: {0} ({1} points)",
  '判断依据：{0}': "Why: {0}",
  '提示：AI 仅做来源风险提示，请自行核实后再操作。': "Note: the AI rating is only a risk hint. Verify before you act.",
  '附件': "Attachments",
  '正在下载 {0} …': "Downloading {0} …",
  '下载失败：附件信息缺失，请先同步邮箱': "Download failed: attachment info missing; sync the mailbox first",
  '已保存：{0}': "Saved: {0}",
  '下载失败：{0}': "Download failed: {0}",
  '标红这封邮件': "Flag this message",
  '删除（移入回收站）': "Delete (move to Trash)",
  '\n\n---------- 转发邮件 ----------\n发件人：{0} <{1}>\n时间：{2}\n主题：{3}\n\n{4}': "\n\n---------- Forwarded message ----------\nFrom: {0} <{1}>\nDate: {2}\nSubject: {3}\n\n{4}",
  '\n\n---------- 原邮件 ----------\n发件人：{0} <{1}>\n{2}': "\n\n---------- Original message ----------\nFrom: {0} <{1}>\n{2}",
  '选择发件邮箱': "Choose sending account",
  '发件人：': "From:",
  '请填写收件人': "Enter a recipient",
  '请先登录一个邮箱账号再发信': "Sign in to a mailbox account before sending",
  '发送失败：{0}': "Failed to send: {0}",
  '已通过 {0} 发送': "Sent via {0}",
  '回复邮件': "Reply",
  '转发邮件': "Forward",
  '发送': "Send",
  '收件人': "To",
  '主题': "Subject",
  '正文……': "Write your message…",
  '添加附件': "Add attachment",
  '{0} 个附件': "{0} attachments",
  '正在检查更新…': "Checking for updates…",
  '检查更新': "Check for updates",
  '暂时无法获取版本信息，请检查网络后重试。\n\n如果仓库还没有发布版本，请稍后再试。': "Unable to get version information. Check your network and try again.\n\nIf no release has been published yet, try again later.",
  '暂时无法连接版本服务器。你可前往 GitHub 仓库查看最新版本。': "Unable to reach the version server. You can visit the GitHub repository to check the latest version.",
  '前往仓库': "Visit repository",
  '发现新版本': "Update available",
  '已是最新版本': "You are up to date",
  '当前版本：v{0}': "Current version: v{0}",
  '最新版本：{0}': "Latest version: {0}",
  '可前往 GitHub 下载安装最新版。': "Go to GitHub to download the latest version.",
  '取消': "Cancel",
  '前往下载': "Download",
  '账号': "Accounts",
  '移除账号': "Remove account",
  '退出登录': "Sign out",
  '跟随系统': "Follow system",
  '浅色模式': "Light",
  '暗夜模式': "Dark",
  '其他': "Other",
  '当前版本 v{0}': "Version v{0}",
  '关于软件': "About",
  '版本、GitHub 链接': "Version and GitHub link",
  '立即同步所有邮箱': "Sync all mailboxes now",
  '正在同步…': "Syncing…",
  '同步完成，收到 {0} 封新邮件': "Sync complete, received {0} new messages",
  '部分邮箱同步失败：{0}': "Some mailboxes failed to sync: {0}",
  'Amail 直接连接你的邮箱服务器：通过 IMAP 收取、SMTP 发送邮件。授权码与账号仅保存在本机，不会上传到任何服务器。': "Amail connects directly to your mail server: it receives via IMAP and sends via SMTP. Authorization codes and accounts are stored only on this device and never uploaded.",
  '版本 {0} · 真实邮箱内核': "Version {0} · Real mail engine",
  '一个 App，收下所有邮箱。支持收件、发件、标红、滑动操作与 AI 来源分析。': "One app for all your mailboxes. Receive, send, flag, swipe actions and AI source analysis.",
  'GitHub 仓库': "GitHub repository",
  '直接连接你的邮箱服务器收发邮件，凭据仅保存在本机。AI 来源分析在手机本地完成，不联网。': "Connects directly to your mail server. Credentials stay on this device. AI source analysis runs locally, offline.",
  '网易邮箱': "NetEase Mail",
  '阿里云邮箱': "Aliyun Mail",
  '139 邮箱': "139 Mail",
  '其他邮箱': "Other",
  '应用专用密码': "App password",
  '密码': "Password",
  '客户端授权码': "Client authorization code",
  '密码 / 授权码': "Password / authorization code",
  '语言': "Language",
  '简体中文': "简体中文",
  '1. 电脑浏览器打开 mail.qq.com 并登录\n2. 进入「设置」→「账号」\n3. 开启「IMAP/SMTP 服务」\n4. 按提示用手机发短信验证，生成授权码（16 位字母）\n5. 把授权码填到上方密码框（不是 QQ 登录密码）': "1. Open mail.qq.com in a desktop browser and sign in\n2. Go to \"Settings\" → \"Account\"\n3. Enable \"IMAP/SMTP Service\"\n4. Follow the prompts to verify by SMS and generate an authorization code (16 letters)\n5. Enter the authorization code in the password field above (not your QQ password)",
  '1. 电脑浏览器打开 mail.163.com（126 邮箱为 mail.126.com）并登录\n2. 进入「设置」→「POP3/SMTP/IMAP」\n3. 开启 IMAP/SMTP 服务\n4. 新增授权码并复制\n5. 把授权码填到上方密码框（不是邮箱登录密码）': "1. Open mail.163.com in a desktop browser (mail.126.com for 126) and sign in\n2. Go to \"Settings\" → \"POP3/SMTP/IMAP\"\n3. Enable IMAP/SMTP service\n4. Create an authorization code and copy it\n5. Enter the authorization code in the password field above (not your mailbox password)",
  '1. 打开 myaccount.google.com/security\n2. 开启「两步验证」\n3. 搜索并进入「应用专用密码」，生成一个（16 位）\n4. 去掉空格后填到上方密码框': "1. Open myaccount.google.com/security\n2. Turn on \"2-Step Verification\"\n3. Search for \"App passwords\" and create one (16 characters)\n4. Remove the spaces and enter it in the password field above",
  '微软个人账号（@outlook / @hotmail / @live）自 2024 年 9 月 16 日起不再支持用密码登录 IMAP/SMTP，只接受 OAuth 授权，本版本暂不支持。\n\n企业或学校账号在管理员允许 IMAP 基本身份验证时可用账号密码登录。': "Personal Microsoft accounts (@outlook / @hotmail / @live) no longer support signing in to IMAP/SMTP with a password as of September 16, 2024; only OAuth is accepted, which this version does not support.\n\nWork or school accounts can sign in with a password when the administrator allows IMAP basic authentication.",
  '登录网页版阿里邮箱，在「设置」中开启 IMAP/SMTP 服务，然后填写邮箱登录密码。': "Sign in to the Aliyun Mail web version, enable IMAP/SMTP service in its settings, then enter your mailbox password.",
  '打开中国移动 139 邮箱 App 或网页版，在「设置」→「账户与安全」中开启 IMAP/SMTP 服务并设置客户端授权码，然后填到上方密码框。': "Open the China Mobile 139 Mail app or web version, enable IMAP/SMTP service and set a client authorization code under \"Settings\" → \"Account & Security\", then enter it in the password field above.",
  // 国外常用服务商（显示名与授权帮助）
  'Yahoo Mail': "Yahoo Mail",
  'iCloud': "iCloud",
  'AOL Mail': "AOL Mail",
  'GMX': "GMX",
  'mail.com': "mail.com",
  'Zoho Mail': "Zoho Mail",
  'Fastmail': "Fastmail",
  '1. 电脑浏览器打开 login.yahoo.com/account/security 并登录\n2. 开启「两步验证」\n3. 进入「应用密码 / App passwords」生成一个\n4. 填到上方密码框（不是 Yahoo 登录密码）': "1. Open login.yahoo.com/account/security in a desktop browser and sign in\n2. Turn on \"Two-step verification\"\n3. Open \"App passwords\" and generate one\n4. Enter it in the password field above (not your Yahoo account password)",
  '1. 电脑浏览器打开 appleid.apple.com 并登录 Apple 账户\n2. 进入「登录与安全」→「App 专用密码」，生成一个\n3. 填到上方密码框（不是 Apple ID 密码）': "1. Open appleid.apple.com in a desktop browser and sign in with your Apple Account\n2. Go to \"Sign-In and Security\" → \"App-Specific Passwords\" and generate one\n3. Enter it in the password field above (not your Apple Account password)",
  '1. 电脑浏览器打开 login.aol.com 的「账户安全」页面并登录\n2. 开启「两步验证」\n3. 生成「应用密码」后填到上方密码框（不是 AOL 登录密码）': "1. Open the \"Account Security\" page at login.aol.com in a desktop browser and sign in\n2. Turn on \"Two-step verification\"\n3. Generate an \"App password\" and enter it in the password field above (not your AOL password)",
  '登录网页版 GMX，在「设置」→「POP3 & IMAP」中开启 IMAP，然后填写邮箱登录密码。': "Sign in to GMX on the web, enable IMAP under \"Settings\" → \"POP3 & IMAP\", then enter your mailbox password.",
  '登录网页版 mail.com，在「设置」→「POP3 & IMAP」中开启 IMAP，然后填写邮箱登录密码。': "Sign in to mail.com on the web, enable IMAP under \"Settings\" → \"POP3 & IMAP\", then enter your mailbox password.",
  '1. 电脑浏览器打开 accounts.zoho.com 并登录\n2. 进入「安全」→「应用专用密码」，生成一个并填到上方密码框\n3. 注意：Zoho Mail 个人免费版不提供 IMAP/SMTP，需为付费账户（ Forever Free 计划仅支持网页版）': "1. Open accounts.zoho.com in a desktop browser and sign in\n2. Go to \"Security\" → \"App Passwords\", generate one and enter it in the password field above\n3. Note: IMAP/SMTP is not available on the free personal plan; a paid Zoho Mail account is required",
  '1. 登录 Fastmail 网页版，进入「设置」→「隐私与安全」\n2. 在「应用密码」中为「邮件客户端」生成一个\n3. 填到上方密码框（不是 Fastmail 登录密码）': "1. Sign in to Fastmail on the web and go to \"Settings\" → \"Privacy & Security\"\n2. Under \"App passwords\", generate one for your mail client\n3. Enter it in the password field above (not your Fastmail password)",
  '选择「其他邮箱」后，展开下方「高级：服务器设置」，填写该邮箱服务商提供的 IMAP 与 SMTP 服务器地址。': "After choosing \"Other\", expand \"Advanced: Server settings\" below and enter the IMAP and SMTP server addresses provided by your mail provider.",
  // 主题设置页
  '主题设置': "Theme settings",
  '颜色': "Color",
  '主题模式、强调色与配色': "Theme mode, accent and colors",
  '浅色': "Light",
  '深色': "Dark",
  '纯黑': "Black",
  '主题色': "Accent color",
  '预览 · {0}': "Preview · {0}",
  '色彩风格': "Color style",
  '决定主题色如何展开为整套配色': "How the accent color expands into a full palette",
  '经典': "Tonal spot",
  '中性': "Neutral",
  '鲜艳': "Vibrant",
  '活泼': "Expressive",
  '黑白': "Monochrome",
  '主题色会根据所选颜色自动生成整套配色，改变后立即应用到整个应用。': "The accent color generates a full palette from your selection and applies it to the whole app instantly.",
  // 调色板
  '自定义颜色': "Custom color",
  '十六进制颜色值': "Hex color",
  '请输入 6 位十六进制颜色值': "Enter a 6-digit hex color",
  // 写信全屏编辑
  '全屏编辑': "Full screen",
  '编辑正文': "Edit message",
  '完成': "Done",
  // 全部已读
  '全部已读': "Mark all read",
  '没有未读邮件': "No unread messages",
  '已将 1 封邮件标为已读': "Marked 1 message as read",
  '已将 {0} 封邮件标为已读': "Marked {0} messages as read",
};
