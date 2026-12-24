import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';

/// 回归：英文环境下「添加邮箱」页曾因 _provider 保存了译文（"QQ Mail"）
/// 而在 presets 里查不到，触发空断言导致整页崩溃。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appLanguageNotifier.value = 'en';
  });

  tearDown(() => appLanguageNotifier.value = 'zh');

  Future<void> openLogin(WidgetTester tester, {String? email}) async {
    final store = MailStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LoginScreen(store: store, onDone: () {}),
      ),
    ));
    await tester.pump();
    if (email != null) {
      await tester.enterText(find.byType(TextFormField).first, email);
      await tester.pump();
    }
  }

  testWidgets('英文环境下添加邮箱页正常显示', (tester) async {
    await openLogin(tester);
    expect(find.text('Mail provider'), findsOneWidget);
    expect(find.text('Gmail'), findsWidgets);
    expect(find.text('QQ Mail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文环境下输入国内邮箱域名不崩溃且自动填好服务器', (tester) async {
    await openLogin(tester, email: 'a@qq.com');
    expect(tester.takeException(), isNull);
    expect(find.text('Mail provider'), findsOneWidget);
    await tester.tap(find.text('Advanced: Server settings'));
    await tester.pumpAndSettle();
    final fields = tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
    expect(fields.any((f) => f.controller?.text == 'imap.qq.com'), isTrue,
        reason: '英文界面隐藏国内服务商后仍应按识别结果预填 IMAP');
  });

  testWidgets('英文环境下每个可见服务商都能选中且页面不崩溃', (tester) async {
    // 把测试窗口调高，让下拉菜单里全部服务商都能直接构建并点到，不用滚动。
    tester.binding.window.physicalSizeTestValue = const Size(1200, 2600);
    tester.binding.window.devicePixelRatioTestValue = 1.0;
    addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
    addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);

    for (final key in providerPresets.keys.where(isProviderVisible)) {
      await openLogin(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      // 展开后当前选中项会在按钮和菜单里各渲染一份；菜单在 overlay 更靠后，取最后一份才是真实菜单项。
      final item = find.byWidgetPredicate(
          (w) => w is DropdownMenuItem<String> && w.value == key);
      expect(item, findsWidgets, reason: '下拉里缺少 $key');
      await tester.tap(item.last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '选中 $key 后崩溃');
    }
  });

  test('国外常用邮箱域名能识别到对应服务商', () {
    expect(providerForEmail('a@yahoo.com'), 'Yahoo Mail');
    expect(providerForEmail('a@ymail.com'), 'Yahoo Mail');
    expect(providerForEmail('a@icloud.com'), 'iCloud');
    expect(providerForEmail('a@me.com'), 'iCloud');
    expect(providerForEmail('a@aol.com'), 'AOL Mail');
    expect(providerForEmail('a@gmx.net'), 'GMX');
    expect(providerForEmail('a@mail.com'), 'mail.com');
    expect(providerForEmail('a@usa.com'), 'mail.com');
    expect(providerForEmail('a@zoho.com'), 'Zoho Mail');
    expect(providerForEmail('a@zoho.eu'), 'Zoho Mail');
    expect(providerForEmail('a@fastmail.com'), 'Fastmail');
    // 原有识别不受影响
    expect(providerForEmail('a@qq.com'), 'QQ 邮箱');
    expect(providerForEmail('a@gmail.com'), 'Gmail');
    expect(providerForEmail('a@unknown.example'), '其他邮箱');
  });

  test('新增服务商都有英文译文与完整预设', () {
    for (final key in providerPresets.keys) {
      final p = providerPresets[key]!;
      expect(p['imap'], isNotNull, reason: key);
      expect(p['smtp'], isNotNull, reason: key);
      expect(tr(key), isNot(contains('\u672a\u7ffb\u8bd1')), reason: key);
      expect(tr(p['help']!), isNot(equals(p['help']!)), reason: '$key 的帮助文案缺少英文译文');
    }
  });
}
