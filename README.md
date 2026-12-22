# Amail

> 一个 App，收下所有邮箱。

Amail 是一款基于 Flutter 的安卓多邮箱客户端，把多个邮箱账号整合到同一个收件箱里，专注收件、发件、标红与 AI 邮件来源分析。

## 功能特性

- **多账号整合**：支持同时登录多个邮箱，在首页分别管理，也可查看总收件箱
- **真实邮箱内核**：通过 IMAP 收信、SMTP 发信，不依赖任何中转服务器
- **端侧 AI 来源分析**：根据发件域名、关键词与显示名，给出「正常 / 关注 / 可疑 / 高危」风险等级
- **标红与置顶**：星标重要邮件、置顶常用邮件
- **滑动操作**：左滑删除（移入回收站，15 天自动清除）/ 置顶 / 标红，右滑回信
- **发件附件**：发送邮件时可添加本地附件
- **附件下载与打开**：按需从服务器下载附件并调用系统应用打开
- **富文本邮件**：用系统 WebView 内核渲染 HTML 邮件，图片、表格、排版正常显示，邮件内链接一键跳转浏览器
- **暗夜模式**：跟随系统，也可在设置中切换浅色 / 深色
- **本地缓存**：邮件缓存在本机，离线也能查看
- **检查更新**：设置页内直接检测 GitHub 上的新版本
- **多语言**：支持简体中文与 English，默认跟随系统语言，也可在设置中手动切换

## 下载安装

前往 [Releases](https://github.com/MRJOAK2007/Amail/releases/latest) 下载最新的 `Amail-v1.0.1.apk`，在手机上安装即可（需允许安装未知来源应用）。安装包会覆盖旧版本，账号与邮件缓存会保留。

> 要求 Android 4.4（API 19）及以上。

## 支持的邮箱服务商

| 服务商 | IMAP | SMTP | 登录凭据 |
| --- | --- | --- | --- |
| QQ 邮箱 / Foxmail | imap.qq.com:993 | smtp.qq.com:465 | 16 位授权码 |
| 网易 163 / 126 / yeah | imap.163.com:993 | smtp.163.com:465 | 客户端授权码 |
| Gmail | imap.gmail.com:993 | smtp.gmail.com:465 | 应用专用密码 |
| Outlook（企业 / 学校） | outlook.office365.com:993 | smtp.office365.com:587 | 账号密码（需管理员允许基本认证） |
| 阿里云邮箱 | imap.aliyun.com:993 | smtp.aliyun.com:465 | 邮箱密码 |
| 139 邮箱 | imap.139.com:993 | smtp.139.com:465 | 客户端授权码 |
| 其他邮箱 | 手动填写 | 手动填写 | 依服务商而定 |

> 个人版 Outlook / Hotmail 自 2024 年起不再支持密码登录 IMAP/SMTP，仅接受 OAuth，当前版本暂不支持。

## 如何获取授权码

QQ、网易等国内邮箱不允许第三方客户端直接使用登录密码，需要先用网页版邮箱开启 IMAP/SMTP 服务并生成授权码：

1. 浏览器打开对应邮箱网页版并登录
2. 进入「设置 → 账号与安全 / POP3,SMTP,IMAP」
3. 开启 IMAP/SMTP 服务
4. 按提示完成短信验证，生成授权码
5. 在 Amail 登录页把授权码填入密码框（不是邮箱登录密码）

## 技术栈

- Flutter 3.0 / Dart 2.17
- `enough_mail` —— IMAP / SMTP 邮件内核
- `shared_preferences` —— 本地配置与邮件缓存
- `file_picker` —— 附件选择
- `path_provider` + 自写 MethodChannel / FileProvider —— 附件保存与打开
- `url_launcher` —— 打开外部链接
- `webview_flutter` —— 渲染 HTML 富文本邮件

## 构建

```bash
flutter pub get
flutter build apk --release
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`。

## 隐私说明

邮箱地址、授权码与本地邮件缓存仅保存在你的设备本机，不会上传到任何第三方服务器。App 直接连接你所填写的邮箱服务器收发邮件。

## 免责声明

本项目仅用于学习与个人使用。请使用官方授权码登录，遵守各邮箱服务商的服务条款。
