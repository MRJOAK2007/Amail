import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_mail/mail_html_view.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 模拟 Steam 营销/订单邮件：嵌套表格布局 + 内联样式 + 条件注释 + 远程图片 + DOCTYPE。
const String _steamHtml = '''
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:v="urn:schemas-microsoft-com:vml">
<head>
<meta http-equiv="Content-Type" content="text/html; charset=UTF-8" />
<title>Steam</title>
<style type="text/css">
  body,table td,a{-webkit-text-size-adjust:100%}
  @media screen and (max-width: 600px) { .mobile { display:block !important; } }
</style>
<!--[if mso]><xml><o:OfficeDocumentSettings></o:OfficeDocumentSettings></xml><![endif]-->
</head>
<body style="margin:0;padding:0;background-color:#1b2838">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#1b2838">
    <tr><td align="center" style="padding: 30px 20px;">
      <table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0">
        <tr><td style="font-size:14px;color:#c6d4df">
          <h1 style="font-size:22px;color:#ffffff">Thank you for your purchase</h1>
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
            <tr>
              <td width="184" valign="top"><a href="https://store.steampowered.com/app/570"><img src="https://cdn.cloudflare.steamstatic.com/steam/apps/570/header.jpg" width="184" height="69" alt="Dota 2" /></a></td>
              <td valign="top"><a href="https://store.steampowered.com/app/570" style="color:#67c1f5">Dota 2</a></td>
            </tr>
          </table>
          <!--[if gte mso 9]><v:rect xmlns:v="urn:schemas-microsoft-com:vml" fill="true"><v:fill type="frame" src="https://cdn.cloudflare.steamstatic.com/steam/apps/570/bg.jpg" /><![endif]-->
          <div style="background-image:url('https://cdn.cloudflare.steamstatic.com/steam/apps/570/bg.jpg');height:300px;width:600px">
            Save 50% on Dota 2 this week only
          </div>
          <!--[if gte mso 9]></v:rect><![endif]-->
          <p>You received this email because you made a purchase on Steam.</p>
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>
''';

void main() {
  group('邮件 HTML 清洗（交给 WebView 渲染前）', () {
    test('移除脚本/条件注释/meta，保留正文、表格结构与邮件自带样式表', () {
      final s = sanitizeMailHtml(_steamHtml);
      expect(s, isNot(contains('<!--')));
      expect(s, isNot(contains('<title>')));
      expect(s, isNot(contains('<meta')));
      expect(s, contains('@media'), reason: '邮件自带的媒体查询要保留，用于手机自适应');
      expect(s, contains('<table'));
      expect(s, contains('Thank you for your purchase'));
      expect(s, contains('Save 50% on Dota 2 this week only'));
    });

    test('行内事件属性被移除', () {
      final s = sanitizeMailHtml('<a href="https://x.y" onclick="steal()" onmouseover=\'x()\'>ok</a>');
      expect(s.toLowerCase(), isNot(contains('onclick')));
      expect(s.toLowerCase(), isNot(contains('onmouseover')));
      expect(s, contains('href="https://x.y"'));
    });

    test('未替换的 cid 图片被移除，远程图片保留', () {
      final s = sanitizeMailHtml(
          '<p>hi</p><img src="cid:abc"><img src="https://x.example/a.png">');
      expect(s, isNot(contains('cid:')));
      expect(s, contains('https://x.example/a.png'));
    });

    test('script 标签即使没有闭合也被移除', () {
      final s = sanitizeMailHtml('<p>a</p><script>alert(1)</script><p>b</p>');
      expect(s, isNot(contains('alert')));
      expect(s, contains('<p>a</p><p>b</p>'));
    });
  });

  group('WebView 文档包装', () {
    test('包含手机视口（禁止整体缩放）、图片/表格自适应规则和主题文字颜色', () {
      final doc = buildMailHtmlDocument('<p>正文</p>', isDark: false);
      expect(doc, contains('width=device-width'));
      expect(doc, contains('minimum-scale=1.0'));
      expect(doc, contains('max-width:100%!important'));
      expect(doc, contains('color:#101D30'));
      expect(doc, contains('<p>正文</p>'));

      final dark = buildMailHtmlDocument('<p>正文</p>', isDark: true);
      expect(dark, contains('color:#E6EAF0'));
    });
  });

  testWidgets('无 HTML 时显示纯文本且不创建 WebView', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: MailHtmlBody(htmlBody: '', plainBody: '纯文本正文')),
    ));
    expect(find.text('纯文本正文'), findsOneWidget);
    expect(find.byType(WebView), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
