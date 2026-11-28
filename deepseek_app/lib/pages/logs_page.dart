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
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  bool _onlyErrors = false;

  Future<void> _copy() async {
    final text = appLog.export();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 ${appLog.entries.length} 条日志')),
    );
  }

  Future<void> _clear() async {
    await appLog.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('日志已清空')),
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
        valueListenable: appLog.revision,
        builder: (context, _, __) {
          final entries = _onlyErrors
              ? appLog.entries.where((e) => e.level == 'ERROR').toList()
              : appLog.entries;
          return Column(
            children: [
              Container(
                width: double.infinity,
                color: scheme.surfaceContainerHighest,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '共 ${appLog.entries.length} 条 · '
                        '${appLog.errorCount} 条错误',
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
                      onSelected: (value) =>
                          setState(() => _onlyErrors = value),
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
                                : '暂无日志。\n'
                                    '接口报错、返回空内容时会自动记录在这里。',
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
                          return _logTile(entry, scheme);
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _logTile(LogEntry entry, ColorScheme scheme) {
    final color = switch (entry.level) {
      'ERROR' => scheme.error,
      'WARN' => const Color(0xFFB26A00),
      _ => scheme.onSurfaceVariant,
    };
    return InkWell(
      onLongPress: () async {
        await Clipboard.setData(ClipboardData(text: entry.toLine()));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制这条日志')),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
              ],
            ),
            const SizedBox(height: 3),
            Text(
              entry.message,
              style: const TextStyle(fontSize: 12.5, height: 1.45),
            ),
            if (entry.detail != null && entry.detail!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry.detail!,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    fontFamily: 'monospace',
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
