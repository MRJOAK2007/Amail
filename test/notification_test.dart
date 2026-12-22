import 'package:flutter_test/flutter_test.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/notification_service.dart';

void main() {
  group('后台新邮件通知', () {
    test('从收件箱 JSON 提取已知邮件 id', () {
      final ids = knownMailIds([
        {'id': 'srv_a_1', 'subject': '甲'},
        {'id': 'srv_a_2', 'subject': '乙'},
        {'subject': '无 id'},
      ]);
      expect(ids, {'srv_a_1', 'srv_a_2'});
    });

    test('空收件箱返回空集合', () {
      expect(knownMailIds([]), isEmpty);
    });

    test('合并新邮件到收件箱前面并去重', () {
      final merged = mergeNewMails(
        [
          {'id': 'new1', 'subject': '新1'},
          {'id': 'new2', 'subject': '新2'},
        ],
        [
          {'id': 'old1', 'subject': '旧1'},
          {'id': 'new1', 'subject': '重复的新1'},
        ],
      );
      expect(merged.map((m) => m['id']), ['new1', 'new2', 'old1']);
      expect(merged.length, 3);
    });

    test('新邮件全部已存在时不重复加入', () {
      final merged = mergeNewMails(
        [
          {'id': 'x', 'subject': 'X'},
        ],
        [
          {'id': 'x', 'subject': 'X'},
        ],
      );
      expect(merged.map((m) => m['id']), ['x']);
    });
  });

  group('通知相关多语言', () {
    test('新增文案都有英文译文', () {
      appLanguageNotifier.value = 'en';
      for (final key in [
        '新邮件通知',
        '每 15 分钟检查一次，收到新邮件时提醒',
        '需要通知权限才能显示新邮件提醒，请到系统设置中开启',
        '去设置',
      ]) {
        expect(tr(key), isNot(key), reason: '缺少英文译文: $key');
      }
    });
  });
}
