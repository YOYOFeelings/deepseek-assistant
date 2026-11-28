// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

/// 全 App 唯一的颜色定义。主题走黑白灰阶，语义差异靠明度区分。
class AppColors {
  AppColors._();

  /// 主题种子色。用近黑生成单色配色，亮暗两套都由它派生。
  static const Color seed = Color(0xFF1A1A1A);

  /// 余额大卡底色（深色卡面配白字）。
  static const Color balanceCard = Color(0xFF212121);

  /// 充值余额：最深一档。
  static const Color toppedUp = Color(0xFF212121);

  /// 赠送额度：近黑，做图标与强调块。
  static const Color granted = Color(0xFF333333);

  /// 累计消费：与图表同一支蓝，和「消费金额」图对应。
  static const Color consumed = Color(0xFF3B6FD4);

  /// 图表主色：沉稳的蓝灰，比纯黑耐看，接近官方图表的观感。
  static const Color chartPrimary = Color(0xFF3B6FD4);

  /// 图表浅色，用于柱状图与面积填充。
  static const Color chartPrimarySoft = Color(0xFF7BA6E8);

  /// 折线图第二系列（与 token 曲线区分）。
  static const Color chartSecondary = Color(0xFF9E9E9E);

  /// 危险操作。黑白主题下用深灰，靠图标和文字表意。
  static const Color danger = Color(0xFF424242);

  /// 卡面文字（深色卡上的前景色）。
  static const Color onDark = Colors.white;

  static ColorScheme lightScheme() => ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.light,
      );

  static ColorScheme darkScheme() => ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
      );
}

/// 统一间距与圆角，避免各页面各写一套。
class AppStyles {
  AppStyles._();

  static const double pagePadding = 16;
  static const double cardPadding = 16;
  static const double sectionGap = 20;
  static const double itemGap = 12;
  static const double chipGap = 10;
  static const double cardRadius = 16;

  static BorderRadius get cardBorderRadius => BorderRadius.circular(cardRadius);
}
