// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

/// 紧凑的日期区间选择弹窗。
///
/// 系统自带的 showDateRangePicker 在手机上会铺满整屏，选个日期像换了页面；
/// 这里做成一个 340 宽的小卡片，月份可翻，点两下定起止，符合「弹一下就好」的预期。
class DateRangeDialog extends StatefulWidget {
  final DateTimeRange? initial;
  final DateTime? maxDate;

  const DateRangeDialog({super.key, this.initial, this.maxDate});

  static Future<DateTimeRange?> show(
    BuildContext context, {
    DateTimeRange? initial,
    DateTime? maxDate,
  }) {
    return showDialog<DateTimeRange>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => DateRangeDialog(initial: initial, maxDate: maxDate),
    );
  }

  @override
  State<DateRangeDialog> createState() => _DateRangeDialogState();
}

class _DateRangeDialogState extends State<DateRangeDialog> {
  late DateTime _month;
  DateTime? _start;
  DateTime? _end;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _limit => widget.maxDate ?? _today;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _start = initial?.start;
    _end = initial?.end;
    final anchor = _end ?? _limit;
    _month = DateTime(anchor.year, anchor.month, 1);
  }

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  void _pick(DateTime day) {
    if (day.isAfter(_limit)) return;
    setState(() {
      if (_start == null || _end != null) {
        _start = day;
        _end = null;
        return;
      }
      if (day.isBefore(_start!)) {
        _end = _start;
        _start = day;
      } else {
        _end = day;
      }
    });
  }

  void _applyPreset(int days) {
    final end = _limit;
    // 用日期分量做减法，避免 DST 切换区 ±1 小时导致起止日相差一天。
    final start = DateTime(end.year, end.month, end.day - (days - 1));
    setState(() {
      _start = start;
      _end = end;
      _month = DateTime(start.year, start.month, 1);
    });
  }

  void _applyThisMonth() {
    final start = DateTime(_limit.year, _limit.month, 1);
    setState(() {
      _start = start;
      _end = _limit;
      _month = start;
    });
  }

  /// 上月整月。
  void _applyLastMonth() {
    final start = DateTime(_limit.year, _limit.month - 1, 1);
    setState(() {
      _start = start;
      _end = DateTime(_limit.year, _limit.month, 0);
      _month = start;
    });
  }

  /// 上月 1 日到今天：跨月的「最近一段」，用的人最多。
  void _applyFromLastMonth() {
    final start = DateTime(_limit.year, _limit.month - 1, 1);
    setState(() {
      _start = start;
      _end = _limit;
      _month = start;
    });
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _inRange(DateTime day) {
    if (_start == null) return false;
    final end = _end ?? _start!;
    return !day.isBefore(_start!) && !day.isAfter(end);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '选择时间范围',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: '关闭',
                  ),
                ],
              ),
              Text(
                _rangeLabel(),
                style:
                    TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              _monthHeader(scheme),
              _weekHeader(scheme),
              const SizedBox(height: 4),
              _grid(scheme),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _presetChip('近 7 天', () => _applyPreset(7)),
                  _presetChip('近 30 天', () => _applyPreset(30)),
                  _presetChip('本月', _applyThisMonth),
                  _presetChip('上月', _applyLastMonth),
                  _presetChip('上月至今', _applyFromLastMonth),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _start == null
                        ? null
                        : () {
                            final end = _end ?? _start!;
                            Navigator.pop(
                              context,
                              DateTimeRange(start: _start!, end: end),
                            );
                          },
                    child: const Text('确定'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _rangeLabel() {
    if (_start == null) return '点一下选开始日期，再点一下选结束日期';
    String fmt(DateTime d) => '${d.year}/${d.month}/${d.day}';
    if (_end == null) return '开始 ${fmt(_start!)} · 再选结束日期';
    return '${fmt(_start!)} — ${fmt(_end!)}';
  }

  Widget _monthHeader(ColorScheme scheme) {
    final now = DateTime.now();
    final canGoNext = _month.isBefore(DateTime(now.year, now.month, 1));
    return Row(
      children: [
        IconButton(
          onPressed: () => setState(
            () => _month = DateTime(_month.year, _month.month - 1, 1),
          ),
          icon: const Icon(Icons.chevron_left),
          tooltip: '上个月',
        ),
        Expanded(
          child: Text(
            '${_month.year} 年 ${_month.month} 月',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          onPressed: canGoNext
              ? () => setState(
                    () => _month = DateTime(_month.year, _month.month + 1, 1),
                  )
              : null,
          icon: const Icon(Icons.chevron_right),
          tooltip: '下个月',
        ),
      ],
    );
  }

  Widget _weekHeader(ColorScheme scheme) {
    return Row(
      children: [
        for (final label in _weekdays)
          Expanded(
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _grid(ColorScheme scheme) {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    // weekday：周一 = 1，这里转成 0 基的列号。
    final leading = first.weekday - 1;
    final cells = <Widget>[];

    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(_month.year, _month.month, day);
      final disabled = date.isAfter(_limit);
      final selected = (_start != null && _sameDay(date, _start!)) ||
          (_end != null && _sameDay(date, _end!));
      final between = _inRange(date) && !selected;
      cells.add(
        InkWell(
          onTap: disabled ? null : () => _pick(date),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            margin: const EdgeInsets.all(1.5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary
                  : between
                      ? scheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$day',
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: disabled
                    ? scheme.onSurface.withValues(alpha: 0.25)
                    : selected
                        ? scheme.onPrimary
                        : scheme.onSurface,
              ),
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.05,
      children: cells,
    );
  }

  Widget _presetChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }
}
