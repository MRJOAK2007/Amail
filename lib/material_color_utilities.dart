// Amail 内置的 Material Color Utilities 子集（来源：package:material_color_utilities 0.11.0，Apache-2.0，许可见同目录 LICENSE）。
//
// 为什么直接放进项目：Flutter 3.0 把 material_color_utilities 精确锁定在 0.1.4，
// 该版本没有 TonalSpot / Neutral / Vibrant / Expressive / Monochrome 这些调色板定义，
// 而 pub 里更高的版本与 Flutter 的锁定版本冲突。这里只保留主题引擎需要的
// HCT 色彩空间与 TonalPalette，其余（取色、量化、评分等）未包含。
library material_color_utilities;

export 'material_color_utilities/hct/hct.dart';
export 'material_color_utilities/palettes/tonal_palette.dart';
export 'material_color_utilities/utils/math_utils.dart';
