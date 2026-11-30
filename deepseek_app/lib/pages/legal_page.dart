// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../core/app_colors.dart';
import '../core/app_log.dart';

/// 一份内置的官方协议。
///
/// 正文随安装包一起发布随包附带，作为断网且无缓存时的最后兜底；
/// 正常打开时优先展示本地缓存，并在后台拉取官网最新版本覆盖。
class LegalDoc {
  final String title;
  final String asset;
  final String sourceUrl;

  const LegalDoc({
    required this.title,
    required this.asset,
    required this.sourceUrl,
  });

  /// 随包内置版本的抓取日期，仅作记录，实时版本以页面上的同步时间为准。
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
class LegalPage extends StatefulWidget {
  final int initialIndex;

  const LegalPage({super.key, this.initialIndex = 0});

  @override
  State<LegalPage> createState() => _LegalPageState();
}

class _LegalPageState extends State<LegalPage> {
  /// AppBar 刷新按钮的通知源：递增即让各协议页重新拉取官网。
  final ValueNotifier<int> _refreshTick = ValueNotifier<int>(0);

  @override
  void dispose() {
    _refreshTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: LegalDoc.all.length,
      initialIndex: widget.initialIndex.clamp(0, LegalDoc.all.length - 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('协议与政策'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '刷新官网正文',
              onPressed: () => _refreshTick.value++,
            ),
          ],
          bottom: TabBar(
            tabs: [
              for (final doc in LegalDoc.all) Tab(text: doc.title),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final doc in LegalDoc.all)
              _LegalBody(doc: doc, refreshTick: _refreshTick),
          ],
        ),
      ),
    );
  }
}

class _LegalBody extends StatefulWidget {
  final LegalDoc doc;
  final ValueNotifier<int> refreshTick;

  const _LegalBody({required this.doc, required this.refreshTick});

  @override
  State<_LegalBody> createState() => _LegalBodyState();
}

