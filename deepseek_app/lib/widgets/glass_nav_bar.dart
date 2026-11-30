// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 液态玻璃悬浮导航栏。
///
/// 用 BackdropFilter 模糊下方内容，叠半透明底色 + 高光描边 + 投影模拟玻璃质感；
/// 选中项是一枚会滑动回弹的胶囊，用 AnimatedPositioned 实现，不引入第三方依赖。
class GlassNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  const GlassNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    final glassColor = isDark
        ? const Color(0xD92B2B2B)
        : const Color(0xD9FFFFFF);
    final outline = isDark
        ? const Color(0x2EFFFFFF)
        : const Color(0x8AFFFFFF);
    final topHighlight = isDark ? 0.10 : 0.55;
    final tailHighlight = isDark ? 0.0 : 0.05;

    return Container(
      margin: EdgeInsets.fromLTRB(_horizontalMargin, 0, _horizontalMargin,
          _bottomMargin + bottomInset),
      height: _barHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_barRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha:isDark ? 0.45 : 0.16),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_barRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: _blurSigma, sigmaY: _blurSigma),
          child: Container(
            decoration: BoxDecoration(
              color: glassColor,
              borderRadius: BorderRadius.circular(_barRadius),
              border: Border.all(color: outline, width: 1),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha:topHighlight),
                  Colors.white.withValues(alpha:tailHighlight),
                ],
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = destinations.length;
                final itemWidth = constraints.maxWidth / count;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: _slideDuration,
                      curve: Curves.easeOutBack,
                      left: selectedIndex * itemWidth + _capsuleInset,
                      top: _capsuleInset,
                      bottom: _capsuleInset,
                      width: itemWidth - _capsuleInset * 2,
                      child: Container(
                        decoration: BoxDecoration(
                          color: scheme.primary
                              .withValues(alpha:isDark ? 0.28 : 0.12),
                          borderRadius:
                              BorderRadius.circular(_capsuleRadius),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha:0.35),
                            width: 0.8,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _NavItem(
                              destination: destinations[i],
                              selected: i == selectedIndex,
                              onTap: () => onDestinationSelected(i),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static const double _horizontalMargin = 16;
  static const double _bottomMargin = 12;
  static const double _barHeight = 64;
  static const double _barRadius = 28;
  static const double _blurSigma = 20;
  static const double _capsuleInset = 6;
  static const double _capsuleRadius = 22;
  static const Duration _slideDuration = Duration(milliseconds: 320);
}

class _NavItem extends StatelessWidget {
  final NavigationDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: InkResponse(
        onTap: onTap,
        containedInkWell: true,
        highlightColor: color.withValues(alpha:0.12),
        splashColor: color.withValues(alpha:0.2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutBack,
              child: IconTheme(
                data: IconThemeData(color: color, size: 22),
                child: selected
                    ? (destination.selectedIcon ?? destination.icon)
                    : destination.icon,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: 10.5,
                height: 1.1,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
              child: Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
