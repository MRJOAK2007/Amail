import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_mail/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:enough_mail/enough_mail.dart' show SocketType;
import 'package:unified_mail/main.dart';
import 'package:unified_mail/mail_service.dart' show socketTypeForPort, RawMail;
import 'package:enough_mail/enough_mail.dart' show MimeMessage;

void main() {
  appLanguageNotifier.value = 'zh';
  group('服务商自动识别', () {
    test('常见域名识别到正确服务商', () {
      expect(providerForEmail('a@qq.com'), 'QQ 邮箱');
      expect(providerForEmail('a@vip.qq.com'), 'QQ 邮箱');
      expect(providerForEmail('a@163.com'), '网易邮箱');
      expect(providerForEmail('a@126.com'), '网易邮箱');
      expect(providerForEmail('a@gmail.com'), 'Gmail');
      expect(providerForEmail('a@outlook.com'), 'Outlook');
      expect(providerForEmail('a@aliyun.com'), '阿里云邮箱');
      expect(providerForEmail('a@139.com'), '139 邮箱');
    });

    test('未知域名回落到其他邮箱', () {
      expect(providerForEmail('a@my-company.org'), '其他邮箱');
      expect(providerForEmail('不是邮箱'), '其他邮箱');
    });

    test('易混淆域名不会误判', () {
      expect(providerForEmail('a@qq.example.com'), '其他邮箱');
      expect(providerForEmail('a@not163.com'), '其他邮箱');
    });
  });

  group('端口与加密方式匹配', () {
    test('993 是隐式 SSL，必须用 ssl 而非 starttls（QQ/163/Gmail/阿里/139/Outlook IMAP）', () {
      expect(socketTypeForPort(993), SocketType.ssl);
    });
    test('465 是隐式 SSL，用于 QQ/163/Gmail/阿里/139 的 SMTP', () {
      expect(socketTypeForPort(465), SocketType.ssl);
    });
    test('995 是隐式 SSL（POP3S）', () {
      expect(socketTypeForPort(995), SocketType.ssl);
    });
    test('587 是 STARTTLS，用于 Outlook 的 SMTP', () {
      expect(socketTypeForPort(587), SocketType.starttls);
    });
    test('143/25 明文端口走 STARTTLS 升级', () {
      expect(socketTypeForPort(143), SocketType.starttls);
      expect(socketTypeForPort(25), SocketType.starttls);
    });
  });

  group('错误信息翻译', () {
    test('授权码错误', () {
      final msg = describeMailError('MailException: A1 NO [AUTHENTICATIONFAILED] Login failed');
      expect(msg, contains('邮箱或授权码不正确'));
    });
    test('底层探测的 a001 NO 原文能识别为认证失败', () {
      final msg = describeMailError('a001 NO [AUTHENTICATIONFAILED] Invalid credentials');
      expect(msg, contains('邮箱或授权码不正确'));
      expect(msg, isNot(contains('null: null')));
    });
    test('服务器中文认证失败提示能识别', () {
      final msg = describeMailError('a001 NO 认证失败，密码错误');
      expect(msg, contains('邮箱或授权码不正确'));
    });
    test('网易 IMAP 原始拒绝文本保留便于排查', () {
      final msg = describeMailError('a001 NO Unsafe Login. Please contact 163');
      expect(msg, contains('被对方服务器拒绝登录'));
      expect(msg, contains('Unsafe Login'));
    });
    test('网络不通', () {
      final msg = describeMailError('SocketException: Failed host lookup');
      expect(msg, contains('无法连接到邮件服务器'));
    });
    test('超时', () {
      final msg = describeMailError('TimeoutException after 40 seconds');
      expect(msg, contains('连接超时'));
    });
    test('微软个人账号不支持密码登录', () {
      final msg = describeMailError('535 5.7.139 Authentication unsuccessful, basic authentication is disabled');
      expect(msg, contains('不支持密码登录'));
    });
    test('保留原始信息便于排查', () {
      final msg = describeMailError('A1 NO EXPIRED0 Please login');
      expect(msg, contains('EXPIRED0'));
    });
  });

  group('富文本邮件解析', () {
    test('保留 HTML 原文并去除纯文本里的图片标记差异', () {
      const raw = 'From: fanbox <noreply@fanbox.cc>\r\n'
          'To: me@qq.com\r\n'
          'Subject: test\r\n'
          'MIME-Version: 1.0\r\n'
          'Content-Type: multipart/alternative; boundary="b1"\r\n'
          '\r\n'
          '--b1\r\n'
          'Content-Type: text/plain; charset=utf-8\r\n'
          '\r\n'
          '纯文本正文\r\n'
          '--b1\r\n'
          'Content-Type: text/html; charset=utf-8\r\n'
          '\r\n'
          '<html><body><img src="https://img.example/pic.png"><p>富文本正文</p></body></html>\r\n'
          '--b1--\r\n';
      final mime = MimeMessage.parseFromText(raw);
      final mail = RawMail.fromMime(mime);
      expect(mail.htmlBody, contains('<img src="https://img.example/pic.png">'));
      expect(mail.htmlBody, contains('富文本正文'));
      expect(mail.body, contains('纯文本正文'));
    });

    test('cid 内嵌图片替换为 data URI', () {
      const raw = 'From: a <a@b.com>\r\n'
          'Subject: cid\r\n'
          'MIME-Version: 1.0\r\n'
          'Content-Type: multipart/related; boundary="b2"\r\n'
          '\r\n'
          '--b2\r\n'
          'Content-Type: text/html; charset=utf-8\r\n'
          '\r\n'
          '<img src="cid:pic1">\r\n'
          '--b2\r\n'
          'Content-Type: image/png\r\n'
          'Content-ID: <pic1>\r\n'
          'Content-Transfer-Encoding: base64\r\n'
          '\r\n'
          'iVBORw0KGgo=\r\n'
          '--b2--\r\n';
      final mime = MimeMessage.parseFromText(raw);
      final mail = RawMail.fromMime(mime);
      expect(mail.htmlBody, contains('data:image/png;base64,'));
      expect(mail.htmlBody, isNot(contains('cid:pic1')));
    });
  });

  group('升级清理', () {
    test('旧版快捷登录账号与演示邮件被清除，真实账号保留', () async {
      SharedPreferences.setMockInitialValues({
        'logged_in': true,
        'accounts': jsonEncode([
          {'email': 'demo@qq.com', 'provider': 'QQ 快捷登录', 'authType': '快捷登录',
            'password': '', 'imapHost': 'imap.qq.com', 'imapPort': '993',
            'smtpHost': 'smtp.qq.com', 'smtpPort': '465'},
          {'email': 'me@163.com', 'provider': '网易邮箱', 'authType': '授权码',
            'password': 'abcd', 'imapHost': 'imap.163.com', 'imapPort': '993',
            'smtpHost': 'smtp.163.com', 'smtpPort': '465'},
        ]),
        'inbox': jsonEncode([
          {'id': '12d1', 'accountEmail': 'demo@qq.com', 'from': '财务部', 'fromAddr': 'a@b.com',
            'subject': 's', 'body': 'b', 'time': '09:42'},
          {'id': 'real-1', 'accountEmail': 'me@163.com', 'from': '朋友', 'fromAddr': 'c@d.com',
            'subject': 's2', 'body': 'b2', 'time': '10:00'},
        ]),
      });
      final store = MailStore(await SharedPreferences.getInstance());
      expect(store.accounts.map((a) => a.email), ['me@163.com']);
      expect(store.inbox.map((m) => m.id), ['real-1']);
      expect(store.hasRealAccount, isTrue);
    });

    test('只有演示账号时清除后回到未登录状态', () async {
      SharedPreferences.setMockInitialValues({
        'logged_in': true,
        'accounts': jsonEncode([
          {'email': 'demo@qq.com', 'provider': 'QQ 快捷登录', 'authType': '快捷登录',
            'password': '', 'imapHost': 'imap.qq.com', 'imapPort': '993',
            'smtpHost': 'smtp.qq.com', 'smtpPort': '465'},
        ]),
      });
      final store = MailStore(await SharedPreferences.getInstance());
      expect(store.accounts, isEmpty);
      expect(store.isLoggedIn, isFalse);
    });

    test('没有授权码的账号不算真实账号', () {
      expect(MailStore.isRealAccount(const Account(
          email: 'a@qq.com', provider: 'QQ 邮箱', authType: '授权码', password: '',
          imapHost: 'imap.qq.com', imapPort: '993', smtpHost: 'smtp.qq.com', smtpPort: '465')), isFalse);
      expect(MailStore.isRealAccount(const Account(
          email: 'a@qq.com', provider: 'QQ 邮箱', authType: '授权码', password: 'abc',
          imapHost: 'imap.qq.com', imapPort: '993', smtpHost: 'smtp.qq.com', smtpPort: '465')), isTrue);
    });
  });
}
