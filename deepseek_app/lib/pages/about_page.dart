// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/github_api.dart';
import '../core/app_colors.dart';
import '../core/provenance.dart';
import '../core/service_locator.dart';
import '../widgets/skeleton.dart';

/// 关于页：项目地址、仓库统计、贡献者、协议与维护状态。
///
/// 这里同时是本项目的署名页。AGPL-3.0 要求分发时保留版权声明，
/// 所以关于页的信息不能删，只能改仓库地址那一处（[Provenance.repository]）。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  ProjectStats? _stats;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = gitHubApi.cached;
    if (cached != null) {
      _stats = cached;
      _isLoading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    if (!force && _stats != null) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final stats = await gitHubApi.fetch(force: force);
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _isLoading = false;
      });
    } on GitHubApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (ok) return;
    } catch (_) {
      // 落到下面的兜底：复制链接，至少不让人白点。
    }
    if (!mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('没找到可用的浏览器，链接已复制'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _copy(String text, String tip) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tip), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('关于'),
        actions: [
          IconButton(
            onPressed: () => _load(force: true),
            icon: const Icon(Icons.refresh),
            tooltip: '刷新仓库信息',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppStyles.pagePadding),
          children: [
            _buildHeader(context),
            const SizedBox(height: AppStyles.sectionGap),
            _buildRepoCard(context),
            const SizedBox(height: AppStyles.itemGap),
            _buildContributorsCard(context),
            const SizedBox(height: AppStyles.itemGap),
            _buildMaintainerCard(context),
            const SizedBox(height: AppStyles.itemGap),
            _buildLicenseCard(context),
            const SizedBox(height: AppStyles.itemGap),
            Center(
              child: Text(
                Provenance.stamp,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: AppColors.balanceCard,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: const Text(
            'DS',
            style: TextStyle(
              color: AppColors.onDark,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Provenance.appName,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'v${Provenance.appVersion} · ${Provenance.licenseId}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRepoCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stats = _stats;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('项目地址'),
            subtitle: Text(
              Provenance.repository.replaceFirst('https://', ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _copy(Provenance.repository, '仓库地址已复制'),
                  icon: const Icon(Icons.copy, size: 20),
                  tooltip: '复制地址',
                ),
                IconButton(
                  onPressed: () => _open(Provenance.repository),
                  icon: const Icon(Icons.open_in_new, size: 20),
                  tooltip: '在浏览器打开',
                ),
              ],
            ),
            onTap: () => _open(Provenance.repository),
          ),
          if (stats != null) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                children: [
                  _statCell(context, 'Star', stats.stars),
                  _statCell(context, 'Fork', stats.forks),
                  _statCell(context, 'Issue', stats.openIssues),
                  _statCell(context, '贡献者', stats.contributors.length),
                ],
              ),
            ),
          ] else if (_isLoading) ...[
            const Divider(height: 1),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
              child: Row(
                children: [
                  Expanded(child: ShimmerBlock(height: 32, radius: 8)),
                  SizedBox(width: 12),
                  Expanded(child: ShimmerBlock(height: 32, radius: 8)),
                  SizedBox(width: 12),
                  Expanded(child: ShimmerBlock(height: 32, radius: 8)),
                  SizedBox(width: 12),
                  Expanded(child: ShimmerBlock(height: 32, radius: 8)),
                ],
              ),
            ),
          ],
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  icon: Icons.download_outlined,
                  label: '下载最新版',
                  onTap: () => _open(Provenance.releasesUrl),
                ),
                _actionChip(
                  context,
                  icon: Icons.bug_report_outlined,
                  label: '问题反馈',
                  onTap: () => _open('${Provenance.repository}/issues'),
                ),
                _actionChip(
                  context,
                  icon: Icons.description_outlined,
                  label: '许可证全文',
                  onTap: () => _open(Provenance.licenseRepoUrl),
                ),
                _actionChip(
                  context,
                  icon: Icons.people_outline,
                  label: '贡献指南',
                  onTap: () => _open(
                      '${Provenance.repository}/blob/main/CONTRIBUTING.md'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCell(BuildContext context, String label, int value) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value >= 1000 ? '${(value / 1000).toStringAsFixed(1)}k' : '$value',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _actionChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      onPressed: onTap,
    );
  }

  Widget _buildContributorsCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stats = _stats;
    final contributors = stats?.contributors ?? const <Contributor>[];

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.groups_outlined, size: 20),
                const SizedBox(width: 8),
                Text(
                  '贡献者',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                if (stats != null)
                  Text(
                    '共 ${contributors.length} 人',
                    style:
                        TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoading && stats == null)
              _buildContributorSkeleton()
            else if (_error != null)
              _buildContributorError(context)
            else if (contributors.isEmpty)
              Text(
                '还没有贡献者记录。第一个提交 PR 的人可能就是你。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 14,
                children: [
                  // 头像墙最多铺两行，再多就去仓库看，避免关于页被刷成相册。
                  for (final c in contributors.take(18))
                    _contributorTile(context, c),
                  if (contributors.length > 18)
                    _moreContributorsTile(context, contributors.length - 18),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContributorSkeleton() {
    return Wrap(
      spacing: 8,
      runSpacing: 14,
      children: List.generate(
        6,
        (_) => const SizedBox(
          width: 68,
          child: Column(
            children: [
              ShimmerBlock(width: 48, height: 48, radius: 24),
              SizedBox(height: 8),
              ShimmerBlock(width: 52, height: 10, radius: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContributorError(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _load(force: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重试'),
          ),
        ),
      ],
    );
  }

  Widget _contributorTile(BuildContext context, Contributor contributor) {
    return SizedBox(
      width: 68,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _open(contributor.htmlUrl),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            children: [
              _avatar(context, contributor),
              const SizedBox(height: 6),
              Text(
                contributor.login,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
              Text(
                '${contributor.contributions} 次提交',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 超过两行时收口，点进去看完整名单。
  Widget _moreContributorsTile(BuildContext context, int rest) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 68,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _open('${Provenance.repository}/graphs/contributors'),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
              alignment: Alignment.center,
              child: Text(
                '+$rest',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '查看全部',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatar(BuildContext context, Contributor contributor) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: 48,
      height: 48,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Text(
        contributor.login.isEmpty ? '?' : contributor.login[0].toUpperCase(),
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    return ClipOval(
      child: contributor.avatarUrl.isEmpty
          ? placeholder
          : Image.network(
              contributor.avatarUrl,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : placeholder,
            ),
    );
  }

  Widget _buildMaintainerCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.handshake_outlined,
                    size: 20, color: scheme.onSurface),
                const SizedBox(width: 8),
                Text('维护状态', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '个人项目，偶尔更新。官方改版时跟一下接口，平时修修 bug、'
              '顺手补点小功能，没有固定节奏，也不接定制需求。',
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '想改界面、加功能、修自己遇到的问题，欢迎提 Issue 或 PR，'
              '合并后贡献者会出现在上面的列表里。已发布的版本都会留在 Releases。',
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _open('${Provenance.repository}/pulls'),
                  icon: const Icon(Icons.merge_type, size: 18),
                  label: const Text('提交 PR'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => _copy(Provenance.repository, '仓库地址已复制'),
                  child: const Text('复制仓库地址'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLicenseCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.gavel_outlined, size: 20),
                const SizedBox(width: 8),
                Text('开源协议', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              Provenance.notice,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '© 2026 ${Provenance.owner} · ${Provenance.licenseName}',
              style: TextStyle(fontSize: 12, color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}
