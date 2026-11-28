// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

/// 加载占位组件：Material 3 的骨架屏 + 扫光动画。
///
/// 用法：加载中时先显示由 [ShimmerBlock] 拼出的卡片轮廓，
/// 数据到达后再换成真实内容，避免突兀的整屏转圈。
class ShimmerBlock extends StatefulWidget {
  const ShimmerBlock({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 8,
    this.color,
  });

  final double? width;
  final double height;
  final double radius;
  final Color? color;

  @override
  State<ShimmerBlock> createState() => _ShimmerBlockState();
}

class _ShimmerBlockState extends State<ShimmerBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = widget.color ?? scheme.surfaceContainerHighest;
    final highlight = scheme.surface.withValues(alpha: 0.85);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // 高光带从左侧 -1 扫到右侧 2，超出占位块宽度。
        final align = -1.0 + 3.0 * t;
        return ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: Container(
            width: widget.width ?? double.infinity,
            height: widget.height,
            decoration: BoxDecoration(color: base),
            child: ShaderMask(
              shaderCallback: (rect) => LinearGradient(
                begin: Alignment(align - 0.35, 0),
                end: Alignment(align + 0.35, 0),
                colors: [
                  Colors.transparent,
                  highlight,
                  Colors.transparent,
                ],
              ).createShader(rect),
              blendMode: BlendMode.srcATop,
              child: const ColoredBox(color: Colors.white),
            ),
          ),
        );
      },
    );
  }
}

/// Material 3（2023 规范）的环形加载指示器：圆头 + 摆动，替代老式转圈。
class M3Progress extends StatelessWidget {
  const M3Progress({super.key, this.size = 24, this.strokeWidth = 3});

  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        strokeCap: StrokeCap.round,
      ),
    );
  }
}
