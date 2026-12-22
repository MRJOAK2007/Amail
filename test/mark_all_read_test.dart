import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';

Mail _mail(String id, {bool read = false, String account = 'a@qq.com'}) => Mail(
      id: id,
      accountEmail: account,
      from: '发件人$id',
      fromAddr: 'x@qq.com',
      subject: '邮件$id',
      body: '正文',
      time: '10:00',
      read: read,
      risk: const Risk(0, '正常', '可信来源'),
    );

Future<MailStore> _store({List<Mail> inbox = const []}) async {
  SharedPreferences.setMockInitialValues({});
  final store = MailStore(await SharedPreferences.getInstance());
  store.inbox.addAll(inbox);
  return store;
}

Widget _app(MailStore store, MailFolder folder, VoidCallback onChanged) => MaterialApp(
      home: MailListScreen(
        store: store,
        folder: folder,
        onChanged: onChanged,
        onCompose: ({replyTo}) async {},
      ),
    );

void main() {
  test('全部已读：一次标为已读；按账号时只影响该账号', () async {
    final store = await _store(inbox: [
      _mail('1'), _mail('2'), _mail('3', read: true), _mail('4', account: 'b@163.com'),
    ]);

    expect(store.markAllRead(), 3, reason: '1、2、4 三封未读被标为已读');
    expect(store.inbox.every((m) => m.read), true);
    expect(store.unreadCount(), 0);

    final store2 = await _store(inbox: [_mail('1'), _mail('4', account: 'b@163.com')]);
    expect(store2.markAllRead(accountEmail: 'a@qq.com'), 1);
    expect(store2.unreadCount(), 1, reason: '其他账号的未读保持不变');
    expect(store2.markAllRead(), 1);
    expect(store2.markAllRead(), 0, reason: '没有未读时返回 0');
  });

  testWidgets('收件箱：点「全部已读」后角标消失并提示数量；已发送不显示该按钮', (tester) async {
    final store = await _store(inbox: [_mail('1'), _mail('2'), _mail('3', read: true)]);
    var parentRefreshes = 0;
    await tester.pumpWidget(_app(store, MailFolder.inbox, () => parentRefreshes++));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.mark_email_read_outlined), findsOneWidget);
    await tester.tap(find.byIcon(Icons.mark_email_read_outlined));
    await tester.pump();
    expect(store.unreadCount(), 0);
    expect(store.inbox.every((m) => m.read), true);
    expect(parentRefreshes, greaterThan(0), reason: '首页未读角标同步刷新');
    expect(find.text(trf('已将 {0} 封邮件标为已读', [2])), findsOneWidget);
    // 已无未读，按钮随之消失
    expect(find.byIcon(Icons.mark_email_read_outlined), findsNothing);

    await tester.pumpWidget(_app(store, MailFolder.sent, () {}));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_read_outlined), findsNothing);
  });

  testWidgets('未读邮件文件夹：全部已读后列表清空', (tester) async {
    final store = await _store(inbox: [_mail('1'), _mail('2')]);
    await tester.pumpWidget(_app(store, MailFolder.unread, () {}));
    await tester.pumpAndSettle();
    expect(find.text('邮件1'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.mark_email_read_outlined));
    await tester.pumpAndSettle();
    expect(find.text('邮件1'), findsNothing);
    expect(store.unreadCount(), 0);
  });
}
