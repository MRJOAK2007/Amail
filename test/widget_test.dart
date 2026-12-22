import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_mail/l10n.dart';

import 'package:unified_mail/main.dart';

void main() {
  appLanguageNotifier.value = 'zh';
  test('Amail constants and AI risk logic', () {
    expect(appName, 'Amail');
    // 非可信域名 + 正文敏感词 + 银行显示名但域名不含 bank => 高危
    final risk = analyzeSource('notice@suspicious-pay.top', '中国银行', '账户异常需验证', '请立即点击链接 verify 并输入 password');
    expect(risk.score >= 60, true);
    expect(risk.level, '可疑');
    // 可信域名且无敏感词 => 正常
    final safe = analyzeSource('fin@company.com', '财务部', '报销审批', '报销单已通过审批。');
    expect(safe.score < 30, true);
    expect(safe.level, '正常');
  });

  group('邮件列表页标题', () {
    test('从首页某个邮箱进入时显示「收件箱」而不是「总收件箱」', () {
      expect(mailFolderTitle(MailFolder.inbox, accountEmail: '3521504710@qq.com'), '收件箱');
    });

    test('从「全部收件箱」进入时才显示「总收件箱」', () {
      expect(mailFolderTitle(MailFolder.inbox), '总收件箱');
    });

    test('其他文件夹标题不受账号影响', () {
      expect(mailFolderTitle(MailFolder.sent, accountEmail: 'a@qq.com'), '已发送');
      expect(mailFolderTitle(MailFolder.trash), '回收站');
    });
  });

  group('多语言', () {
    tearDown(() => appLanguageNotifier.value = 'zh');

    test('中文环境原样返回', () {
      expect(tr('总收件箱'), '总收件箱');
    });

    test('英文环境返回英文译文', () {
      appLanguageNotifier.value = 'en';
      expect(tr('总收件箱'), 'All inboxes');
      expect(tr('QQ 邮箱'), 'QQ Mail');
    });

    test('带变量的文字按顺序填入', () {
      appLanguageNotifier.value = 'en';
      expect(trf('已选 {0} 项', [3]), '3 selected');
      appLanguageNotifier.value = 'zh';
      expect(trf('已选 {0} 项', [3]), '已选 3 项');
    });

    test('没有译文的文字回退为中文，不会显示空白', () {
      appLanguageNotifier.value = 'en';
      expect(tr('这句没有翻译'), '这句没有翻译');
    });

    test('跟随系统时按系统语言决定', () {
      appLanguageNotifier.value = 'system';
      expect(currentLanguageCode(), systemLanguageCode());
    });

    test('代码里用到的界面文字都有英文译文', () {
      final used = <String>{};
      for (final f in ['lib/main.dart', 'lib/mail_service.dart', 'lib/file_utils.dart']) {
        final src = File(f).readAsLinesSync();
        for (final line in src) {
          for (final m in RegExp(r"\btrf?\('((?:[^'\\]|\\.)*)'").allMatches(line)) {
            // 按源码字面量还原转义，得到运行时的真实文字
            var k = m.group(1)!;
            k = k.replaceAll('\\n', '\n').replaceAll("\\'", "'");
            used.add(k);
          }
        }
      }
      final missing = used.where((k) => tr(k) == k).toList();
      appLanguageNotifier.value = 'en';
      final untranslated = used.where((k) => !k.contains(RegExp('[\u4e00-\u9fff]')) ? false : tr(k) == k).toList();
      expect(untranslated, isEmpty, reason: '缺少英文译文: $untranslated');
    });
  });
}
