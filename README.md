🌐 [中文版](README.md) | [English](README.md#english) | [Releases](https://github.com/MRJOAK2007/Amail/releases)
# Amail

> 一个 App，收下所有邮箱。

Amail 是一款基于 Flutter 的安卓多邮箱客户端，把多个邮箱账号整合到同一个收件箱里，专注收件、发件、星标与 AI 邮件来源分析。

## 功能特性

- **多账号整合**：支持同时登录多个邮箱，在首页分别管理，也可查看总收件箱
- **真实邮箱内核**：通过 IMAP 收信、SMTP 发信，不依赖任何中转服务器
- **端侧 AI 来源分析**：根据发件域名、关键词与显示名，给出「正常 / 关注 / 可疑 / 高危」风险等级
- **星标与置顶**：星标重要邮件、置顶常用邮件
- **全部已读**：收件箱 / 未读邮件文件夹一键把未读邮件标为已读，并同步到服务器
- **滑动操作**：左滑删除（移入回收站，15 天自动清除）/ 置顶 / 星标，右滑回信
- **发件附件**：发送邮件时可添加本地附件
- **附件下载与打开**：按需从服务器下载附件并调用系统应用打开
- **富文本邮件**：用系统 WebView 内核渲染 HTML 邮件，图片、表格、排版正常显示，邮件内链接一键跳转浏览器
- **全屏编辑**：写信 / 回复时正文可切换到全屏编辑
- **Material You 主题**：设置 → 主题设置，可切换跟随系统 / 浅色 / 深色 / 纯黑模式，从预置色或调色板任选主题色，自动生成整套配色并应用到全 App，另有多种色彩风格

---

## 支持的邮箱服务商

✅ **全球通用服务商（Gmail, Outlook, Yahoo 等）**
| 中文名 | 英文名 | 登录方式 |
|--------|---------|-----------|
| Gmail | Gmail | 应用专用密码 |
| Outlook | Outlook | 密码（仅企业/学校账号；个人 @outlook.com/@hotmail.com 需 OAuth，暂不支持） |
| Yahoo Mail | Yahoo Mail | 应用专用密码 |
| iCloud | iCloud | 应用专用密码 |
| AOL Mail | AOL Mail | 应用专用密码 |
| GMX | GMX | 密码 |
| mail.com | mail.com | 密码 |
| Zoho Mail | Zoho Mail | 应用专用密码（付费账户） |
| Fastmail | Fastmail | 应用专用密码 |

🇨🇳 **国内常用服务商（仅简体中文界面显示）**
| 中文名 | 英文名 | 登录方式 |
|--------|---------|-----------|
| QQ 邮箱 | QQ Mail | 授权码 |
| 网易邮箱 | NetEase Mail | 授权码（163 / 126 / yeah.net） |
| 阿里云邮箱 | Aliyun Mail | 密码 |
| 139 邮箱 | 139 Mail | 客户端授权码 |

> 💡 **提示**：输入邮箱地址（如 `a@gmail.com`）后，Amail 会自动识别服务商并预填 IMAP/SMTP 服务器配置。

---

## 下载安装

前往 [Releases](https://github.com/MRJOAK2007/Amail/releases) 下载安装包，当前最新可下载版本为 [Amail-v1.0.4-beta2.apk](https://github.com/MRJOAK2007/Amail/releases/download/v1.0.4-beta2/Amail-v1.0.4-beta2.apk)（测试版，24.29 MB）。在手机上安装即可（需允许安装未知来源应用）。注意：本版起包名改为 `com.mrjoak.amail`，**无法直接覆盖旧版**，需先卸载旧版再安装，之后重新登录邮箱账号。

> 要求 Android 4.4（API 19）及以上。

---

## 构建

```bash
flutter pub get
flutter build apk --release
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`。

---

## 隐私说明

Amail 不收集用户数据。所有账号、密码、邮件内容、附件均**仅保存在本机**，不会上传至任何服务器。AI 分析全程在手机本地运行，不联网、不调用云端 API。

---

## 开源协议

MIT License —— 可自由使用、修改、分发。源码完全公开：https://github.com/MRJOAK2007/Amail

---

<a name="english"></a>
# English

> One App, All Your Mail.

Amail is an open-source, privacy-first Android email client that connects directly to your mail server (IMAP/SMTP). Your accounts and emails are **stored only on your device**, never uploaded or synced to any cloud.

### Features

- **Multi-account inbox**: Manage multiple mailboxes in one unified view
- **Real mail engine**: IMAP/SMTP native support — no proxy servers
- **On-device AI analysis**: Detects phishing & spam locally — no network calls
- **Star & pin**: Mark important messages and keep them visible
- **Mark all as read**: One-tap to clear unread status across folders
- **Swipe actions**: Left swipe → delete/pin/star; Right swipe → reply
- **Attachment handling**: Send local files; download & open attachments from server
- **HTML rendering**: WebView-powered rich-text display with full formatting
- **Full-screen compose**: Expand message body for focused editing
- **Material You theming**: Light/dark/black mode + dynamic color system

### Supported Providers

✅ **Globally available**
| Provider | Auth method |
|----------|-------------|
| Gmail | App password |
| Outlook | Password (work/school accounts only) |
| Yahoo Mail | App password |
| iCloud | App-specific password |
| AOL Mail | App password |
| GMX | Password |
| mail.com | Password |
| Zoho Mail | App password (paid plans only) |
| Fastmail | App password |

> 💡 Type your email address (e.g., `a@gmail.com`) — Amail auto-detects the provider and fills correct settings.

### Download & Install

Download the latest available APK: [Amail-v1.0.4-beta2.apk](https://github.com/MRJOAK2007/Amail/releases/download/v1.0.4-beta2/Amail-v1.0.4-beta2.apk) (prerelease, 24.29 MB) — see all builds on [Releases](https://github.com/MRJOAK2007/Amail/releases). Note: starting with this build the package ID changed to `com.mrjoak.amail`, so you must uninstall the previous version before installing and sign in again.

Install on Android 4.4+ (API 19). This is a direct upgrade — your accounts and cached emails remain intact.

### Build from source

```bash
flutter pub get
flutter build apk --release
```

Output: `build/app/outputs/flutter-apk/app-release.apk`

### Privacy Policy

Amail collects zero user data. All credentials, emails, and attachments stay **on-device only**, never transmitted. AI analysis runs entirely offline — no internet required.

### License

MIT License — Free to use, modify, and distribute. Source code: https://github.com/MRJOAK2007/Amail