// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_log.dart';

/// 运行日志页。
///
/// 接口返回空、返回非 JSON、被风控拦截这类问题，用户可以直接在这里看到，
/// 复制出来发给维护者即可，不用连电脑抓 logcat。
///
/// 普通日志与网络请求日志分开：顶部用分段控件切换，各自独立存储。
/// 详情默认折叠，点开带过渡与回收动画（回弹曲线），不再一上来全展开。
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  /// 当前查看哪一类：false 普通日志，true 请求日志。
  bool _requestTab = false;
  bool _onlyErrors = false;

  /// 当前展开的日志详情索引（列表倒序后的 index），-1 表示都收起。
  int _expandedIndex = -1;

  ValueNotifier<int> get _notifier =>
      _requestTab ? appLog.requestRevision : appLog.revision;

  List<LogEntry> get _source =>
      _requestTab ? appLog.requestEntries : appLog.entries;

  void _switchTab(bool request) {
    setState(() {
      _requestTab = request;
      _expandedIndex = -1;
      _onlyErrors = false;
    });
  }

  Future<void> _copy() async {
    final text = _requestTab ? appLog.exportRequests() : appLog.export();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 ${_source.length} 条日志')),
    );
  }

  Future<void> _clear() async {
    await appLog.clearNormal();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清空当前日志')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('运行日志'),
        actions: [
          IconButton(
            onPressed: _copy,
            icon: const Icon(Icons.copy_all_outlined),
            tooltip: '复制全部',
          ),
          IconButton(
            onPressed: _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: '清空',
          ),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: _notifier,
        builder: (context, _, __) {
          final all = _source;
          final entries =
              _onlyErrors ? all.where((e) => e.level == 'ERROR').toList() : all;
          final errorCount = all.where((e) => e.level == 'ERROR').length;
          return Column(
            children: [
              // 普通 / 请求日志切换。
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('普通日志')),
                    ButtonSegment(value: true, label: Text('请求日志')),
                  ],
                  selected: {_requestTab},
                  onSelectionChanged: (v) => _switchTab(v.first),
                ),
              ),
              Container(
                width: double.infinity,
                color: scheme.surfaceContainerHighest,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '共 ${all.length} 条 · $errorCount 条错误',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    FilterChip(
                      label: const Text('只看错误', style: TextStyle(fontSize: 11)),
                      selected: _onlyErrors,
                      visualDensity: VisualDensity.compact,
                      onSelected: (value) => setState(() {
                        _onlyErrors = value;
                        _expandedIndex = -1;
                      }),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            _onlyErrors
                                ? '没有错误日志'
                                : (_requestTab
                                    ? '暂无请求日志。\n接口调用会自动记录在这里。'
                                    : '暂无日志。\n接口报错、返回空内容时会自动记录在这里。'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.7,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const Divider(height: 12),
                        itemBuilder: (context, index) {
                          // 最新的排最前，排查问题时不用滚到底。
                          final entry = entries[entries.length - 1 - index];
                          return _logTile(entry, scheme, index);
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _logTile(LogEntry entry, ColorScheme scheme, int index) {
    final color = switch (entry.level) {
      'ERROR' => scheme.error,
      'WARN' => const Color(0xFFB26A00),
      _ => scheme.onSurfaceVariant,
    };
    final expanded = _expandedIndex == index;
    final hasDetail = entry.detail != null && entry.detail!.isNotEmpty;
    return InkWell(
      onTap: hasDetail
          ? () => setState(() => _expandedIndex = expanded ? -1 : index)
          : null,
      onLongPress: () async {
        await Clipboard.setData(ClipboardData(text: entry.toLine()));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制这条日志')),
        );
      },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  entry.timeLabel,
                  style:
                      TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    entry.level,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                if (entry.tag.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    entry.tag,
                    style: TextStyle(fontSize: 10.5, color: scheme.primary),
                  ),
                ],
                const Spacer(),
                if (hasDetail)
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              entry.message,
              style: const TextStyle(fontSize: 12.5, height: 1.45),
            ),
            // 详情点击展开：AnimatedSize 负责过渡与回收，
            // easeOutBack 给一点回弹手感，不直接弹窗也不跳页。
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              alignment: Alignment.topCenter,
              child: expanded && hasDetail
                  ? Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        entry.detail!,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          fontFamily: 'monospace',
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }
}
