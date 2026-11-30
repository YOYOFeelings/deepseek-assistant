// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/announcement.dart';
import '../core/app_colors.dart';

/// 公告页：重要公告置顶，其余按分类折叠分组，正文按需展开。
class AnnouncementsPage extends StatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {
  final AnnouncementRepository _repository = AnnouncementRepository();
  final Set<String> _expandedIds = <String>{};

  List<Announcement> _items = const <Announcement>[];
  bool _isLoading = true;

  static const Duration _expandDuration = Duration(milliseconds: 250);
  static const double _tinyGap = 6;
  static const double _smallGap = 8;
  static const double _mediumGap = 12;
  static const double _rowVerticalPadding = 10;
  static const double _sectionIconSize = 18;
  static const double _expandIconSize = 20;
  static const double _emptyIconSize = 56;
  static const double _emptyVerticalPadding = 96;
  static const double _loadingOffsetRatio = 0.3;
  static const int _summaryMaxLines = 2;
  static const int _datePartWidth = 2;
  static const String _dateSeparator = '-';

  static const Map<String, IconData> _categoryIcons = <String, IconData>{
    '更新': Icons.system_update_outlined,
    '活动': Icons.local_offer_outlined,
    '安全提示': Icons.shield_outlined,
  };
  static const IconData _fallbackCategoryIcon = Icons.label_outlined;

  @override
  void initState() {
    super.initState();
    announcementRevision.addListener(_onRevisionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    announcementRevision.removeListener(_onRevisionChanged);
    super.dispose();
  }

  /// 仓库在其他地方发现新公告时自动刷新；自身加载中的通知直接忽略，避免循环。
  void _onRevisionChanged() {
    if (!mounted || _isLoading) return;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    final items = await _repository.load();
    if (!mounted) return;
    setState(() {
      _items = items;
      _isLoading = false;
    });
  }

  void _toggleExpanded(String id) {
    setState(() {
      if (!_expandedIds.remove(id)) _expandedIds.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('公告'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新公告',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppStyles.pagePadding),
          children: _buildBody(context),
        ),
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context) {
    if (_isLoading && _items.isEmpty) {
      return [
        SizedBox(height: MediaQuery.sizeOf(context).height * _loadingOffsetRatio),
        const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: AppStyles.itemGap),
              Text('正在获取最新公告…'),
            ],
          ),
        ),
      ];
    }
    if (_items.isEmpty) return <Widget>[_buildEmptyState(context)];

    final children = <Widget>[];
    if (_repository.isOfflineSnapshot) {
      children.add(_buildOfflineBanner(context));
      children.add(const SizedBox(height: AppStyles.itemGap));
    }

    final important = _items.where((item) => item.important).toList();
    if (important.isNotEmpty) {
      children.add(_buildSectionTitle(context, '重要公告', Icons.push_pin));
      children.add(const SizedBox(height: AppStyles.itemGap));
      for (final item in important) {
        children.add(_buildPinnedCard(context, item));
        children.add(const SizedBox(height: AppStyles.itemGap));
      }
      children.add(const SizedBox(height: AppStyles.itemGap));
    }

    final groups = <String, List<Announcement>>{};
    for (final item in _items) {
      if (item.important) continue;
      groups.putIfAbsent(item.category, () => <Announcement>[]).add(item);
    }
    if (groups.isEmpty) return children;

