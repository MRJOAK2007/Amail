import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_mail/l10n.dart';
import 'package:unified_mail/main.dart';
import 'package:unified_mail/theme_engine.dart';

void main() {
  group('主题设置', () {
    test('预置主题色非空且首项为默认蓝，颜色互不相同', () {
      expect(kThemeSeedColors.isNotEmpty, true);
      expect(kThemeSeedColors.length, 3, reason: '预置色只保留三个，第四个位置是调色板');
      expect(kThemeSeedColors.first, gBlue);
      final values = kThemeSeedColors.map((c) => c.value).toSet();
      expect(values.length, kThemeSeedColors.length);
    });

    test('种子色、色彩风格与纯黑开关默认值正确', () {
      expect(seedColorNotifier.value, gBlue);
      expect(colorStyleNotifier.value, AmailColorStyle.tonalSpot);
      expect(amoledNotifier.value, false);
      expect(colorStyleFromName('vibrant'), AmailColorStyle.vibrant);
      expect(colorStyleFromName('unknown-value'), AmailColorStyle.tonalSpot);
      expect(colorStyleFromName(null), AmailColorStyle.tonalSpot);
    });

    test('主题色相关文案都有英文译文', () {
      appLanguageNotifier.value = 'en';
      expect(tr('主题设置'), 'Theme settings');
      expect(tr('颜色'), 'Color');
      expect(tr('主题模式、强调色与配色'), 'Theme mode, accent and colors');
      expect(tr('浅色'), 'Light');
      expect(tr('深色'), 'Dark');
      expect(tr('纯黑'), 'Black');
      expect(tr('主题色'), 'Accent color');
      expect(tr('色彩风格'), 'Color style');
      expect(tr('决定主题色如何展开为整套配色'),
          'How the accent color expands into a full palette');
      expect(trf('预览 · {0}', ['Tonal spot']), 'Preview · Tonal spot');
      // 每种色彩风格都有英文名，不会把中文原文漏到英文界面
      for (final style in AmailColorStyle.values) {
        expect(colorStyleLabel(style),
            isNot(anyOf(['经典', '中性', '鲜艳', '活泼', '黑白'])));
      }
      expect(colorStyleLabel(AmailColorStyle.tonalSpot), 'Tonal spot');
      expect(colorStyleLabel(AmailColorStyle.monochrome), 'Monochrome');
      appLanguageNotifier.value = 'zh';
      expect(colorStyleLabel(AmailColorStyle.tonalSpot), '经典');
    });

    test('主题模式支持系统/浅色/深色三种 ThemeMode', () {
      expect(ThemeMode.values.length, 3);
      expect(ThemeMode.values.contains(ThemeMode.system), true);
      expect(ThemeMode.values.contains(ThemeMode.light), true);
      expect(ThemeMode.values.contains(ThemeMode.dark), true);
    });
  });

  group('主题引擎', () {
    test('每种色彩风格都能生成完整的明暗配色', () {
      for (final style in AmailColorStyle.values) {
        final light = buildColorScheme(gBlue, Brightness.light, style);
        final dark = buildColorScheme(gBlue, Brightness.dark, style);
        expect(light.brightness, Brightness.light);
        expect(dark.brightness, Brightness.dark);
        // 浅色背景接近白色，深色背景接近黑色
        expect(light.surface.computeLuminance(), greaterThan(0.9));
        expect(dark.surface.computeLuminance(), lessThan(0.03));
        // 主色与背景、明暗模式之间都要有明显区别
        expect(light.primary, isNot(light.surface));
        expect(dark.primary, isNot(dark.surface));
        expect(dark.primary, isNot(light.primary));
        expect(light.primaryContainer, isNot(light.primary));
        expect(light.error, isNot(light.primary));
      }
    });

    test('色彩风格会改变同一主题色的配色结果', () {
      final base =
          buildColorScheme(gBlue, Brightness.light, AmailColorStyle.tonalSpot);
      for (final style in AmailColorStyle.values) {
        if (style == AmailColorStyle.tonalSpot) continue;
        final scheme = buildColorScheme(gBlue, Brightness.light, style);
        // 主色到达色域上限时可能与默认风格相同（如蓝色），此时辅色/强调色一定不同
        final same = scheme.primary == base.primary &&
            scheme.secondary == base.secondary &&
            scheme.tertiary == base.tertiary;
        expect(same, false, reason: style.name);
      }
    });

    test('黑白风格的主色是灰阶', () {
      final c =
          buildColorScheme(gBlue, Brightness.light, AmailColorStyle.monochrome)
              .primary;
      expect(c.red, c.green);
      expect(c.green, c.blue);
    });

    test('不同主题色生成不同的主色', () {
      final a = buildColorScheme(
              kThemeSeedColors[0], Brightness.light, AmailColorStyle.tonalSpot)
          .primary;
      final b = buildColorScheme(
              kThemeSeedColors[2], Brightness.light, AmailColorStyle.tonalSpot)
          .primary;
      expect(a, isNot(b));
    });
  });
}
