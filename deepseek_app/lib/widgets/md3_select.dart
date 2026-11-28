// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

/// 下拉选项。
class Md3SelectItem<T> {
  const Md3SelectItem({required this.value, required this.label});

  final T value;
  final String label;
}

/// Material 3 风格的描边下拉选择器，形态参照 mdui 的 `<mdui-select>`：
/// 1dp 描边、4dp 圆角、小字标签压在上沿内侧、右侧展开箭头，
/// 点开是 MD3 菜单（4dp 圆角、surfaceContainer 底色、选中项带勾）。
///
/// 单选语义：当前值就是列表中某个选项的值，不提供多选。
class Md3Select<T> extends StatefulWidget {
  const Md3Select({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.onSameValue,
    this.valueLabel,
  });

  /// 上沿的小字标签，例如「时间范围」。
  final String label;

  /// 当前选中的值。
  final T value;

  /// 候选列表，第一项通常代表「全部」。
  final List<Md3SelectItem<T>> items;

  final ValueChanged<T> onChanged;

  /// 选中的还是当前值时的回调。自定义日期这类「再点一次要重新选」的场景用得上。
  final VoidCallback? onSameValue;

  /// 显示在框里的文字。不给时按 value 去 items 里查，
  /// 自定义时间范围这类「选中项文字会变」的场景可以在外面直接算好传进来。
  final String? valueLabel;

  @override
  State<Md3Select<T>> createState() => _Md3SelectState<T>();
}

class _Md3SelectState<T> extends State<Md3Select<T>> {
  final GlobalKey _anchorKey = GlobalKey();

  String get _valueLabel {
    final override = widget.valueLabel;
    if (override != null && override.isNotEmpty) return override;
    for (final item in widget.items) {
      if (item.value == widget.value) return item.label;
    }
    return widget.items.isEmpty ? '—' : widget.items.first.label;
  }

  Future<void> _open() async {
    final anchor = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (anchor == null || overlay == null) return;

    final topLeft = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(
        topLeft.dx,
        topLeft.dy + anchor.size.height + 4,
        anchor.size.width,
        0,
      ),
      Offset.zero & overlay.size,
    );

    final scheme = Theme.of(context).colorScheme;
    final picked = await showMenu<T>(
      context: context,
      position: position,
      color: scheme.surfaceContainer,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      items: [
        for (final item in widget.items)
          PopupMenuItem<T>(
            value: item.value,
            height: 44,
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: item.value == widget.value
                      ? Icon(Icons.check, size: 18, color: scheme.primary)
                      : null,
                ),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    if (picked == null || !mounted) return;
    if (picked == widget.value) {
      widget.onSameValue?.call();
      return;
    }
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(4);

    return SizedBox(
      height: 56,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          key: _anchorKey,
          decoration: BoxDecoration(
            border: Border.all(
              color: scheme.outline,
              width: 1,
            ),
            borderRadius: radius,
          ),
          child: InkWell(
            onTap: _open,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _valueLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.2,
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 22,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