    children.add(_buildSectionTitle(context, '全部公告', Icons.list_alt));
    children.add(const SizedBox(height: AppStyles.itemGap));
    for (final entry in groups.entries) {
      children.add(_buildCategoryGroup(context, entry.key, entry.value));
      children.add(const SizedBox(height: AppStyles.itemGap));
    }
    return children;
  }

  Widget _buildSectionTitle(BuildContext context, String text, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: _sectionIconSize, color: scheme.primary),
        const SizedBox(width: _smallGap),
        Text(
          text,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildOfflineBanner(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppStyles.itemGap),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: AppStyles.cardBorderRadius,
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined,
              size: _sectionIconSize, color: scheme.onSurfaceVariant),
          const SizedBox(width: _smallGap),
          Expanded(
            child: Text(
              '当前展示本地公告，联网后会自动更新',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _emptyVerticalPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.campaign_outlined,
                size: _emptyIconSize, color: scheme.onSurfaceVariant),
            const SizedBox(height: AppStyles.itemGap),
            Text('暂时没有公告', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: _tinyGap),
            Text(
              '有新消息时会第一时间在这里显示',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppStyles.itemGap),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: _expandIconSize),
              label: const Text('重新加载'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPinnedCard(BuildContext context, Announcement item) {
    final scheme = Theme.of(context).colorScheme;
    final expanded = _expandedIds.contains(item.id);
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.push_pin,
                    size: _sectionIconSize, color: scheme.onPrimaryContainer),
                const SizedBox(width: _smallGap),
                Text(
                  '重要 · ${item.category}',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: _smallGap),
            InkWell(
              borderRadius: AppStyles.cardBorderRadius,
              onTap: () => _toggleExpanded(item.id),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: _tinyGap),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                      color: scheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                          ),
                          const SizedBox(height: _tinyGap),
                          Text(
                            _formatDate(item.publishedAt),
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: scheme.onPrimaryContainer),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      size: _expandIconSize,
                      color: scheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
            ),
            _buildExpandableBody(context, item, expanded),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryGroup(
    BuildContext context,
    String category,
    List<Announcement> items,
  ) {
    return Card(
      child: ExpansionTile(
        leading: Icon(_categoryIcons[category] ?? _fallbackCategoryIcon),
        title: Text('$category · ${items.length}'),
        childrenPadding: const EdgeInsets.fromLTRB(
          AppStyles.cardPadding,
          0,
          AppStyles.cardPadding,
          AppStyles.itemGap,
        ),
        children: [
          for (final item in items) ...[
            _buildAnnouncementRow(context, item),
            const SizedBox(height: _mediumGap),
          ],
        ],
      ),
    );
  }

  Widget _buildAnnouncementRow(BuildContext context, Announcement item) {
    final scheme = Theme.of(context).colorScheme;
    final expanded = _expandedIds.contains(item.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: AppStyles.cardBorderRadius,
          onTap: () => _toggleExpanded(item.id),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(vertical: _rowVerticalPadding),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: _tinyGap),
                      _buildMetaLine(context, item, onColoredCard: false),
                      const SizedBox(height: _tinyGap),
                      Text(
                        item.summary,
                        maxLines: _summaryMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: _expandIconSize,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        _buildExpandableBody(context, item, expanded),
      ],
    );
  }

  Widget _buildMetaLine(
    BuildContext context,
    Announcement item, {
    required bool onColoredCard,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textColor =
        onColoredCard ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    final chipBackground =
        onColoredCard ? scheme.primary : scheme.surfaceContainerHighest;
    final chipTextColor = onColoredCard ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: _smallGap,
            vertical: _tinyGap / 2,
          ),
          decoration: BoxDecoration(
            color: chipBackground,
            borderRadius: BorderRadius.circular(_tinyGap),
          ),
          child: Text(
            item.category,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: chipTextColor),
          ),
        ),
        const SizedBox(width: _smallGap),
        Text(
          _formatDate(item.publishedAt),
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: textColor),
        ),
      ],
    );
  }

  Widget _buildExpandableBody(
    BuildContext context,
    Announcement item,
    bool expanded,
  ) {
    return AnimatedSize(
      duration: _expandDuration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: expanded
          ? Padding(
              padding: const EdgeInsets.only(top: _mediumGap),
              child: _MarkdownBody(markdown: item.markdown),
            )
          : const SizedBox.shrink(),
    );
  }

  static String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(_datePartWidth, '0');
    final day = date.day.toString().padLeft(_datePartWidth, '0');
    return '${date.year}$_dateSeparator$month$_dateSeparator$day';
  }
}

