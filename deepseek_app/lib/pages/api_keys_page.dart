// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_exception.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/skeleton.dart';

/// API Key 管理页：查看、创建、删除。
class ApiKeysPage extends StatefulWidget {
  const ApiKeysPage({super.key});

  @override
  State<ApiKeysPage> createState() => _ApiKeysPageState();
}

class _ApiKeysPageState extends State<ApiKeysPage> {
  List<ApiKeyInfo> _keys = [];
  bool _isLoading = true;
  bool _showFab = true;

  /// 与概览页一致：列表上滑时收起 FAB，下拉时展开，带弹性回弹。
  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (delta.abs() < 2) return false;
      final shouldHide = delta > 0 && notification.metrics.pixels > 80;
      if (shouldHide == _showFab) {
        setState(() => _showFab = !shouldHide);
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    final cached = dataCache.apiKeys;
    if (cached != null) {
      _keys = cached;
      _isLoading = false;
    }
    _loadKeys(silent: cached != null);
  }

  Future<void> _loadKeys({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      final keys = await deepSeekApi.fetchApiKeys();
      if (!mounted) return;
      setState(() => _keys = keys);
      await dataCache.saveApiKeys(keys);
    } on ApiException catch (e) {
      if (mounted && !silent) _showMessage(e.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _showMessage('Key 已复制');
  }

  Future<void> _createKey() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('创建 API Key'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '名称',
            hintText: '例如 production-backend',
            // 描边输入框：点击后 labelText 自动浮到边框左上角（MD3 浮动标签）。
            border: OutlineInputBorder(),
            floatingLabelBehavior: FloatingLabelBehavior.auto,
          ),
          onSubmitted: (value) =>
              Navigator.pop(ctx, value.trim().isEmpty ? 'new-key' : value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              controller.text.trim().isEmpty ? 'new-key' : controller.text.trim(),
            ),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null) return;

    try {
      final created = await deepSeekApi.createApiKey(name);
      if (!mounted) return;
      _showCreatedKeyDialog(created);
      _loadKeys(silent: true);
    } on ApiException catch (e) {
      _showMessage('创建失败：${e.message}');
    }
  }

  void _showCreatedKeyDialog(CreatedApiKey key) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('创建成功'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('请立即复制并妥善保存，此 Key 只显示一次：'),
            const SizedBox(height: 12),
            SelectableText(
              key.fullKey,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () {
              _copyToClipboard(key.fullKey);
              Navigator.pop(ctx);
            },
            icon: const Icon(Icons.copy),
            label: const Text('复制'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteKey(ApiKeyInfo key) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除 API Key'),
        content: Text('确定删除「${key.name}」？删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await deepSeekApi.deleteApiKey(key);
      _loadKeys(silent: true);
    } on ApiException catch (e) {
      _showMessage('删除失败：${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('API Key'),
        actions: [
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: M3Progress(size: 20, strokeWidth: 2.5),
            ),
        ],
      ),
      floatingActionButton: AnimatedSlide(
        offset: _showFab ? Offset.zero : const Offset(0, 1.6),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _showFab ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: FloatingActionButton(
            onPressed: _createKey,
            child: const Icon(Icons.add),
          ),
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      // 与真实列表共用 Card + ListTile 结构，高度一致，加载完成不跳位。
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: 4,
        itemBuilder: (_, __) => const Card(
          child: ListTile(
            leading: ShimmerBlock(width: 24, height: 24, radius: 12),
            title: ShimmerBlock(width: 110, height: 16),
            subtitle: ShimmerBlock(width: 160, height: 13),
            trailing: ShimmerBlock(width: 24, height: 24, radius: 12),
          ),
        ),
      );
    }
    if (_keys.isEmpty) {
      return const Center(child: Text('暂无 API Key，点击右下角创建'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _keys.length,
      itemBuilder: (context, index) {
        final key = _keys[index];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.key),
            title: Text(key.name),
            subtitle: Text('${key.masked} · ${key.createdAt}'),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '删除',
              onPressed: () => _deleteKey(key),
            ),
          ),
        );
      },
    );
  }
}
