import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 清洗邮件 HTML：移除脚本/外链/表单/内嵌框架等危险或无关内容，
/// **保留邮件自带的 <style>**（Steam 等邮件靠媒体查询做手机自适应排版）。
/// 渲染交给系统 WebView（与 QQ 邮箱同一方案），表格/图片/排版都由浏览器内核处理。
String sanitizeMailHtml(String html) {
  var s = html;
  // 注释（含 Outlook 条件注释）
  s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  // 整块危险/无关内容：脚本、内嵌框架、表单、meta、外链样式表、标题
  s = s.replaceAll(
    RegExp(r'<(script|iframe|object|embed|form|meta|link|title)\b[^>]*>[\s\S]*?</\1\s*>',
        caseSensitive: false),
    '',
  );
  s = s.replaceAll(
    RegExp(r'<(script|iframe|object|embed|form|meta|link|title)\b[^>]*/?>',
        caseSensitive: false),
    '',
  );
  // 行内事件属性（onclick 等）一律移除；\x22/\x27 分别是双引号和单引号
  s = s.replaceAll(
    RegExp(r'\s+on[a-z]+\s*=\s*(?:\x22[^\x22]*\x22|\x27[^\x27]*\x27|[^\s>]+)', caseSensitive: false),
    '',
  );
  // 未成功替换成 data URI 的 cid 图片直接移除（src 非法会显示破图）
  s = s.replaceAll(RegExp(r'<img\b[^>]*cid:[^>]*>', caseSensitive: false), '');
  return s;
}

/// 把清洗后的邮件 HTML 包成完整网页：手机视口、禁止整体缩放、超宽内容压回屏幕宽度。
String buildMailHtmlDocument(String sanitizedHtml, {required bool isDark}) {
  final textColor = isDark ? '#E6EAF0' : '#101D30';
  return '''<!DOCTYPE html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, minimum-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html{overflow-x:hidden;-webkit-text-size-adjust:100%}
body{margin:0;padding:12px 16px 24px;background:transparent;color:$textColor;width:100%;
  box-sizing:border-box;font-family:Roboto,"Noto Sans SC","PingFang SC","Microsoft YaHei",Arial,sans-serif;
  font-size:15px;line-height:1.6;word-wrap:break-word;overflow-wrap:break-word}
img,video{max-width:100%!important;height:auto!important}
table,div{max-width:100%!important}
pre{white-space:pre-wrap}
</style></head>
<body>$sanitizedHtml</body></html>''';
}

/// 邮件正文：占满父级给定的高度。
/// 有 HTML 原文时用系统 WebView 渲染富文本并在区域内自行滚动（内容由浏览器排版，
/// 不依赖高度测量，永远不会被截断）；无 HTML 时显示可滚动的纯文本。
class MailHtmlBody extends StatelessWidget {
  final String htmlBody;
  final String plainBody;

  const MailHtmlBody({
    Key? key,
    required this.htmlBody,
    required this.plainBody,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (htmlBody.trim().isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Text(plainBody, style: const TextStyle(fontSize: 15, height: 1.6)),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final document = buildMailHtmlDocument(
        sanitizeMailHtml(htmlBody), isDark: isDark);
    return WebView(
      initialUrl: Uri.dataFromString(document, mimeType: 'text/html', encoding: utf8).toString(),
      javascriptMode: JavascriptMode.disabled,
      backgroundColor: Colors.transparent,
      // 邮件里的链接（按钮/文字链接）一律交给系统默认浏览器打开。
      // 不先用 canLaunchUrl 判断：Android 11+ 若未声明 queries 会误判为无应用而静默失败。
      navigationDelegate: (request) async {
        final url = request.url;
        if (url == 'about:blank' || url.startsWith('data:')) {
          return NavigationDecision.navigate;
        }
        final uri = Uri.tryParse(url);
        if (uri != null &&
            (uri.isScheme('http') || uri.isScheme('https') || uri.isScheme('mailto'))) {
          try {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (_) {}
        }
        return NavigationDecision.prevent;
      },
    );
  }
}
