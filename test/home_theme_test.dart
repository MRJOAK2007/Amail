import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';
import 'package:unified_mail/theme_engine.dart';

Mail _mail(String id) => Mail(
      id: id,
      accountEmail: 'a@qq.com',
      from: '发件人$id',
      fromAddr: 'x@qq.com',
      subject: '主题$id',
      body: '正文',
      time: '10:00',
      read: id != '1',
      risk: const Risk(0, '正常', '可信来源'),
    );

/// 首页在给定主题色下渲染，返回页面里所有文件夹头像的背景色。
Future<List<Color>> _avatarColors(WidgetTester tester, Color seed) async {
  SharedPreferences.setMockInitialValues({});
  final store = MailStore(await SharedPreferences.getInstance());
  store.accounts.add(const Account(
    email: 'a@qq.com', provider: 'QQ 邮箱', authType: '授权码', password: 'x',
    imapHost: '', imapPort: '993', smtpHost: '', smtpPort: '465',
  ));
  store.inbox.addAll([_mail('1'), _mail('2')]);

  final scheme = buildColorScheme(seed, Brightness.light, AmailColorStyle.tonalSpot);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(useMaterial3: true, colorScheme: scheme),
    home: HomeScreen(
      store: store,
      onChanged: () {},
      onCompose: ({replyTo, accountEmail}) async {},
      onGoTab: (_) {},
    ),
  ));
  await tester.pumpAndSettle();

  // 「常用文件夹」区块的 5 个文件夹图标（按页面顺序：收件箱/未读/已发/星标/回收站）。
  final tiles = find.descendant(of: find.byType(ListTile), matching: find.byType(CircleAvatar));
  return tester.widgetList<CircleAvatar>(tiles).take(5).map((c) => c.backgroundColor!).toList();
}

void main() {
  testWidgets('首页文件夹图标与未读角标跟随主题色（红色主题不再显示蓝色）', (tester) async {
    final blue = await _avatarColors(tester, const Color(0xFF1A73E8));
    final red = await _avatarColors(tester, const Color(0xFFC5221F));

    final blueScheme = buildColorScheme(const Color(0xFF1A73E8), Brightness.light, AmailColorStyle.tonalSpot);
    final redScheme = buildColorScheme(const Color(0xFFC5221F), Brightness.light, AmailColorStyle.tonalSpot);

    // 收件箱 = 主色；未读 = 辅色；已发 = 第三色；回收站 = 错误色，全部来自主题。
    expect(blue[0], blueScheme.primary.withOpacity(0.12));
    expect(blue[1], blueScheme.secondary.withOpacity(0.12));
    expect(blue[2], blueScheme.tertiary.withOpacity(0.12));
    expect(blue[4], blueScheme.error.withOpacity(0.12));
    expect(red[0], redScheme.primary.withOpacity(0.12));
    expect(red[1], redScheme.secondary.withOpacity(0.12));
    expect(red[4], redScheme.error.withOpacity(0.12));
    // 星标保持黄色语义色。
    expect(blue[3], gYellow.withOpacity(0.12));
    expect(red[3], gYellow.withOpacity(0.12));

    // 切换主题后，收件箱颜色必须确实变化，并且不再是写死的蓝色。
    expect(red[0], isNot(blue[0]));
    expect(red[0], isNot(gBlue.withOpacity(0.12)));
  });

  testWidgets('未读角标文字颜色跟随主题色', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = MailStore(await SharedPreferences.getInstance());
    store.inbox.addAll([_mail('1')]);
    final scheme = buildColorScheme(const Color(0xFFC5221F), Brightness.light, AmailColorStyle.tonalSpot);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true, colorScheme: scheme),
      home: HomeScreen(
        store: store,
        onChanged: () {},
        onCompose: ({replyTo, accountEmail}) async {},
        onGoTab: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    // 「全部收件箱」和「全部未读邮件」各有一个 1 的角标，分别用主色与辅色。
    final badges = tester.widgetList<Text>(find.text('1')).toList();
    expect(badges.length, 2);
    expect(badges.map((t) => t.style?.color).toSet(), {scheme.primary, scheme.secondary});
    expect(scheme.secondary, isNot(gBlue));
  });
}
