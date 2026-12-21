import 'package:flutter_test/flutter_test.dart';

import 'package:unified_mail/main.dart';

void main() {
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
      expect(mailFolderTitle(MailFolder.inbox, accountEmail: 'a@qq.com'), '收件箱');
    });

    test('从「全部收件箱」进入时才显示「总收件箱」', () {
      expect(mailFolderTitle(MailFolder.inbox), '总收件箱');
    });

    test('其他文件夹标题不受账号影响', () {
      expect(mailFolderTitle(MailFolder.sent, accountEmail: 'a@qq.com'), '已发送');
      expect(mailFolderTitle(MailFolder.trash), '回收站');
    });
  });
}
