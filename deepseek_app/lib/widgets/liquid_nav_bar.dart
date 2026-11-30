// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter_liquid_glass_kit/flutter_liquid_glass_kit.dart';

/// 基于 flutter_liquid_glass_kit 的液态玻璃悬浮导航栏。
///
/// 选中胶囊跟手拖拽、弹性形变，玻璃质感由包按平台渲染：
/// iOS/macOS 走原生 SwiftUI glass，Android 走 Flutter 毛玻璃回退渲染。
/// 这里把包的 [LiquidGlassNavItem] 适配成项目在用的 [NavigationDestination]，
/// 主页壳无需关心底层用的是哪个组件。返回的是 [Positioned]，需放进 Stack。
class LiquidNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  const LiquidNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 项目是黑白灰阶主题，胶囊也保持中性：深色主题用深色玻璃，
    // 浅色主题用浅色玻璃，跟现有 GlassNavBar 的明暗观感一致。
    final settings = isDark
        ? LiquidGlassSettings.matteDark
        : LiquidGlassSettings.matteLight;

    final items = [
      for (final d in destinations)
        LiquidGlassNavItem(
          icon: d.icon,
          activeIcon: d.selectedIcon ?? d.icon,
          label: d.label,
        ),
    ];

    return LiquidGlassFloatingNavBar(
      horizontalPadding: 16,
      bottomPadding: 12,
      child: LiquidGlassNavBar(
        currentIndex: selectedIndex,
        onTap: onDestinationSelected,
        items: items,
        height: 64,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        activeColor: scheme.primary,
        inactiveColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        settings: settings,
        androidAnimationStyle: LiquidGlassNavBarAnimationStyle.liquid,
        // 向下滚动时折叠、上滑或闲置后恢复，替代主页壳里手写的一整套显隐逻辑。
        scrollConfiguration: const LiquidGlassNavBarScrollConfiguration(
          collapsedScale: 0.86,
          collapseThreshold: 12,
          expandThreshold: 12,
          animationDuration: Duration(milliseconds: 280),
          idleExpandDuration: Duration(seconds: 4),
        ),
      ),
    );
  }
}