/// 轻量 Markdown 渲染器：只处理公告用到的块级与行内语法，不引入新依赖。
class _MarkdownBody extends StatelessWidget {
  const _MarkdownBody({required this.markdown});

  final String markdown;

  static const String _heading2Prefix = '## ';
  static const String _heading3Prefix = '### ';
  static const String _listPrefix = '- ';
  static const String _bullet = '•';
  static const String _codeFontFamily = 'monospace';
  static const double _blockSpacing = AppStyles.itemGap;
  static const double _bulletIndent = 18;
  static const double _listItemGap = 6;
  static const int _boldDelimiterLength = 2;
  static const int _codeDelimiterLength = 1;

  static final RegExp _inlinePattern = RegExp(r'\*\*(.+?)\*\*|`[^`]+`');

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(context, markdown);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
  }

  List<Widget> _parseBlocks(BuildContext context, String source) {
    final rawBlocks = <Widget>[];
    final paragraph = <String>[];
    final listItems = <String>[];

    void flushParagraph() {
      if (paragraph.isEmpty) return;
      rawBlocks.add(_buildParagraph(context, paragraph.join(' ')));
      paragraph.clear();
    }

    void flushList() {
      if (listItems.isEmpty) return;
      rawBlocks.add(_buildList(context, listItems));
      listItems.clear();
    }

    for (final rawLine in source.replaceAll('\r\n', '\n').split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushParagraph();
        flushList();
        continue;
      }
      if (line.startsWith(_heading3Prefix)) {
        flushParagraph();
        flushList();
        rawBlocks.add(_buildHeading(context, line.substring(_heading3Prefix.length), 3));
        continue;
      }
      if (line.startsWith(_heading2Prefix)) {
        flushParagraph();
        flushList();
        rawBlocks.add(_buildHeading(context, line.substring(_heading2Prefix.length), 2));
        continue;
      }
      if (line.startsWith(_listPrefix)) {
        flushParagraph();
        listItems.add(line.substring(_listPrefix.length));
        continue;
      }
      flushList();
      paragraph.add(line);
    }
    flushParagraph();
    flushList();

    final spaced = <Widget>[];
    for (final block in rawBlocks) {
      if (spaced.isNotEmpty) {
        spaced.add(const SizedBox(height: _blockSpacing));
      }
      spaced.add(block);
    }
    return spaced;
  }

  Widget _buildHeading(BuildContext context, String text, int level) {
    final base = level == 2
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.titleSmall;
    final style = base?.copyWith(fontWeight: FontWeight.w700);
    return RichText(
      text: TextSpan(
        style: style,
        children: _buildInlineSpans(context, text, style),
      ),
    );
  }

  Widget _buildParagraph(BuildContext context, String text) {
    final base = DefaultTextStyle.of(context).style;
    return RichText(
      text: TextSpan(style: base, children: _buildInlineSpans(context, text, base)),
    );
  }

  Widget _buildList(BuildContext context, List<String> items) {
    final base = DefaultTextStyle.of(context).style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: _listItemGap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: _bulletIndent, child: Text(_bullet, style: base)),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: base,
                      children: _buildInlineSpans(context, item, base),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 行内解析：`**加粗**` 与 `` `行内代码` ``，其余按原文输出。
  List<InlineSpan> _buildInlineSpans(
    BuildContext context,
    String text,
    TextStyle? base,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inlinePattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(
              _boldDelimiterLength,
              token.length - _boldDelimiterLength,
            ),
            style: base?.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: token.substring(
              _codeDelimiterLength,
              token.length - _codeDelimiterLength,
            ),
            style: base?.copyWith(
              fontFamily: _codeFontFamily,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
        );
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }
}
