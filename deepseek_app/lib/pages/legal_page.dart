// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_colors.dart';

/// 一份内置的官方协议。
///
/// 正文是从官方 CDN 抓下来转成纯文本的，随安装包一起发布，
/// 点开直接读，不用跳浏览器，断网也能看。
class LegalDoc {
  final String title;
  final String asset;
  final String sourceUrl;

  const LegalDoc({
    required this.title,
    required this.asset,
    required this.sourceUrl,
  });

  static const String syncedAt = '2026-11-28';

  static const List<LegalDoc> all = [
    LegalDoc(
      title: '服务协议',
      asset: 'assets/legal/deepseek-terms-of-use.txt',
      sourceUrl:
          'https://cdn.deepseek.com/policies/zh-CN/deepseek-terms-of-use.html',
    ),
    LegalDoc(
      title: '隐私政策',
      asset: 'assets/legal/deepseek-privacy-policy.txt',
      sourceUrl:
          'https://cdn.deepseek.com/policies/zh-CN/deepseek-privacy-policy.html',
    ),
    LegalDoc(
      title: '开放平台协议',
      asset: 'assets/legal/deepseek-open-platform-terms-of-service.txt',
      sourceUrl:
          'https://cdn.deepseek.com/policies/zh-CN/deepseek-open-platform-terms-of-service.html',
    ),
  ];
}

/// 协议阅读页。三个标签：服务协议、隐私政策、开放平台协议。
class LegalPage extends StatelessWidget {
  final int initialIndex;

  const LegalPage({super.key, this.initialIndex = 0});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: LegalDoc.all.length,
      initialIndex: initialIndex.clamp(0, LegalDoc.all.length - 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('协议与政策'),
          bottom: TabBar(
            tabs: [
              for (final doc in LegalDoc.all) Tab(text: doc.title),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final doc in LegalDoc.all) _LegalBody(doc: doc),
          ],
        ),
      ),
    );
  }
}

class _LegalBody extends StatefulWidget {
  final LegalDoc doc;

  const _LegalBody({required this.doc});

  @override
  State<_LegalBody> createState() => _LegalBodyState();
}

class _LegalBodyState extends State<_LegalBody>
    with AutomaticKeepAliveClientMixin {
  static final Map<String, String> _cache = {};

  String? _text;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached = _cache[widget.doc.asset];
    if (cached != null) {
      setState(() => _text = cached);
      return;
    }
    try {
      final text = await rootBundle.loadString(widget.doc.asset);
      _cache[widget.doc.asset] = text;
      if (!mounted) return;
      setState(() => _text = text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '读取失败：$e');
    }
  }

  Future<void> _copy() async {
    final text = _text;
    if (text == null || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('全文已复制')));
  }

  Future<void> _openSource() async {
    final uri = Uri.parse(widget.doc.sourceUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('没有可用的浏览器')));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    final text = _text;
    if (text == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }

    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          child: Text(
            '官方原文内置版 · 同步于 ${LegalDoc.syncedAt} · 断网也能看',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: SelectionArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: _buildBlocks(context, text),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _copy,
                  icon: const Icon(Icons.copy_all, size: 18),
                  label: const Text('复制全文'),
                ),
              ),
              const SizedBox(width: AppStyles.itemGap),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _openSource,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('官网原文'),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  /// 纯文本按行渲染：`## ` 开头是标题，其余按段落，行高放松一点好读。
  List<Widget> _buildBlocks(BuildContext context, String text) {
    final theme = Theme.of(context);
    final blocks = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('## ')) {
        blocks.add(Padding(
          padding: EdgeInsets.only(
            top: blocks.isEmpty ? 0 : 18,
            bottom: 6,
          ),
          child: Text(
            line.substring(3),
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ));
      } else if (line.startsWith('- ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('·  '),
              Expanded(
                child: Text(
                  line.substring(2),
                  style: const TextStyle(fontSize: 13.5, height: 1.75),
                ),
              ),
            ],
          ),
        ));
      } else {
        blocks.add(Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            line,
            style: const TextStyle(fontSize: 13.5, height: 1.75),
          ),
        ));
      }
    }
    return blocks;
  }
}
