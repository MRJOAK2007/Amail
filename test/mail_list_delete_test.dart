import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';

Mail _mail(String id, String subject) => Mail(
      id: id,
      accountEmail: 'a@qq.com',
      from: '发件人$id',
      fromAddr: 'x@qq.com',
      subject: subject,
      body: '正文',
      time: '10:00',
      risk: const Risk(0, '正常', '可信来源'),
    );

Widget _app(MailStore store, MailFolder folder, VoidCallback onChanged) => MaterialApp(
      home: MailListScreen(
        store: store,
        folder: folder,
        onChanged: onChanged,
        onCompose: ({replyTo}) async {},
      ),
    );

Future<MailStore> _store({List<Mail> inbox = const [], List<Mail> trash = const []}) async {
  SharedPreferences.setMockInitialValues({});
  final store = MailStore(await SharedPreferences.getInstance());
  store.inbox.addAll(inbox);
  store.trash.addAll(trash);
  return store;
}

Finder _swipeTileOf(String subject) =>
    find.ancestor(of: find.text(subject), matching: find.byType(SwipeableMailTile));

/// 动画进行到一半时的状态：界面与数据都还未改变。
Future<void> _midAnimation(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

/// 动画完全结束。
Future<void> _animationDone(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  // 测试环境默认是英文界面，界面文字一律用 tr()/trf() 获取，不依赖语言。
  testWidgets('滑动删除：先播放收起动画，播完后邮件才消失，并且可以撤销', (tester) async {
    final store = await _store(inbox: [_mail('1', '邮件甲'), _mail('2', '邮件乙')]);
    var parentRefreshes = 0;
    await tester.pumpWidget(_app(store, MailFolder.inbox, () => parentRefreshes++));
    expect(find.text('邮件甲'), findsOneWidget);

    tester.widget<SwipeableMailTile>(_swipeTileOf('邮件甲')).onDelete();

    await _midAnimation(tester);
    expect(find.text('邮件甲'), findsOneWidget, reason: '动画播放中邮件行应仍在');
    expect(store.inbox.length, 2, reason: '动画结束前不应改动数据');
    expect(store.trash, isEmpty);

    await _animationDone(tester);
    expect(find.text('邮件甲'), findsNothing);
    expect(find.text('邮件乙'), findsOneWidget);
    expect(store.inbox.map((m) => m.id), ['2']);
    expect(store.trash.map((m) => m.id), ['1']);
    expect(parentRefreshes, greaterThan(0), reason: '删除后应同时通知首页刷新');
    expect(find.text(tr('已移入回收站，15 天后自动清除')), findsOneWidget);

    // 等底部提示条滑入停稳后再点，否则会点空。
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(tr('撤销')));
    await tester.pumpAndSettle();
    expect(store.inbox.length, 2);
    expect(store.trash, isEmpty);
    expect(find.text('邮件甲'), findsOneWidget);
  });

  testWidgets('多选删除：所选邮件全部收起后一起消失', (tester) async {
    final store = await _store(inbox: [_mail('1', '邮件甲'), _mail('2', '邮件乙')]);
    await tester.pumpWidget(_app(store, MailFolder.inbox, () {}));
    await tester.tap(find.byTooltip(tr('多选')));
    await tester.pump();
    await tester.tap(find.text('邮件甲'));
    await tester.tap(find.text('邮件乙'));
    await tester.pump();
    expect(find.text(trf('已选 {0} 项', [2])), findsOneWidget);

    await tester.tap(find.byTooltip(tr('删除')));
    await _midAnimation(tester);
    expect(find.text('邮件甲'), findsOneWidget);
    expect(store.inbox.length, 2);

    await _animationDone(tester);
    expect(find.text('邮件甲'), findsNothing);
    expect(find.text('邮件乙'), findsNothing);
    expect(store.inbox, isEmpty);
    expect(store.trash.length, 2);
    expect(find.text(trf('已将 {0} 封邮件移入回收站，15 天后自动清除', [2])), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('回收站恢复：邮件收起后回到收件箱', (tester) async {
    final store = await _store(inbox: [_mail('2', '邮件乙')], trash: [_mail('1', '邮件甲')]);
    await tester.pumpWidget(_app(store, MailFolder.trash, () {}));
    expect(find.text('邮件甲'), findsOneWidget);

    await tester.tap(find.text(tr('恢复')));
    await _midAnimation(tester);
    expect(find.text('邮件甲'), findsOneWidget);
    expect(store.trash.length, 1);

    await _animationDone(tester);
    expect(find.text('邮件甲'), findsNothing);
    expect(store.trash, isEmpty);
    expect(store.inbox.map((m) => m.id), containsAll(['1', '2']));
    expect(find.text(tr('已恢复到收件箱')), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('真实滑动后点删除：下一封邮件随收起动画上移，列表不重复显示', (tester) async {
    final store = await _store(inbox: [_mail('1', '邮件甲'), _mail('2', '邮件乙'), _mail('3', '邮件丙')]);
    await tester.pumpWidget(_app(store, MailFolder.inbox, () {}));
    final before = tester.getTopLeft(find.text('邮件乙')).dy;

    // 和真机操作一致：左滑拉开按钮，再点"删除"。
    await tester.drag(find.text('邮件甲'), const Offset(-400, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(tr('删除')), findsOneWidget);
    await tester.tap(find.text(tr('删除')));

    // 动画进行中：甲还在，乙已经往上走。
    await _midAnimation(tester);
    expect(find.text('邮件甲'), findsOneWidget);
    final mid = tester.getTopLeft(find.text('邮件乙')).dy;
    expect(mid, lessThan(before), reason: '收起过程中下一封邮件应随之上移');

    // 动画结束后：甲消失，乙丙各只出现一次，乙顶到甲原来的位置。
    await _animationDone(tester);
    expect(find.text('邮件甲'), findsNothing);
    expect(find.text('邮件乙'), findsOneWidget);
    expect(find.text('邮件丙'), findsOneWidget);
    expect(find.byType(SwipeableMailTile), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('邮件乙')).dy, closeTo(before - 89, 1));

    // 邮件行里不应再出现半透明图层（部分安卓机会因此残留上一帧画面）。
    for (final tile in find.byType(SwipeableMailTile).evaluate()) {
      final inside = find.descendant(of: find.byWidget(tile.widget), matching: find.byType(FadeTransition));
      expect(inside, findsNothing);
      expect(
        find.descendant(of: find.byWidget(tile.widget), matching: find.byType(AnimatedOpacity)),
        findsNothing,
      );
    }
    await tester.pumpAndSettle();
  });

  testWidgets('邮件很多时（超过 32 封）删除顶部邮件，其余邮件顺序不变', (tester) async {
    // List.sort 在 32 个元素以上不是稳定排序，曾导致删一封后其他邮件乱跳。
    final mails = List.generate(45, (i) => _mail('$i', '邮件$i'));
    mails[7].pinned = true;
    final store = await _store(inbox: mails);
    await tester.pumpWidget(_app(store, MailFolder.inbox, () {}));
    expect(store.sortedInbox().map((m) => m.id).take(2), ['7', '0'], reason: '置顶在前，其余保持原顺序');
    expect(find.text('邮件0'), findsOneWidget);

    await tester.drag(find.text('邮件0'), const Offset(-400, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(tr('删除')));
    await _midAnimation(tester);
    await _animationDone(tester);

    final ids = store.sortedInbox().map((m) => m.id).toList();
    final expected = ['7', ...List.generate(44, (i) => '${i + 1}').where((id) => id != '7')];
    expect(ids, expected);
    expect(find.text('邮件1'), findsOneWidget);
    expect(find.text('邮件0'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('右滑回信：松手后回信按钮保持展开，点击触发回信', (tester) async {
    final store = await _store(inbox: [_mail('1', '邮件甲')]);
    Mail? replied;
    await tester.pumpWidget(MaterialApp(
      home: MailListScreen(
        store: store,
        folder: MailFolder.inbox,
        onChanged: () {},
        onCompose: ({replyTo}) async { replied = replyTo; },
      ),
    ));

    // 右滑超过一半后松手。
    await tester.drag(find.text('邮件甲'), const Offset(400, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 回信按钮应保持可见（不是一闪而过），且点击能带上原邮件。
    expect(find.text(tr('回信')), findsOneWidget,
        reason: '右滑松手后回信按钮应保持展开，否则点不到');
    await tester.tap(find.text(tr('回信')));
    await tester.pumpAndSettle();
    expect(replied?.id, '1', reason: '点回信应带上原邮件进入写邮件页');
  });

  testWidgets('星标文件夹多选：显示取消标红，点击后取消标红', (tester) async {
    final flagged = _mail('1', '邮件甲');
    flagged.flagged = true;
    final plain = _mail('2', '邮件乙');
    final store = await _store(inbox: [flagged, plain]);
    await tester.pumpWidget(_app(store, MailFolder.starred, () {}));

    await tester.tap(find.byTooltip(tr('多选')));
    await tester.pump();
    expect(find.byTooltip(tr('取消标红')), findsOneWidget,
        reason: '星标文件夹多选应显示取消标红');
    expect(find.byTooltip(tr('标红')), findsNothing);

    await tester.tap(find.text('邮件甲'));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('取消标红')));
    await tester.pumpAndSettle();
    expect(flagged.flagged, false, reason: '取消标红后邮件不再标红');
    expect(plain.flagged, false);
  });

  testWidgets('回收站多选：显示恢复，点击后邮件批量恢复到收件箱', (tester) async {
    final store = await _store(trash: [_mail('1', '邮件甲'), _mail('2', '邮件乙')]);
    await tester.pumpWidget(_app(store, MailFolder.trash, () {}));

    await tester.tap(find.byTooltip(tr('多选')));
    await tester.pump();
    expect(find.byTooltip(tr('恢复')), findsOneWidget,
        reason: '回收站多选应显示恢复');
    expect(find.byTooltip(tr('标红')), findsNothing);

    await tester.tap(find.text('邮件甲'));
    await tester.tap(find.text('邮件乙'));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('恢复')));
    await _midAnimation(tester);
    await _animationDone(tester);
    expect(store.trash, isEmpty);
    expect(store.inbox.map((m) => m.id), containsAll(['1', '2']));
    await tester.pumpAndSettle();
  });

  testWidgets('批量标红：多封大正文邮件一次设置完成，结果不遗漏', (tester) async {
    // 每封带大正文，用来确保走的是批量 save（逐封 save 会明显卡顿）。
    final bigBody = '正文' * 2000;
    final mails = List.generate(40, (i) => Mail(
      id: '${i + 1}',
      accountEmail: 'a@qq.com',
      from: '发件人$i',
      fromAddr: 'x@qq.com',
      subject: '邮件$i',
      body: bigBody,
      time: '10:00',
      risk: const Risk(0, '正常', '可信来源'),
    ));
    final store = await _store(inbox: mails);
    await tester.pumpWidget(_app(store, MailFolder.inbox, () {}));

    await tester.tap(find.byTooltip(tr('多选')));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('全选')));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('标红')));
    await tester.pumpAndSettle();

    expect(store.inbox.where((m) => m.flagged).length, 40,
        reason: '批量标红后所有选中邮件都应标红，且不遗漏');
  });

  testWidgets('星标文件夹多封批量取消标红：全部取消且不卡顿', (tester) async {
    final bigBody = '正文' * 2000;
    final mails = List.generate(20, (i) => Mail(
      id: '${i + 1}',
      accountEmail: 'a@qq.com',
      from: '发件人$i',
      fromAddr: 'x@qq.com',
      subject: '星标$i',
      body: bigBody,
      time: '10:00',
      risk: const Risk(0, '正常', '可信来源'),
      flagged: true,
    ));
    final store = await _store(inbox: mails);
    await tester.pumpWidget(_app(store, MailFolder.starred, () {}));

    await tester.tap(find.byTooltip(tr('多选')));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('全选')));
    await tester.pump();
    await tester.tap(find.byTooltip(tr('取消标红')));
    await tester.pumpAndSettle();

    expect(store.inbox.any((m) => m.flagged), false,
        reason: '批量取消标红后不应再有标红邮件');
  });
}
