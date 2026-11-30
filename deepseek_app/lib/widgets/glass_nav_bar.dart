// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 悬浮导航栏停靠的边缘。
enum GlassNavDock { bottom, left, right, top }

/// 悬浮导航栏的停靠位置，可持久化到偏好设置。
class GlassNavPosition {
  final GlassNavDock dock;

  /// 沿边缘方向的像素偏移：左右停靠时表示距顶部距离，上下停靠时表示距水平中心距离。
  final double offset;

  const GlassNavPosition({required this.dock, required this.offset});

  Map<String, dynamic> toJson() => {
        'dock': dock.name,
        'offset': offset,
      };

  factory GlassNavPosition.fromJson(Map<dynamic, dynamic>? json) {
    final name = '${json?['dock'] ?? 'bottom'}';
    final dock = GlassNavDock.values.firstWhere(
      (d) => d.name == name,
      orElse: () => GlassNavDock.bottom,
    );
    final offset = (json?['offset'] as num?)?.toDouble() ?? 0;
    return GlassNavPosition(dock: dock, offset: offset);
  }

  static const defaultPosition = GlassNavPosition(
    dock: GlassNavDock.bottom,
    offset: 0,
  );
}

/// 液态玻璃悬浮导航栏。
///
/// - 用 BackdropFilter 模糊下方内容，叠半透明底色 + 高光描边 + 投影模拟玻璃质感；
/// - 选中项是一枚会滑动回弹的胶囊，用 AnimatedPositioned 实现；
/// - 长按栏体进入拖拽态，拖动到任意位置后松手吸附到最近的边缘；
/// - 内容滚动时整体平滑滑出/滑回屏幕。
/// 全部用 Flutter 内置组件实现，不引入第三方依赖。
class GlassNavBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  /// 内容是否向下滚动（滚动时隐藏导航栏）。
  final bool hidden;

  /// 持久化的停靠位置。
  final GlassNavPosition position;

  /// 用户拖动停靠位置变化后的回调。
  final ValueChanged<GlassNavPosition> onPositionChanged;

  const GlassNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.hidden = false,
    this.position = GlassNavPosition.defaultPosition,
    required this.onPositionChanged,
  });

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar> {
  late GlassNavDock _dock;
  late double _offset;

  /// 拖拽中的临时左上角坐标；为 null 表示按停靠位置摆放。
  Offset? _dragPos;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _dock = widget.position.dock;
    _offset = widget.position.offset;
  }

  @override
  void didUpdateWidget(GlassNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部（如恢复默认）改了位置且当前没在拖，跟随更新。
    if (!_dragging && oldWidget.position != widget.position) {
      _dock = widget.position.dock;
      _offset = widget.position.offset;
    }
  }

  Size get _screen => MediaQuery.sizeOf(context);
  EdgeInsets get _viewPadding => MediaQuery.viewPaddingOf(context);

  bool get _vertical =>
      _dock == GlassNavDock.left || _dock == GlassNavDock.right;

  double get _barWidth =>
      _vertical ? _verticalWidth : _screen.width - _horizontalMargin * 2;

  double get _barHeight => _vertical ? _verticalHeight : _barHeightHorizontal;

  double get _verticalHeight {
    final raw = widget.destinations.length * _verticalItemHeight + _capsuleInset * 2;
    final max = _screen.height - _viewPadding.top - _viewPadding.bottom - 24;
    return raw.clamp(120.0, max < 120 ? 120.0 : max);
  }

  /// 按停靠位置计算左上角坐标。
  Offset _dockedPosition() {
    final s = _screen;
    final pad = _viewPadding;
    final w = _barWidth;
    final h = _barHeight;
    switch (_dock) {
      case GlassNavDock.bottom:
        return Offset(
          (s.width - w) / 2 + _offset,
          s.height - h - _bottomMargin - pad.bottom,
        );
      case GlassNavDock.top:
        return Offset(
          (s.width - w) / 2 + _offset,
          _bottomMargin + pad.top,
        );
      case GlassNavDock.left:
        return Offset(
          _bottomMargin,
          _offset.clamp(
            pad.top + _bottomMargin,
            s.height - h - pad.bottom - _bottomMargin,
          ),
        );
      case GlassNavDock.right:
        return Offset(
          s.width - w - _bottomMargin,
          _offset.clamp(
            pad.top + _bottomMargin,
            s.height - h - pad.bottom - _bottomMargin,
          ),
        );
    }
  }

  void _onLongPress() {
    setState(() {
      _dragging = true;
      _dragPos = _dockedPosition();
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    setState(() {
      final base = _dragPos ?? _dockedPosition();
      var next = base + details.delta;
      final s = _screen;
      final pad = _viewPadding;
      // 限制在屏幕内，留出安全区。
      final dx = next.dx.clamp(pad.left + 4.0, s.width - _barWidth - pad.right - 4.0);
      final dy = next.dy.clamp(pad.top + 4.0, s.height - _barHeight - pad.bottom - 4.0);
      next = Offset(dx, dy);
      _dragPos = next;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (!_dragging) return;
    final pos = _dragPos ?? _dockedPosition();
    final center = pos + Offset(_barWidth / 2, _barHeight / 2);
    final s = _screen;

    // 依据中心点吸附到最近的边缘。
    late GlassNavDock newDock;
    if (center.dx < s.width * 0.25) {
      newDock = GlassNavDock.left;
    } else if (center.dx > s.width * 0.75) {
      newDock = GlassNavDock.right;
    } else if (center.dy < s.height * 0.18) {
      newDock = GlassNavDock.top;
    } else {
      newDock = GlassNavDock.bottom;
    }

    final vertical = newDock == GlassNavDock.left || newDock == GlassNavDock.right;
    final double newOffset = vertical
        ? center.dy - _verticalHeight / 2
        : center.dx - (s.width - _horizontalMargin * 2) / 2;

    setState(() {
      _dock = newDock;
      _offset = newOffset;
      _dragging = false;
      _dragPos = null;
    });
    widget.onPositionChanged(GlassNavPosition(dock: newDock, offset: newOffset));
  }

  Offset get _hideOffset {
    switch (_dock) {
      case GlassNavDock.bottom:
        return const Offset(0, 2.4);
      case GlassNavDock.top:
        return const Offset(0, -2.4);
      case GlassNavDock.left:
        return const Offset(-2.4, 0);
      case GlassNavDock.right:
        return const Offset(2.4, 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final glassColor = isDark
        ? const Color(0xD92B2B2B)
        : const Color(0xD9FFFFFF);
    final outline = isDark
        ? const Color(0x2EFFFFFF)
        : const Color(0x8AFFFFFF);
    final topHighlight = isDark ? 0.10 : 0.55;
    final tailHighlight = isDark ? 0.0 : 0.05;

    final pos = _dragPos ?? _dockedPosition();

    return AnimatedPositioned(
      duration: _dragging ? Duration.zero : _dockDuration,
      curve: Curves.easeOutBack,
      left: pos.dx,
      top: pos.dy,
      child: AnimatedSlide(
        offset: widget.hidden && !_dragging ? _hideOffset : Offset.zero,
        duration: _hideDuration,
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: _dragging ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          child: GestureDetector(
            onLongPress: _onLongPress,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            onPanCancel: () {
              if (_dragging) {
                setState(() {
                  _dragging = false;
                  _dragPos = null;
                });
              }
            },
            child: Container(
              width: _barWidth,
              height: _barHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_barRadius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                        alpha: _dragging
                            ? (isDark ? 0.6 : 0.3)
                            : (isDark ? 0.45 : 0.16)),
                    blurRadius: _dragging ? 34 : 24,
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
                          Colors.white.withValues(alpha: topHighlight),
                          Colors.white.withValues(alpha: tailHighlight),
                        ],
                      ),
                    ),
                    child: _buildItems(scheme, isDark),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItems(ColorScheme scheme, bool isDark) {
    final count = widget.destinations.length;
    if (_vertical) {
      final itemHeight = _barHeight / count;
      return Stack(
        children: [
          AnimatedPositioned(
            duration: _slideDuration,
            curve: Curves.easeOutBack,
            left: _capsuleInset,
            right: _capsuleInset,
            top: widget.selectedIndex * itemHeight + _capsuleInset / 2,
            height: itemHeight - _capsuleInset,
            child: _capsule(scheme, isDark),
          ),
          Column(
            children: [
              for (var i = 0; i < count; i++)
                SizedBox(
                  height: itemHeight,
                  child: _NavItem(
                    destination: widget.destinations[i],
                    selected: i == widget.selectedIndex,
                    compact: true,
                    onTap: _dragging
                        ? null
                        : () => widget.onDestinationSelected(i),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / count;
        return Stack(
          children: [
            AnimatedPositioned(
              duration: _slideDuration,
              curve: Curves.easeOutBack,
              left: widget.selectedIndex * width + _capsuleInset,
              top: _capsuleInset,
              bottom: _capsuleInset,
              width: width - _capsuleInset * 2,
              child: _capsule(scheme, isDark),
            ),
            Row(
              children: [
                for (var i = 0; i < count; i++)
                  Expanded(
                    child: _NavItem(
                      destination: widget.destinations[i],
                      selected: i == widget.selectedIndex,
                      onTap: _dragging
                          ? null
                          : () => widget.onDestinationSelected(i),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _capsule(ColorScheme scheme, bool isDark) => Container(
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: isDark ? 0.28 : 0.12),
          borderRadius: BorderRadius.circular(_capsuleRadius),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.35),
            width: 0.8,
          ),
        ),
      );

  static const double _horizontalMargin = 16;
  static const double _bottomMargin = 12;
  static const double _barHeightHorizontal = 64;
  static const double _verticalWidth = 62;
  static const double _verticalItemHeight = 56;
  static const double _barRadius = 28;
  static const double _blurSigma = 20;
  static const double _capsuleInset = 6;
  static const double _capsuleRadius = 22;
  static const Duration _slideDuration = Duration(milliseconds: 320);
  static const Duration _dockDuration = Duration(milliseconds: 360);
  static const Duration _hideDuration = Duration(milliseconds: 300);
}

class _NavItem extends StatelessWidget {
  final NavigationDestination destination;
  final bool selected;
  final bool compact;
  final VoidCallback? onTap;

  const _NavItem({
    required this.destination,
    required this.selected,
    this.compact = false,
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
        highlightColor: color.withValues(alpha: 0.12),
        splashColor: color.withValues(alpha: 0.2),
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
            SizedBox(height: compact ? 2 : 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: compact ? 9 : 10.5,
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
