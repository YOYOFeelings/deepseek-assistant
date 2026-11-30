// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/refresh_notifier.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/date_range_dialog.dart';
import '../widgets/md3_select.dart';
import '../widgets/skeleton.dart';

/// 概览页：余额、仿官方用量趋势。
///
/// 骨架屏与真实内容共用同一套 build 结构，只替换内容不替换布局，
/// 数据到达时卡片尺寸和间距完全一致，不会整页跳位。
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  /// 「全部 Key」在下拉里的值。showMenu 用 null 表示未选择，所以不能用 null 占位。
  static const String _allKeys = '__all__';

  Balance? _balance;
  UserProfile? _profile;
  UsageSnapshot _usage = UsageSnapshot.empty;
  List<ApiKeyInfo> _apiKeys = [];
  UsageRange _range = const UsageRange(UsagePreset.last7);
  String _selectedKey = _allKeys;
  bool _isLoading = true;
  bool _usageLoading = false;
  bool _isRefreshing = false;
  String? _errorMessage;
  String? _cacheNotice;

  /// 用量区独立的错误：余额和用量互不牵连，时间范围没拉到数据时只提示这一块。
  String? _usageError;

  @override
  void initState() {
    super.initState();
    // 有缓存先显示缓存，再后台静默刷新，不闪骨架。
    // 取用户上次看的范围，范围一致时缓存才有意义。
    final cached = dataCache.overview;
    if (cached != null) {
      _range = cached.period;
      _balance = cached.balance;
      _profile = cached.profile;
      _usage = UsageSnapshot(groups: cached.usageGroups, models: cached.models);
      _isLoading = false;
    }
    _apiKeys = dataCache.apiKeys ?? const [];
    _loadData(silent: cached != null);

    // 支付成功后充值页会广播，这里静默重拉余额与用量。
    dataRefreshNotifier.addListener(_onDataChanged);
  }

  void _onDataChanged() {
    if (mounted) _loadData(silent: true);
  }

  @override
  void dispose() {
    dataRefreshNotifier.removeListener(_onDataChanged);
    super.dispose();
  }

  /// 返回是否成功：切换时间范围失败时要靠它回滚标签，避免范围和数字对不上。
  Future<bool> _loadData({bool silent = false}) async {
    // Key 列表顺带刷新，新建的 Key 回到概览就能在下拉里看到。
    _loadApiKeys();
    if (silent) {
      setState(() => _isRefreshing = true);
    } else {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final results = await Future.wait([
        deepSeekApi.fetchBalance(),
        deepSeekApi.fetchCurrentUser(),
        deepSeekApi.fetchUsageByKey(
          range: _range,
          trackingId: _trackingIdFor(_selectedKey),
        ),
      ]);
      if (!mounted) return false;
      final balance = results[0] as Balance;
      final profile = results[1] as UserProfile;
      final usage = results[2] as UsageSnapshot;
      setState(() {
        _balance = balance;
        _profile = profile;
        _usage = usage;
        // 换范围后原来选中的 Key 可能已经不在列表里，回到「全部」。
        if (_selectedKey != _allKeys && !_keyExists(_selectedKey)) {
          _selectedKey = _allKeys;
        }
        _errorMessage = null;
        _cacheNotice = null;
        _usageError = null;
      });
      await dataCache.saveOverview(
        balance,
        profile,
        usage.groups,
        _range,
        models: usage.models,
      );
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      if (silent && _balance != null) {
        setState(() => _cacheNotice = '刷新失败，当前显示缓存数据：${e.message}');
      } else {
        setState(() => _errorMessage = e.message);
      }
      return false;
    } catch (e) {
      if (!mounted) return false;
      if (silent && _balance != null) {
        setState(() => _cacheNotice = '刷新失败，当前显示缓存数据');
      } else {
        setState(() => _errorMessage = '加载失败：$e');
      }
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
          _usageLoading = false;
        });
      }
    }
  }

  /// Key 列表单独拉，失败了也不影响余额和用量的展示。
  Future<void> _loadApiKeys() async {
    try {
      final keys = await deepSeekApi.fetchApiKeys();
      if (!mounted) return;
      setState(() => _apiKeys = keys);
      await dataCache.saveApiKeys(keys);
    } on ApiException {
      // 下拉退回用量里出现过的 Key，不影响主流程。
    }
  }

  /// 只重载用量区：切时间或切 Key 时余额卡不动，页面不会整块塌下去。
  Future<bool> _loadUsage() async {
    if (_balance == null) return _loadData();
    setState(() {
      _usageLoading = true;
      _cacheNotice = null;
      _usageError = null;
    });
    try {
      final snapshot = await deepSeekApi.fetchUsageByKey(
        range: _range,
        trackingId: _trackingIdFor(_selectedKey),
      );
      if (!mounted) return false;
      setState(() {
        _usage = snapshot;
        _usageLoading = false;
        _usageError = null;
      });
      final balance = _balance;
      final profile = _profile;
      if (balance != null && profile != null) {
        await dataCache.saveOverview(
          balance,
          profile,
          snapshot.groups,
          _range,
          models: snapshot.models,
        );
      }
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _usageLoading = false;
        _usage = UsageSnapshot.empty;
        _usageError = e.message;
      });
      appLog.warn('Usage', '用量加载失败（${_range.label}）：${e.message}');
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _usageLoading = false;
        _usage = UsageSnapshot.empty;
        _usageError = '加载失败：$e';
      });
      appLog.error('Usage', '用量加载异常（${_range.label}）', e);
      return false;
    }
  }

  /// 切换时间范围。
  ///
  /// 失败时**不再回滚选项**：以前一失败就把下拉退回上一个值（往往是「本月」），
  /// 看起来像「选完日期自己变回去了」。现在保留用户选的范围，把失败原因和
  /// 重试入口放在用量区里。
  Future<void> _applyRange(UsageRange range) async {
    if (_sameRange(range, _range)) return;
    setState(() => _range = range);
    await _loadUsage();
  }

  bool _sameRange(UsageRange a, UsageRange b) {
    if (a.preset != b.preset) return false;
    if (!a.isCustom) return true;
    return a.customStart == b.customStart && a.customEnd == b.customEnd;
  }

  /// 自定义范围：弹一个紧凑的日期卡片，起止都由用户自己点。
  /// 系统自带的区间选择器在手机上会铺满整屏，这里刻意不用它。
  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _range.isCustom
        ? DateTimeRange(
            start:
                _range.customStart ?? today.subtract(const Duration(days: 6)),
            end: _range.customEnd ?? today,
          )
        // 没选过自定义时，默认给「上月 1 日 → 今天」：跨月区间是最常见的一档。
        : DateTimeRange(
            start: DateTime(today.year, today.month - 1, 1),
            end: today,
          );

    final picked = await DateRangeDialog.show(
      context,
      initial: initial,
      maxDate: today,
    );
    if (picked == null || !mounted) return;
    await _applyRange(UsageRange.custom(picked.start, picked.end));
  }

  Future<void> _changeKey(String key) async {
    if (key == _selectedKey) return;
    final previous = _selectedKey;
    setState(() => _selectedKey = key);
    final ok = await _loadUsage();
    if (!mounted || ok) return;
    setState(() => _selectedKey = previous);
  }

  /// 下拉里的 Key 值：优先用 tracking_id，没有就退回名字，和用量 series 的归并口径一致。
  String _keyValue(ApiKeyInfo key) =>
      key.trackingId.isNotEmpty ? key.trackingId : 'name:${key.name}';

  String _keyId(KeyUsageGroup group) {
    if (group.trackingId.isNotEmpty) return group.trackingId;
    if (group.keyName.isNotEmpty) return 'name:${group.keyName}';
    return 'untracked';
  }

  String? _trackingIdFor(String key) {
    if (key == _allKeys || key.startsWith('name:') || key == 'untracked') {
      return null;
    }
    return key;
  }

  bool _keyExists(String key) {
    if (key == 'untracked') return _usage.groups.any((g) => _keyId(g) == key);
    if (_apiKeys.any((k) => _keyValue(k) == key)) return true;
    return _usage.groups.any((g) => _keyId(g) == key);
  }

  List<KeyUsageGroup> get _visibleGroups => _selectedKey == _allKeys
      ? _usage.groups
      : _usage.groups.where((g) => _keyId(g) == _selectedKey).toList();

  List<Md3SelectItem<String>> _keyItems() {
    final items = <Md3SelectItem<String>>[
      const Md3SelectItem(value: _allKeys, label: '全部 Key'),
    ];
    final seen = <String>{_allKeys};
    for (final key in _apiKeys) {
      final value = _keyValue(key);
      if (!seen.add(value)) continue;
      items.add(Md3SelectItem(
        value: value,
        label: key.name.isEmpty ? '未命名 Key' : key.name,
      ));
    }
    // 接口返回了、但 Key 列表里没有的（已删除或旧 Key），补在下拉末尾，
    // 否则这些 Key 的用量在页面上看得到、却选不中。
    for (final group in _usage.groups) {
      final value = _keyId(group);
      if (!seen.add(value)) continue;
      items.add(Md3SelectItem(
        value: value,
        label: group.keyName.isEmpty ? '未命名 Key' : group.keyName,
      ));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final skeleton = _isLoading;
    if (_errorMessage != null && !skeleton) return _buildErrorView(context);

    // 骨架与真实共用一个 Balance，骨架分支不会读取它的值。
    final balance = _balance ??
        const Balance(total: 0, granted: 0, toppedUp: 0, consumed: 0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('概览'),
        actions: [
          if (skeleton || _isRefreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: M3Progress(size: 20, strokeWidth: 2.5),
            )
          else
            IconButton(
              onPressed: () => _loadData(silent: true),
              icon: const Icon(Icons.refresh),
              tooltip: '刷新',
            ),
        ],
      ),
      body: RefreshIndicator(
          onRefresh: () => _loadData(silent: true),
          child: ListView(
            padding: const EdgeInsets.all(AppStyles.pagePadding),
            children: [
              if (_cacheNotice != null && !skeleton)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
                  child: Text(_cacheNotice!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      )),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBalanceCard(balance, skeleton),
                  const SizedBox(height: AppStyles.itemGap),
                  Row(children: [
                    Expanded(
                        child: _buildStatCard(
                      label: '赠送额度',
                      value: balance.granted,
                      icon: Icons.card_giftcard_outlined,
                      color: AppColors.granted,
                      skeleton: skeleton,
                    )),
                    const SizedBox(width: AppStyles.itemGap),
                    Expanded(
                        child: _buildStatCard(
                      label: '累计消费',
                      value: balance.consumed,
                      icon: Icons.trending_up,
                      color: AppColors.consumed,
                      skeleton: skeleton,
                    )),
                  ]),
                ],
              ),
              const SizedBox(height: AppStyles.sectionGap),
              _buildUsageSection(context, skeleton),
            ],
          ),
        ),
    );
  }

  Widget _buildErrorView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('概览')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.cloud_off, size: 56, color: colorScheme.error),
            const SizedBox(height: 16),
            Text('加载真实数据失败', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(_errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _loadData(),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildBalanceCard(Balance balance, bool skeleton) {
    if (skeleton) {
      return Card(
        color: AppColors.balanceCard,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBlock(width: 72, height: 20, color: Colors.white24),
                SizedBox(height: 8),
                ShimmerBlock(
                    width: 176, height: 48, radius: 10, color: Colors.white24),
                SizedBox(height: 6),
                Row(children: [
                  ShimmerBlock(
                      width: 14, height: 17, radius: 7, color: Colors.white24),
                  SizedBox(width: 4),
                  ShimmerBlock(width: 200, height: 17, color: Colors.white24),
                ]),
              ]),
        ),
      );
    }
    return Card(
      color: AppColors.balanceCard,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('可用余额',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('¥${balance.total.toStringAsFixed(2)}',
                  style: const TextStyle(
                      color: AppColors.onDark,
                      fontSize: 40,
                      fontWeight: FontWeight.bold)),
              const Spacer(),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('CNY',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Row(children: [
            Icon(Icons.cloud_done, size: 14, color: Colors.white70),
            SizedBox(width: 4),
            Text('实时数据 · 来自你的 DeepSeek 账户',
                style: TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ]),
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required double value,
    required IconData icon,
    required Color color,
    required bool skeleton,
  }) {
    final scheme = Theme.of(context).colorScheme;
    if (skeleton) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBlock(width: 92, height: 22),
                SizedBox(height: 10),
                ShimmerBlock(width: 96, height: 27),
              ]),
        ),
      );
    }
    // 卡片用最亮的表面色 + 一圈细描边，靠边界而不是靠灰底分层；
    // 数字用正文色，避免整张卡从底到字都在浅灰里糊成一片。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? Color.lerp(color, Colors.white, 0.45)! : color;
    // 浅色用纯白提亮，深色用高一档的容器色，卡片都能从背景里浮出来。
    final cardColor =
        isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
    return Card(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: AppStyles.cardBorderRadius,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: accent),
            ),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 13,
                )),
          ]),
          const SizedBox(height: 12),
          Text('¥${value.toStringAsFixed(2)}',
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              )),
        ]),
      ),
    );
  }

  Widget _buildUsageSection(BuildContext context, bool skeleton) {
    final theme = Theme.of(context);
    final loading = skeleton || _usageLoading;
    final groups = _visibleGroups;
    final totalCost = groups.fold<double>(0, (s, g) => s + g.totalCost);
    final totalRequests = groups.fold<int>(0, (s, g) => s + g.totalRequests);
    final totalTokens = groups.fold<int>(0, (s, g) => s + g.totalTokens);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('用量信息', style: theme.textTheme.titleMedium),
            if (_isRefreshing && !skeleton)
              const M3Progress(size: 16, strokeWidth: 2),
          ],
        ),
        const SizedBox(height: AppStyles.itemGap),
        // 两个筛选器：时间范围（含自定义）+ 单个 Key。默认全部 / 近 7 天。
        Row(
          children: [
            Expanded(
              child: Md3Select<UsagePreset>(
                label: '时间范围',
                value: _range.preset,
                valueLabel: _range.label,
                items: [
                  for (final preset in UsagePreset.values)
                    Md3SelectItem(
                      value: preset,
                      label: preset == UsagePreset.custom
                          ? '自定义日期…'
                          : preset.label,
                    ),
                ],
                onChanged: (preset) {
                  if (preset == UsagePreset.custom) {
                    _pickCustomRange();
                  } else {
                    _applyRange(UsageRange(preset));
                  }
                },
                // 已经选了自定义时再点一次，重新打开日期区间选择。
                onSameValue: _range.isCustom ? _pickCustomRange : null,
              ),
            ),
            const SizedBox(width: AppStyles.itemGap),
            Expanded(
              child: Md3Select<String>(
                label: '查看 Key',
                value: _selectedKey,
                items: _keyItems(),
                onChanged: _changeKey,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppStyles.itemGap),
        if (_usageError != null && !loading) ...[
          _buildUsageErrorCard(context),
          const SizedBox(height: AppStyles.itemGap),
        ],
        if (!loading && groups.isNotEmpty) _buildModelLine(context, groups),
        Row(children: [
          Expanded(
              child: loading
                  ? _skeletonMetricCard()
                  : _buildMetricCard(
                      '消费金额', totalCost, (v) => '¥${v.toStringAsFixed(2)}')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(
              child: loading
                  ? _skeletonMetricCard()
                  : _buildMetricCard('API 请求次数', totalRequests.toDouble(),
                      (v) => '${v.round()} 次')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(
              child: loading
                  ? _skeletonMetricCard()
                  : _buildMetricCard('Tokens', totalTokens.toDouble(),
                      (v) => _formatCompact(v.round()))),
        ]),
        const SizedBox(height: AppStyles.sectionGap),
        if (loading) ...[
          _skeletonChartCard(),
          const SizedBox(height: AppStyles.itemGap),
          _skeletonKeyBlock(),
        ] else if (groups.isEmpty && _usageError == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppStyles.cardPadding),
              child: Text(
                _selectedKey == _allKeys
                    ? '${_range.label}没有用量数据'
                    : '这个 Key 在${_range.label}没有用量',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else ...[
          _buildBarChartCard(
              '消费金额 (CNY)',
              '¥${totalCost.toStringAsFixed(2)}',
              _series(groups, (p) => p.cost),
              Icons.attach_money,
              (v) => '¥${v.toStringAsFixed(2)}'),
          const SizedBox(height: AppStyles.itemGap),
          ...groups.map((group) => Padding(
                padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
                child: _buildKeyBlock(group),
              )),
          _buildVoiceCard(groups),
          const SizedBox(height: AppStyles.itemGap),
          _buildBarChartCard(
              'Tokens',
              _formatCompact(totalTokens),
              _series(groups, (p) => p.tokens.toDouble()),
              Icons.data_usage,
              (v) => _formatCompact(v.round())),
        ],
      ],
    );
  }

  /// 本次查询覆盖到的模型。接口有时只给「Key + 单个模型」的 series，
  /// 这里把全局 models 也并进来，flash 和 pro 都会出现，不会只剩一个。
  /// 用量区错误条：保留用户选的时间范围，只把这一块的重试入口摆出来。
  Widget _buildUsageErrorCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          Icon(Icons.error_outline, size: 18, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '这个范围没拉到用量：$_usageError',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: _loadUsage,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('重试', style: TextStyle(fontSize: 12.5)),
          ),
        ]),
      ),
    );
  }

  Widget _buildModelLine(BuildContext context, List<KeyUsageGroup> groups) {
    final models = <String>[];
    for (final model in _usage.models) {
      if (model.isNotEmpty && !models.contains(model)) models.add(model);
    }
    for (final group in groups) {
      for (final model in group.models) {
        if (model.isNotEmpty && !models.contains(model)) models.add(model);
      }
    }
    if (models.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.memory, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '模型 ${models.join(' · ')}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  /// 与真实汇总卡一致：Card + Padding(14) 的两行结构。
  Widget _skeletonMetricCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBlock(width: 56, height: 15),
                SizedBox(height: 6),
                ShimmerBlock(width: 68, height: 22),
              ]),
        ),
      );

  Widget _skeletonChartCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBlock(width: 152, height: 20),
                SizedBox(height: 12),
                ShimmerBlock(height: 140, radius: 8),
                SizedBox(height: 4),
                ShimmerBlock(width: 96, height: 10),
              ]),
        ),
      );

  Widget _skeletonKeyBlock() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBlock(width: 132, height: 20),
                SizedBox(height: 12),
                ShimmerBlock(height: 120, radius: 8),
              ]),
        ),
      );

  Widget _buildMetricCard(
    String label,
    double value,
    String Function(double) format,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.granted)),
          const SizedBox(height: 6),
          // 数字滚动到位，切范围时不会突然换一个值。
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: value),
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeOutCubic,
            builder: (context, animated, _) => Text(
              format(animated),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ]),
      ),
    );
  }

  /// ASR / TTS 用量。
  ///
  /// 只有账号真的调用了语音类模型才有数据；没有就明说，不拿假数字凑一张图。
  Widget _buildVoiceCard(List<KeyUsageGroup> groups) {
    final asr = <ModelUsage>[];
    final tts = <ModelUsage>[];
    for (final group in groups) {
      for (final model in group.modelTotals) {
        if (model.isAsr) {
          asr.add(model);
        } else if (model.isTts) {
          tts.add(model);
        }
      }
    }
    ModelUsage merge(List<ModelUsage> list) => ModelUsage(
          model: list.isEmpty ? '' : list.first.model,
          tokens: list.fold(0, (sum, m) => sum + m.tokens),
          requests: list.fold(0, (sum, m) => sum + m.requests),
          cost: list.fold(0.0, (sum, m) => sum + m.cost),
        );

    final asrTotal = merge(asr);
    final ttsTotal = merge(tts);
    final scheme = Theme.of(context).colorScheme;
    final peak = [asrTotal.tokens, ttsTotal.tokens]
        .fold<int>(0, (a, b) => a > b ? a : b);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.graphic_eq,
                size: 16, color: AppColors.chartPrimary),
            const SizedBox(width: 6),
            const Text('ASR / TTS 用量',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            Text(
              _range.label,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ]),
          const SizedBox(height: 12),
          if (peak == 0)
            Text(
              '当前范围没有语音模型调用。账号用到 ASR 或 TTS 模型时，'
              '这里会分别显示各自的 Tokens、请求次数与费用。',
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            )
          else ...[
            _voiceRow('ASR · 语音识别', asrTotal, peak, const Color(0xFF2E7D32)),
            const SizedBox(height: 10),
            _voiceRow('TTS · 语音合成', ttsTotal, peak, const Color(0xFFEF6C00)),
            const SizedBox(height: 8),
            Text(
              '按模型名里的 asr / tts / speech 关键词归类',
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _voiceRow(String label, ModelUsage usage, int peak, Color color) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = peak <= 0 ? 0.0 : (usage.tokens / peak).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
                child: Text(label, style: const TextStyle(fontSize: 12.5))),
            Text(
              '${_formatCompact(usage.tokens)} tokens',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: ratio),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: scheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${usage.requests} 次请求 · ¥${usage.cost.toStringAsFixed(2)}',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  /// 按当前范围取序列：单日铺 24 个小时槽，其余按自然日累加。
  List<double> _series(
    List<KeyUsageGroup> groups,
    double Function(KeyUsagePoint) pick,
  ) {
    if (_range.isHourly) {
      final slots = List<double>.filled(24, 0);
      for (final group in groups) {
        for (final point in group.points) {
          if (point.hour >= 0 && point.hour < 24)
            slots[point.hour] += pick(point);
        }
      }
      return slots;
    }

    final days = _dayKeys();
    final index = <String, int>{
      for (var i = 0; i < days.length; i++) days[i]: i,
    };
    final values = List<double>.filled(days.length, 0);
    for (final group in groups) {
      for (final point in group.points) {
        final slot = index[point.date];
        if (slot != null) values[slot] += pick(point);
      }
    }
    return values;
  }

  /// 当前范围覆盖的自然日，格式与接口返回的 date 一致（yyyy-MM-dd）。
  List<String> _dayKeys() {
    final (start, end) = _range.resolve();
    final keys = <String>[];
    var day = DateTime(start.year, start.month, start.day);
    while (day.isBefore(end)) {
      keys.add('${day.year.toString().padLeft(4, '0')}-'
          '${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}');
      day = day.add(const Duration(days: 1));
    }
    return keys;
  }

  /// 每个点的完整标签，tooltip 用这份，横轴再用抽稀版。
  List<String> _fullLabels() {
    if (_range.isHourly) {
      return List.generate(24, (h) => '${h.toString().padLeft(2, '0')}:00');
    }
    return [
      for (final day in _dayKeys())
        '${int.parse(day.substring(5, 7))}/${int.parse(day.substring(8, 10))}',
    ];
  }

  /// 横轴标签：小时只打 0/6/12/18/23；按天时首尾必显示，中间按跨度抽稀。
  List<String> _axisLabels() {
    final full = _fullLabels();
    if (_range.isHourly) {
      return List.generate(
        full.length,
        (h) =>
            (h == 0 || h == 6 || h == 12 || h == 18 || h == 23) ? full[h] : '',
      );
    }
    final count = full.length;
    final step = count <= 8 ? 1 : (count / 6).ceil();
    return [
      for (var i = 0; i < count; i++)
        if (i % step == 0 || i == count - 1) full[i] else '',
    ];
  }

  Widget _buildBarChartCard(
    String title,
    String value,
    List<double> values,
    IconData icon,
    String Function(double) format,
  ) {
    if (values.isEmpty) return const SizedBox.shrink();
    final peak = values.reduce((a, b) => a > b ? a : b);
    if (peak <= 0) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: AppColors.chartPrimary),
            const SizedBox(width: 6),
            Text('$title  $value',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: 140,
            child: _buildBarChart(values, _fullLabels(), format),
          ),
          const SizedBox(height: 4),
          Text('点击折线查看数值',
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              )),
        ]),
      ),
    );
  }

  /// 单个 Key 的用量块。
  ///
  /// 关键点：模型不合并。一个 Key 同时用过 flash 和 pro 时，
  /// 这里按模型逐行列出 tokens、请求数与费用，费用高的排前面。
  Widget _buildKeyBlock(KeyUsageGroup group) {
    final title = group.keyName.isEmpty ? '未命名 Key' : group.keyName;
    final models = group.modelTotals;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'API 请求次数 ${group.totalRequests}',
                style: const TextStyle(fontSize: 12, color: AppColors.granted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (models.isEmpty)
            Text(
              '这段时间没有按模型拆分的数据',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            _modelTableHeader(),
            for (final model in models) _modelRow(model),
            const Divider(height: 18),
          ],
          SizedBox(
            height: 130,
            child: _buildModelLinesChart(group),
          ),
        ]),
      ),
    );
  }

  /// 单个 Key 的费用趋势：按模型拆成多条折线，每个模型一种颜色。
  ///
  /// 用户要求「两个模型合并在一起时折线必须是不同颜色」。
  /// 所以不再把所有模型的 cost 累加成一条线，而是按 point.model 分组，
  /// 每条线用 [_modelColor] 上色，下方带图例标出模型名与颜色。
  Widget _buildModelLinesChart(KeyUsageGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final byModel = <String, List<KeyUsagePoint>>{};
    for (final point in group.points) {
      final key = point.model.isEmpty ? '未标注模型' : point.model;
      byModel.putIfAbsent(key, () => []).add(point);
    }
    // 单一模型时用面积折线（渐变），多模型时用多色折线。
    final bars = <LineChartBarData>[];
    for (final entry in byModel.entries) {
      final values = _pointsSeries(entry.value, (p) => p.cost);
      final color = _modelColor(ModelUsage(
        model: entry.key,
        tokens: 0,
        requests: 0,
        cost: 0,
      ));
      bars.add(LineChartBarData(
        spots: [
          for (var i = 0; i < values.length; i++)
            FlSpot(i.toDouble(), values[i]),
        ],
        isCurved: true,
        barWidth: 2.2,
        color: color,
        dotData: const FlDotData(show: false),
        belowBarData: byModel.length == 1
            ? BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    color.withValues(alpha: 0.3),
                    color.withValues(alpha: 0.02),
                  ],
                ),
              )
            : BarAreaData(show: false),
      ));
    }

    return Column(children: [
      Expanded(
        child: LineChart(LineChartData(
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => [
                for (final spot in spots)
                  LineTooltipItem(
                    '¥${spot.y.toStringAsFixed(2)}',
                    TextStyle(color: scheme.onInverseSurface, fontSize: 11),
                  ),
              ],
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: AppColors.consumed.withValues(alpha: 0.2),
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(sideTitles: _bottomTitles(_axisLabels())),
            leftTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: bars,
        )),
      ),
      if (byModel.length > 1)
        Wrap(
          spacing: 12,
          children: [
            for (final entry in byModel.entries)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _modelColor(ModelUsage(
                      model: entry.key,
                      tokens: 0,
                      requests: 0,
                      cost: 0,
                    )),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Text(entry.key,
                    style: const TextStyle(fontSize: 10),
                    overflow: TextOverflow.ellipsis),
              ]),
          ],
        ),
    ]);
  }

  /// 把一组 point 按当前范围铺成序列（供模型拆分折线用）。
  List<double> _pointsSeries(
    List<KeyUsagePoint> points,
    double Function(KeyUsagePoint) pick,
  ) {
    if (_range.isHourly) {
      final slots = List<double>.filled(24, 0);
      for (final point in points) {
        if (point.hour >= 0 && point.hour < 24) slots[point.hour] += pick(point);
      }
      return slots;
    }
    final days = _dayKeys();
    final index = {for (var i = 0; i < days.length; i++) days[i]: i};
    final values = List<double>.filled(days.length, 0);
    for (final point in points) {
      final slot = index[point.date];
      if (slot != null) values[slot] += pick(point);
    }
    return values;
  }

  Widget _modelTableHeader() {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text('模型', style: style)),
          SizedBox(
              width: 58,
              child: Text('Tokens', textAlign: TextAlign.right, style: style)),
          SizedBox(
              width: 46,
              child: Text('请求', textAlign: TextAlign.right, style: style)),
          SizedBox(
              width: 62,
              child: Text('费用', textAlign: TextAlign.right, style: style)),
        ],
      ),
    );
  }

  Widget _modelRow(ModelUsage model) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _modelColor(model),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    model.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 58,
            child: Text(
              _formatCompact(model.tokens),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          SizedBox(
            width: 46,
            child: Text(
              '${model.requests}',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          SizedBox(
            width: 62,
            child: Text(
              '¥${model.cost.toStringAsFixed(2)}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 同一个 Key 下不同模型用不同颜色，和下面的曲线呼应。
  Color _modelColor(ModelUsage model) {
    if (model.isAsr) return const Color(0xFF2E7D32);
    if (model.isTts) return const Color(0xFFEF6C00);
    final name = model.model.toLowerCase();
    if (name.contains('pro') || name.contains('reason')) {
      return AppColors.chartPrimary;
    }
    return AppColors.chartSecondary;
  }

  SideTitles _bottomTitles(List<String> labels) => SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final index = value.toInt();
          if (index < 0 || index >= labels.length)
            return const SizedBox.shrink();
          final label = labels[index];
          if (label.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(label, style: const TextStyle(fontSize: 10)),
          );
        },
      );

  /// 金额 / Tokens 趋势折线图。
  ///
  /// 用户要求金额用折线而非条形：折线更能看出消费随时间的变化走势。
  /// [format] 决定 tooltip 的格式化（金额带 ¥、Tokens 用紧凑写法）。
  Widget _buildBarChart(
    List<double> values,
    List<String> labels,
    String Function(double) format,
  ) {
    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i]),
    ];
    final scheme = Theme.of(context).colorScheme;
    return LineChart(LineChartData(
      lineTouchData: LineTouchData(
        enabled: true,
        touchSpotThreshold: 24,
        handleBuiltInTouches: true,
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => scheme.inverseSurface,
          tooltipRoundedRadius: 8,
          tooltipPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipItems: (touchedSpots) => [
            for (final spot in touchedSpots)
              LineTooltipItem(
                '${spot.x.toInt() >= 0 && spot.x.toInt() < labels.length ? labels[spot.x.toInt()] : ''}'
                '  ${format(spot.y)}',
                TextStyle(color: scheme.onInverseSurface, fontSize: 12),
              ),
          ],
        ),
      ),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: AppColors.consumed.withValues(alpha: 0.25),
          strokeWidth: 1,
        ),
      ),
      titlesData: FlTitlesData(
        bottomTitles: AxisTitles(sideTitles: _bottomTitles(_axisLabels())),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          barWidth: 2.5,
          color: AppColors.chartPrimary,
          dotData: FlDotData(
            show: values.length <= 16,
            getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
              radius: 3,
              color: AppColors.chartPrimary,
              strokeWidth: 1.5,
              strokeColor: scheme.surface,
            ),
          ),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.chartPrimary.withValues(alpha: 0.3),
                AppColors.chartPrimary.withValues(alpha: 0.02),
              ],
            ),
          ),
        ),
      ],
    ));
  }

  String _formatCompact(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(2)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    return '$value';
  }
}