class _LegalBodyState extends State<_LegalBody>
    with AutomaticKeepAliveClientMixin {
  /// 加密存储，与项目里 app_log / data_cache 保持同样配置。
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  String? _text;
  String? _error;
  String? _syncLabel;
  bool _refreshing = false;
  bool _fetching = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refreshTick.addListener(_handleRefresh);
    _load();
  }

  @override
  void dispose() {
    widget.refreshTick.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() => _load(force: true);

  Future<void> _load({bool force = false}) async {
    if (force && _fetching) return;

    // 1) 先展示本地缓存，保证断网也能立刻读；连缓存都没有再退回内置 asset。
    if (!force) {
      final cachedText = await _readCachedText();
      if (cachedText != null && cachedText.isNotEmpty) {
        final cachedAt = await _readCachedTime();
        if (!mounted) return;
        setState(() {
          _text = cachedText;
          _syncLabel = cachedAt == null
              ? '本地版本'
              : '已同步 · ${_formatTime(cachedAt)}';
          _error = null;
        });
      } else {
        final assetText = await _readAsset();
        if (!mounted) return;
        setState(() {
          _text = assetText;
          _syncLabel = '本地版本';
          _error = assetText == null ? '未找到协议正文' : null;
        });
      }
    }

    // 2) 后台实时拉取官网，成功后覆盖正文并落缓存。
    _fetching = true;
    if (mounted) setState(() => _refreshing = true);
    try {
      final response = await http
          .get(
            Uri.parse(widget.doc.sourceUrl),
            headers: const {
              'User-Agent': 'Mozilla/5.0 (Linux; Android) DeepseekApp/2.0',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final plain = _htmlToPlainText(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (plain.trim().isEmpty) throw StateError('正文为空');

      final now = DateTime.now();
      await _writeCache(plain, now);
      if (!mounted) return;
      setState(() {
        _text = plain;
        _syncLabel = '已同步 · ${_formatTime(now)}';
        _error = null;
      });
    } catch (e) {
      // 拉取失败保持静默：缓存或内置正文继续可读，只记一条日志。
      appLog.warn('legal', '官网正文拉取失败：${widget.doc.title} $e');
      if (_text == null) {
        final assetText = await _readAsset();
        if (!mounted) return;
        setState(() {
          _text = assetText;
          _syncLabel = '本地版本';
          _error = assetText == null ? '未找到协议正文' : null;
        });
      }
    } finally {
      _fetching = false;
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 读取缓存正文，缓存 key 直接用 doc.asset。
  Future<String?> _readCachedText() async {
    try {
      final raw = await _storage.read(key: widget.doc.asset);
      return (raw == null || raw.isEmpty) ? null : raw;
    } catch (_) {
      return null;
    }
  }

  /// 读取上次成功同步的时间。
  Future<DateTime?> _readCachedTime() async {
    try {
      final raw = await _storage.read(key: '${widget.doc.asset}::syncedAt');
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String text, DateTime at) async {
    try {
      await _storage.write(key: widget.doc.asset, value: text);
      await _storage.write(
        key: '${widget.doc.asset}::syncedAt',
        value: at.toIso8601String(),
      );
    } catch (e) {
      appLog.warn('legal', '正文缓存写入失败：${widget.doc.title} $e');
    }
  }

  /// 最后兜底：随包内置的纯文本。
  Future<String?> _readAsset() async {
    try {
      return await rootBundle.loadString(widget.doc.asset);
    } catch (e) {
      appLog.warn('legal', '内置正文读取失败：${widget.doc.title} $e');
      return null;
    }
  }

  /// 把官网 HTML 粗略转成纯文本：去脚本样式、标签转行、解码实体。
  /// 标题转成 `## `、列表项转成 `- `，复用下面的块渲染逻辑。
  String _htmlToPlainText(String html) {
    var s = html;

    // 去掉 script / style 块和注释，避免把脚本当正文。
    s = s.replaceAll(
      RegExp(r'<script\b[^>]*>[\s\S]*?</script\s*>', caseSensitive: false),
      '',
    );
    s = s.replaceAll(
      RegExp(r'<style\b[^>]*>[\s\S]*?</style\s*>', caseSensitive: false),
      '',
    );
    s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

    // 块级标签收尾转成换行。
    s = s.replaceAll(
      RegExp(
        r'<(br|/p|/div|/section|/ul|/ol|/tr|/table)\b[^>]*>',
        caseSensitive: false,
      ),
      '\n',
    );
    // 标题与列表项加上标记，让 _buildBlocks 按标题/列表样式渲染。
    s = s.replaceAllMapped(
      RegExp(r'<h[1-6]\b[^>]*>([\s\S]*?)</h[1-6]\s*>', caseSensitive: false),
      (m) => '\n## ${m.group(1)?.trim() ?? ''}\n',
    );
    s = s.replaceAllMapped(
      RegExp(r'<li\b[^>]*>([\s\S]*?)</li\s*>', caseSensitive: false),
      (m) => '\n- ${m.group(1)?.trim() ?? ''}\n',
    );
    // 其余标签一律去掉。注意必须放在实体解码之前，避免 &lt; 被误当标签。
    s = s.replaceAll(RegExp(r'<[^>]+>'), '');
    s = _decodeEntities(s);

    // 规整空白：每行压成单空格、去掉首尾空白和空行。
    return s
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  /// 解码常见 HTML 实体：命名实体与 &#123; / &#x1F600; 数字实体。
  String _decodeEntities(String s) {
    s = s.replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);?'),
      (m) {
        final cp = int.tryParse(m.group(1) ?? '', radix: 16);
        return cp == null ? m.group(0)! : String.fromCharCode(cp);
      },
    );
    s = s.replaceAllMapped(
      RegExp(r'&#(\d+);?'),
      (m) {
        final cp = int.tryParse(m.group(1) ?? '');
        return cp == null ? m.group(0)! : String.fromCharCode(cp);
      },
    );
    const named = <String, String>{
      'nbsp': ' ',
      'amp': '&',
      'lt': '<',
      'gt': '>',
      'quot': '"',
      'apos': "'",
      'mdash': '—',
      'ndash': '–',
      'hellip': '…',
      'middot': '·',
      'copy': '©',
      'reg': '®',
    };
    return s.replaceAllMapped(
      RegExp(r'&([a-zA-Z][a-zA-Z0-9]*);?'),
      (m) => named[m.group(1)?.toLowerCase()] ?? m.group(0)!,
    );
  }

  String _formatTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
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
    final synced = _syncLabel?.startsWith('已同步') ?? false;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          child: Row(children: [
            Icon(
              synced ? Icons.cloud_done_outlined : Icons.storage_outlined,
              size: 13,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _syncLabel ?? '本地版本',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
            if (_refreshing)
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.primary,
                ),
              ),
          ]),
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
