// Amail 主题引擎：把「种子色 + 色彩风格」展开成整套 Material 3 配色（ColorScheme）。
//
// 色彩风格沿用 Material You（Monet）的定义，决定种子色如何生成五组色调调色板：
//   tonalSpot   经典（默认）：柔和低饱和，与 Flutter 默认 fromSeed 一致
//   neutral     中性：接近灰阶，只有一点色相
//   vibrant     鲜艳：主色饱和度最高，辅色与强调色轮换色相
//   expressive  活泼：主色色相偏移 240°，辅色/强调色按区间旋转
//   monochrome  黑白：完全灰阶
// 调色板到 ColorScheme 的明度映射采用 Material 3 规范（主色 40/80，容器 90/30 等）。

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'l10n.dart';
import 'material_color_utilities.dart' as mcu;

/// 色彩风格。顺序即主题页显示顺序，首项为默认。
enum AmailColorStyle {
  tonalSpot,
  neutral,
  vibrant,
  expressive,
  monochrome,
}

const String kColorStylePref = 'theme_color_style';

/// 当前色彩风格。主题页修改后通知整个 App 重新生成配色。
final ValueNotifier<AmailColorStyle> colorStyleNotifier =
    ValueNotifier<AmailColorStyle>(AmailColorStyle.tonalSpot);

/// 从本地设置恢复色彩风格；未知值回退为默认。
AmailColorStyle colorStyleFromName(String? name) {
  for (final s in AmailColorStyle.values) {
    if (s.name == name) return s;
  }
  return AmailColorStyle.tonalSpot;
}

/// 各风格的界面显示名（中文原文，经 tr 翻译），顺序与 [AmailColorStyle] 一致。
const List<String> _colorStyleNames = ['经典', '中性', '鲜艳', '活泼', '黑白'];

/// 界面显示名（跟随语言）。
String colorStyleLabel(AmailColorStyle style) =>
    tr(_colorStyleNames[style.index]);

/// Material You 的五组色调调色板。
class _Palettes {
  final mcu.TonalPalette primary;
  final mcu.TonalPalette secondary;
  final mcu.TonalPalette tertiary;
  final mcu.TonalPalette neutral;
  final mcu.TonalPalette neutralVariant;

  const _Palettes(this.primary, this.secondary, this.tertiary, this.neutral,
      this.neutralVariant);
}

/// 按色相区间旋转色相（Material You Vibrant / Expressive 的辅色、强调色算法）。
double _rotatedHue(
    double sourceHue, List<double> hues, List<double> rotations) {
  for (var i = 0; i <= hues.length - 2; i++) {
    if (hues[i] < sourceHue && sourceHue < hues[i + 1]) {
      return mcu.MathUtils.sanitizeDegreesDouble(sourceHue + rotations[i]);
    }
  }
  return sourceHue;
}

const List<double> _vibrantHues = [0, 41, 61, 101, 131, 181, 251, 301, 360];
const List<double> _vibrantSecondary = [18, 15, 10, 12, 15, 18, 15, 12, 12];
const List<double> _vibrantTertiary = [35, 30, 20, 25, 30, 35, 30, 25, 25];
const List<double> _expressiveHues = [0, 21, 51, 121, 151, 191, 271, 321, 360];
const List<double> _expressiveSecondary = [45, 95, 45, 20, 45, 90, 45, 45, 45];
const List<double> _expressiveTertiary = [
  120,
  120,
  20,
  45,
  20,
  15,
  20,
  120,
  120
];

_Palettes _palettesFor(Color seed, AmailColorStyle style) {
  final hct = mcu.Hct.fromInt(seed.value);
  final hue = hct.hue;
  final chroma = hct.chroma;
  mcu.TonalPalette p(double h, double c) => mcu.TonalPalette.of(h, c);
  if (style == AmailColorStyle.neutral) {
    return _Palettes(p(hue, 12), p(hue, 8), p(hue, 16), p(hue, 2), p(hue, 2));
  }
  if (style == AmailColorStyle.vibrant) {
    return _Palettes(
      p(hue, 200),
      p(_rotatedHue(hue, _vibrantHues, _vibrantSecondary), 24),
      p(_rotatedHue(hue, _vibrantHues, _vibrantTertiary), 32),
      p(hue, 10),
      p(hue, 12),
    );
  }
  if (style == AmailColorStyle.expressive) {
    return _Palettes(
      p(mcu.MathUtils.sanitizeDegreesDouble(hue + 240), 40),
      p(_rotatedHue(hue, _expressiveHues, _expressiveSecondary), 24),
      p(_rotatedHue(hue, _expressiveHues, _expressiveTertiary), 32),
      p(hue + 15, 8),
      p(hue + 15, 12),
    );
  }
  if (style == AmailColorStyle.monochrome) {
    return _Palettes(p(hue, 0), p(hue, 0), p(hue, 0), p(hue, 0), p(hue, 0));
  }
  // tonalSpot（默认）：与 Flutter 3.0 的默认 fromSeed 相同的色度配置，保证默认观感不变。
  return _Palettes(
    p(hue, math.max(48.0, chroma)),
    p(hue, 16),
    p(hue + 60, 24),
    p(hue, 4),
    p(hue, 8),
  );
}

/// 由种子色与色彩风格生成指定明暗模式的 ColorScheme。
ColorScheme buildColorScheme(
    Color seed, Brightness brightness, AmailColorStyle style) {
  final light = brightness == Brightness.light;
  final p = _palettesFor(seed, style);
  final error = mcu.TonalPalette.of(25, 84);
  // 浅色取 [l] 明度，深色取 [d] 明度。
  Color c(mcu.TonalPalette palette, int l, int d) =>
      Color(palette.get(light ? l : d));
  final surface = c(p.neutral, 99, 10);
  return ColorScheme(
    brightness: brightness,
    primary: c(p.primary, 40, 80),
    onPrimary: c(p.primary, 100, 20),
    primaryContainer: c(p.primary, 90, 30),
    onPrimaryContainer: c(p.primary, 10, 90),
    secondary: c(p.secondary, 40, 80),
    onSecondary: c(p.secondary, 100, 20),
    secondaryContainer: c(p.secondary, 90, 30),
    onSecondaryContainer: c(p.secondary, 10, 90),
    tertiary: c(p.tertiary, 40, 80),
    onTertiary: c(p.tertiary, 100, 20),
    tertiaryContainer: c(p.tertiary, 90, 30),
    onTertiaryContainer: c(p.tertiary, 10, 90),
    error: c(error, 40, 80),
    onError: c(error, 100, 20),
    errorContainer: c(error, 90, 30),
    onErrorContainer: c(error, 10, 90),
    background: surface,
    onBackground: c(p.neutral, 10, 90),
    surface: surface,
    onSurface: c(p.neutral, 10, 90),
    surfaceVariant: c(p.neutralVariant, 90, 30),
    onSurfaceVariant: c(p.neutralVariant, 30, 80),
    outline: c(p.neutralVariant, 50, 60),
    shadow: Color(p.neutral.get(0)),
    inverseSurface: c(p.neutral, 20, 90),
    onInverseSurface: c(p.neutral, 95, 20),
    inversePrimary: c(p.primary, 80, 40),
    surfaceTint: c(p.primary, 40, 80),
  );
}
