import 'package:enough_mail/enough_mail.dart' show MimeMessage;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/main.dart';

const String _sampleMail = 'From: 张三 <zhangsan@example.com>\r\n'
    'To: me@example.com\r\n'
    'Subject: 实时新邮件\r\n'
    'MIME-Version: 1.0\r\n'
    'Date: Tue, 22 Dec 2026 10:00:00 +0800\r\n'
    'Content-Type: text/plain; charset=utf-8\r\n'
    '\r\n'
    '这是一封测试正文\r\n';

Future<MailStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  return MailStore(await SharedPreferences.getInstance());
}

void main() {
  group('前台 IMAP IDLE 实时推送', () {
    test('收到新邮件：合并进收件箱并返回该邮件', () async {
      final store = await _store();
      final mime = MimeMessage.parseFromText(_sampleMail);
      final mail = store.addRealtimeMail(mime, 'a@qq.com');
      expect(mail, isNotNull);
      expect(mail!.subject, '实时新邮件');
      expect(mail.accountEmail, 'a@qq.com');
      expect(store.inbox.length, 1);
      expect(store.inbox.first.id, mail.id);
    });

    test('重复推送同一封邮件：返回 null，不重复加入', () async {
      final store = await _store();
      final mime = MimeMessage.parseFromText(_sampleMail);
      final first = store.addRealtimeMail(mime, 'a@qq.com');
      final second = store.addRealtimeMail(mime, 'a@qq.com');
      expect(first, isNotNull);
      expect(second, isNull, reason: '同一封邮件重复推送应被去重');
      expect(store.inbox.length, 1);
    });

    test('不同账号的同主题邮件视为不同邮件', () async {
      final store = await _store();
      final mime = MimeMessage.parseFromText(_sampleMail);
      final a = store.addRealtimeMail(mime, 'a@qq.com');
      final b = store.addRealtimeMail(mime, 'b@163.com');
      expect(a, isNotNull);
      expect(b, isNotNull);
      expect(store.inbox.length, 2);
      expect(a!.id, isNot(b!.id));
    });
  });
}
