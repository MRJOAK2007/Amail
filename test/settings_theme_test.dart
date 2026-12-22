import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';

/// 从设置页点「主题设置」进入主题页。
Future<ValueNotifier<ThemeMode>> openThemeScreen(WidgetTester tester, SharedPreferences p) async {
  SharedPreferences.setMockInitialValues({});
  final store = MailStore(await SharedPreferences.getInstance());
  final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
  await tester.pumpWidget(MaterialApp(
    home: SettingsScreen(store: store, prefs: p, themeNotifier: themeNotifier, onLogout: () {}),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('主题设置')));
  await tester.pumpAndSettle();
  return themeNotifier;
}

void main() {
  Future<SharedPreferences> prefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  /// 按手机尺寸渲染（360×800 逻辑像素），设置页与底部弹窗都按真实宽度布局。
  void usePhoneSize(WidgetTester tester) {
    tester.binding.window.physicalSizeTestValue = const Size(1080, 2400);
    tester.binding.window.devicePixelRatioTestValue = 3;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
  }

  testWidgets('设置页只保留「主题设置」入口，不直接展开主题内容', (tester) async {
    usePhoneSize(tester);
    final p = await prefs();
    SharedPreferences.setMockInitialValues({});
    final store = MailStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(MaterialApp(
      home: SettingsScreen(store: store, prefs: p, themeNotifier: ValueNotifier<ThemeMode>(ThemeMode.system), onLogout: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text(tr('主题设置')), findsOneWidget);
    expect(find.byType(ThemeSettingsBody), findsNothing);
    expect(find.byType(RadioListTile<ThemeMode>), findsNothing, reason: '旧的外观模式单选已移除');

    // 点进去才是完整的主题设置页
    await tester.tap(find.text(tr('主题设置')));
    await tester.pumpAndSettle();
    expect(find.byType(ThemeSettingsScreen), findsOneWidget);
    expect(find.byType(ThemeSettingsBody), findsOneWidget);
    expect(find.text(tr('跟随系统')), findsOneWidget);
  });

  test('英文译文里的换行是真实换行，不会把 \\n 原样显示出来', () {
    appLanguageNotifier.value = 'en';
    addTearDown(() => appLanguageNotifier.value = 'system');
    final msg = tr('下拉即可从服务器收取邮件\n也可以点右上角的同步按钮');
    expect(msg, 'Pull down to fetch messages from the server\nor tap the sync button in the top right');
    expect(msg.contains(r'\n'), false);
    expect(tr('收件人：{0}\n\n{1}').contains(r'\n'), false);
    expect(tr('1. 电脑浏览器打开 mail.qq.com 并登录\n2. 进入「设置」→「账号」\n3. 开启「IMAP/SMTP 服务」\n4. 按提示用手机发短信验证，生成授权码（16 位字母）\n5. 把授权码填到上方密码框（不是 QQ 登录密码）')
        .contains(r'\n'), false);
  });

  test('十六进制颜色解析', () {
    expect(parseHexColor('#C5221F'), const Color(0xFFC5221F));
    expect(parseHexColor('1a73e8'), const Color(0xFF1A73E8));
    expect(parseHexColor(' C5221F '), const Color(0xFFC5221F));
    expect(parseHexColor('C5221'), isNull);
    expect(parseHexColor('ZZZZZZ'), isNull);
    expect(parseHexColor(''), isNull);
    expect(colorToHex(const Color(0xFFC5221F)), 'C5221F');
    expect(colorToHex(const Color(0x0000ABCD)), '00ABCD');
  });

  testWidgets('调色板：输入颜色值并确定后，主题色立即更新并持久化', (tester) async {
    usePhoneSize(tester);
    final p = await prefs();
    seedColorNotifier.value = gBlue;
    addTearDown(() => seedColorNotifier.value = gBlue);
    await openThemeScreen(tester, p);

    // 点击「自定义」色块打开调色板（主题页较长，先滚到屏幕内）
    final customSwatch = find.byIcon(Icons.colorize).hitTestable();
    await tester.scrollUntilVisible(customSwatch, 200);
    await tester.tap(customSwatch);
    await tester.pumpAndSettle();
    expect(find.byType(ColorPickerSheet), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '#FF8800');
    await tester.tap(find.byIcon(Icons.check_circle_outline));
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, tr('确定')));
    await tester.pumpAndSettle();

    expect(seedColorNotifier.value, const Color(0xFFFF8800));
    expect(p.getInt('theme_seed_color'), const Color(0xFFFF8800).value);
    // 自定义色块处于选中态（显示对勾）
    expect(find.descendant(of: find.byTooltip(tr('自定义颜色')), matching: find.byIcon(Icons.check)),
        findsOneWidget);
  });

  testWidgets('写信：正文可全屏编辑，返回后内容写回', (tester) async {
    usePhoneSize(tester);
    final p = await prefs();
    final store = MailStore(p);
    store.accounts.add(const Account(
      email: 'a@qq.com', provider: 'QQ 邮箱', authType: '授权码', password: 'x',
      imapHost: 'imap.qq.com', imapPort: '993', smtpHost: 'smtp.qq.com', smtpPort: '465',
    ));
    await tester.pumpWidget(MaterialApp(home: ComposeScreen(store: store, accountEmail: 'a@qq.com')));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, tr('正文……')), '第一行');
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenEditor), findsOneWidget);
    expect(find.text('第一行'), findsOneWidget, reason: '全屏编辑带着已有正文进入');

    // 全屏页里继续写，点「完成」返回，正文同步到写信页
    await tester.enterText(find.byType(TextField).last, '第一行\n第二行');
    await tester.tap(find.text(tr('完成')));
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenEditor), findsNothing);
    expect(find.text('第一行\n第二行'), findsOneWidget);
  });
}
