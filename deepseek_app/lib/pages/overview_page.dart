// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/md3_select.dart';
import '../widgets/skeleton.dart';
import 'api_keys_page.dart';

/// 概览页：余额、仿官方用量趋势、余额构成。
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
  List<KeyUsageGroup> _usageGroups = [];
  UsagePeriod _period = UsagePeriod.last7;
  String _selectedKey = _allKeys;
  bool _showFab = true;
  bool _isLoading = true;
  bool _usageLoading = false;
  bool _isRefreshing = false;
  String? _errorMessage;
  String? _cacheNotice;

  @override
  void initState() {
    super.initState();
    // 有缓存先显示缓存，再后台静默刷新，不闪骨架。
    // 取用户上次看的范围，范围一致时缓存才有意义。
    final cached = dataCache.overview;
    if (cached != null) {
      _period = cached.period;
      _balance = cached.balance;
      _usageGroups = cached.usageGroups;
      _isLoading = false;
    }
    _loadData(silent: cached != null);
  }

  /// 返回是否成功：切换时间范围失败时要靠它回滚标签，避免范围和数字对不上。
  Future<bool> _loadData({bool silent = false}) async {
    if (silent) {
      setState(() => _isRefreshing = true);
    } else {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final period = _period;
      final results = await Future.wait([
        deepSeekApi.fetchBalance(),
        deepSeekApi.fetchCurrentUser(),
        deepSeekApi.fetchUsageByKey(period: period),
      ]);
      if (!mounted) return false;
      final balance = results[0] as Balance;
      final profile = results[1] as UserProfile;
      final usage = results[2] as List<KeyUsageGroup>;
      setState(() {
        _balance = balance;
        _usageGroups = usage;
        // 换范围后原来选中的 Key 可能已经不在列表里，回到「全部」。
        if (_selectedKey != _allKeys &&
            !usage.any((g) => _keyId(g) == _selectedKey)) {
          _selectedKey = _allKeys;
        }
        _errorMessage = null;
        _cacheNotice = null;
      });
      await dataCache.saveOverview(balance, profile, usage, period);
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      if (silent && _balance != null) {
        setState(() => _cacheNotice = '刷新失败，当前显示缓存数据');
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

  /// 切换时间范围：只让用量区进骨架，余额卡保持不动，避免整页塌缩。
  Future<void> _changePeriod(UsagePeriod period) async {
    if (period == _period) return;
    final previous = _period;
    setState(() {
      _period = period;
      _usageLoading = true;
      _cacheNotice = null;
    });
    final ok = await _loadData(silent: true);
    if (!mounted || ok) return;
    setState(() => _period = previous);
  }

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

  void _addApiKey() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ApiKeysPage()),
    );
  }

  /// 同一个 Key 可能按模型拆成多条 series，用 tracking_id 归并，没有就退回名字。
  String _keyId(KeyUsageGroup group) =>
      group.trackingId.isNotEmpty ? group.trackingId : group.keyName;

  String _keyLabel(KeyUsageGroup group) {
    if (group.keyName.isNotEmpty) return group.keyName;
    if (group.model.isNotEmpty) return group.model;
    return '未命名 Key';
  }

  List<KeyUsageGroup> get _visibleGroups => _selectedKey == _allKeys
      ? _usageGroups
      : _usageGroups.where((g) => _keyId(g) == _selectedKey).toList();

  List<Md3SelectItem<String>> _keyItems() {
    final items = <Md3SelectItem<String>>[
      const Md3SelectItem(value: _allKeys, label: '全部 Key'),
    ];
    final seen = <String>{};
    for (final group in _usageGroups) {
      final id = _keyId(group);
      if (id.isEmpty || !seen.add(id)) continue;
      items.add(Md3SelectItem(value: id, label: _keyLabel(group)));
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
      floatingActionButton: AnimatedSlide(
        offset: _showFab ? Offset.zero : const Offset(0, 1.6),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _showFab ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: FloatingActionButton.extended(
            onPressed: _addApiKey,
            icon: const Icon(Icons.add),
            label: const Text('添加'),
          ),
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: RefreshIndicator(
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
                    Expanded(child: _buildStatCard(
                      label: '赠送额度', value: balance.granted,
                      icon: Icons.card_giftcard_outlined,
                      color: AppColors.granted, skeleton: skeleton,
                    )),
                    const SizedBox(width: AppStyles.itemGap),
                    Expanded(child: _buildStatCard(
                      label: '累计消费', value: balance.consumed,
                      icon: Icons.trending_up,
                      color: AppColors.consumed, skeleton: skeleton,
                    )),
                  ]),
                ],
              ),
              const SizedBox(height: AppStyles.sectionGap),
              _buildUsageSection(context, skeleton),
              const SizedBox(height: AppStyles.sectionGap),
              _sectionTitle('余额构成', skeleton),
              const SizedBox(height: AppStyles.itemGap),
              SizedBox(
                height: 200,
                child: skeleton
                    ? const ShimmerBlock(height: 200, radius: 16)
                    : _buildPieChart(balance),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text, bool skeleton) => skeleton
      ? const ShimmerBlock(width: 88, height: 24)
      : Text(text, style: Theme.of(context).textTheme.titleMedium);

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
            Text(_errorMessage!, textAlign: TextAlign.center,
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            ShimmerBlock(width: 72, height: 20, color: Colors.white24),
            SizedBox(height: 8),
            Row(children: [
              ShimmerBlock(width: 176, height: 48, radius: 10, color: Colors.white24),
              Spacer(),
              ShimmerBlock(width: 40, height: 40, radius: 20, color: Colors.white24),
            ]),
            SizedBox(height: 6),
            Row(children: [
              ShimmerBlock(width: 14, height: 17, radius: 7, color: Colors.white24),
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
          const Text('可用余额', style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('¥${balance.total.toStringAsFixed(2)}',
                  style: const TextStyle(
                      color: AppColors.onDark,
                      fontSize: 40,
                      fontWeight: FontWeight.bold)),
              Material(
                color: Colors.white,
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: () => _loadData(silent: true),
                  icon: const Icon(Icons.refresh, size: 18,
                      color: AppColors.balanceCard),
                  tooltip: '刷新余额',
                ),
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
    if (skeleton) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            ShimmerBlock(width: 92, height: 22),
            SizedBox(height: 10),
            ShimmerBlock(width: 96, height: 27),
          ]),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: color, fontSize: 13)),
          ]),
          const SizedBox(height: 10),
          Text('¥${value.toStringAsFixed(2)}',
              style: TextStyle(
                  color: color, fontSize: 22, fontWeight: FontWeight.bold)),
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
        // 两个筛选器：时间范围 + 单个 Key。默认都是「全部 / 近 7 天」。
        Row(
          children: [
            Expanded(
              child: Md3Select<UsagePeriod>(
                label: '时间范围',
                value: _period,
                items: [
                  for (final p in UsagePeriod.values)
                    Md3SelectItem(value: p, label: p.label),
                ],
                onChanged: _changePeriod,
              ),
            ),
            const SizedBox(width: AppStyles.itemGap),
            Expanded(
              child: Md3Select<String>(
                label: '查看 Key',
                value: _selectedKey,
                items: _keyItems(),
                onChanged: (value) => setState(() => _selectedKey = value),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppStyles.itemGap),
        Row(children: [
          Expanded(child: loading
              ? _skeletonMetricCard()
              : _buildMetricCard('消费金额', '¥${totalCost.toStringAsFixed(2)}')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(child: loading
              ? _skeletonMetricCard()
              : _buildMetricCard('API 请求次数', '$totalRequests 次')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(child: loading
              ? _skeletonMetricCard()
              : _buildMetricCard('Tokens', _formatCompact(totalTokens))),
        ]),
        const SizedBox(height: AppStyles.sectionGap),
        if (loading) ...[
          _skeletonChartCard(),
          const SizedBox(height: AppStyles.itemGap),
          _skeletonKeyBlock(),
        ] else if (groups.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppStyles.cardPadding),
              child: Text(
                _selectedKey == _allKeys
                    ? '${_period.label}没有用量数据'
                    : '这个 Key 在${_period.label}没有用量',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else ...[
          _buildBarChartCard('消费金额 (CNY)', '¥${totalCost.toStringAsFixed(2)}',
              _series(groups, (p) => p.cost), Icons.attach_money),
          const SizedBox(height: AppStyles.itemGap),
          ...groups.map((group) => Padding(
                padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
                child: _buildKeyBlock(group),
              )),
          _buildBarChartCard('Tokens', _formatCompact(totalTokens),
              _series(groups, (p) => p.tokens.toDouble()), Icons.data_usage),
        ],
      ],
    );
  }

  /// 与真实汇总卡一致：Card + Padding(14) 的两行结构。
  Widget _skeletonMetricCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            ShimmerBlock(width: 56, height: 15),
            SizedBox(height: 6),
            ShimmerBlock(width: 68, height: 22),
          ]),
        ),
      );

  Widget _skeletonChartCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            ShimmerBlock(width: 152, height: 20),
            SizedBox(height: 12),
            ShimmerBlock(height: 140, radius: 8),
          ]),
        ),
      );

  Widget _skeletonKeyBlock() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            ShimmerBlock(width: 132, height: 20),
            SizedBox(height: 12),
            ShimmerBlock(height: 120, radius: 8),
          ]),
        ),
      );

  Widget _buildMetricCard(String label, String value) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.granted)),
          const SizedBox(height: 6),
          Text(value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      ),
    );
  }

  /// 按当前范围取序列：「今天」铺 24 个小时槽，其余按自然日累加。
  List<double> _series(
    List<KeyUsageGroup> groups,
    double Function(KeyUsagePoint) pick,
  ) {
    if (_period.isHourly) {
      final slots = List<double>.filled(24, 0);
      for (final group in groups) {
        for (final point in group.points) {
          if (point.hour >= 0 && point.hour < 24) slots[point.hour] += pick(point);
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
    final (start, end) = _period.resolve();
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

  /// 横轴标签：小时只打 0/6/12/18/23；按天时首尾必显示，中间按跨度抽稀。
  List<String> _axisLabels() {
    if (_period.isHourly) {
      return List.generate(
        24,
        (h) => (h == 0 || h == 6 || h == 12 || h == 18 || h == 23)
            ? '${h.toString().padLeft(2, '0')}:00'
            : '',
      );
    }
    final days = _dayKeys();
    final count = days.length;
    final step = count <= 8 ? 1 : (count / 6).ceil();
    return [
      for (var i = 0; i < count; i++)
        if (i % step == 0 || i == count - 1)
          '${int.parse(days[i].substring(5, 7))}/${int.parse(days[i].substring(8, 10))}'
        else '',
    ];
  }

  Widget _buildBarChartCard(
    String title,
    String value,
    List<double> values,
    IconData icon,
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
          SizedBox(height: 140, child: _buildBarChart(values)),
        ]),
      ),
    );
  }

  Widget _buildKeyBlock(KeyUsageGroup group) {
    final hourly = _series([group], (p) => p.cost);
    final labels = _axisLabels();
    final title = _keyLabel(group);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text('API 请求次数 ${group.totalRequests}',
                  style: const TextStyle(fontSize: 12, color: AppColors.granted)),
            ],
          ),
          if (group.model.isNotEmpty && group.model != group.keyName) ...[
            const SizedBox(height: 2),
            Text('模型 ${group.model}',
                style: const TextStyle(fontSize: 11, color: AppColors.chartSecondary)),
          ],
          const SizedBox(height: 12),
          SizedBox(height: 120, child: _buildAreaChart(hourly, labels)),
        ]),
      ),
    );
  }

  SideTitles _bottomTitles(List<String> labels) => SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final index = value.toInt();
          if (index < 0 || index >= labels.length) return const SizedBox.shrink();
          final label = labels[index];
          if (label.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(label, style: const TextStyle(fontSize: 10)),
          );
        },
      );

  double _barWidth(int count) => count <= 7 ? 10 : (count <= 16 ? 6 : 4);

  Widget _buildBarChart(List<double> values) {
    final peak = values.reduce((a, b) => a > b ? a : b);
    final labels = _axisLabels();
    return BarChart(BarChartData(
      barTouchData: BarTouchData(enabled: false),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: AppColors.consumed.withValues(alpha: 0.25),
          strokeWidth: 1,
        ),
      ),
      titlesData: FlTitlesData(
        bottomTitles: AxisTitles(sideTitles: _bottomTitles(labels)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      barGroups: [
        for (var i = 0; i < values.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: values[i],
              color: peak > 0 && values[i] == peak
                  ? AppColors.chartPrimary
                  : AppColors.chartPrimarySoft,
              width: _barWidth(values.length),
              borderRadius: BorderRadius.circular(3),
            ),
          ]),
      ],
    ));
  }

  Widget _buildAreaChart(List<double> values, List<String> labels) {
    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i]),
    ];
    return LineChart(LineChartData(
      lineTouchData: LineTouchData(enabled: false),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: AppColors.consumed.withValues(alpha: 0.25),
          strokeWidth: 1,
        ),
      ),
      titlesData: FlTitlesData(
        bottomTitles: AxisTitles(sideTitles: _bottomTitles(labels)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          barWidth: 2,
          color: AppColors.chartPrimary,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.chartPrimary.withValues(alpha: 0.35),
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

  Widget _buildPieChart(Balance balance) {
    final total = balance.toppedUp + balance.granted;
    if (total <= 0) return const Center(child: Text('暂无余额数据'));
    return PieChart(PieChartData(sections: [
      PieChartSectionData(
        value: balance.toppedUp,
        color: AppColors.toppedUp,
        title: '充值 ${(balance.toppedUp / total * 100).toStringAsFixed(0)}%',
        radius: 70,
        titleStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      PieChartSectionData(
        value: balance.granted,
        color: AppColors.chartSecondary,
        title: '赠送 ${(balance.granted / total * 100).toStringAsFixed(0)}%',
        radius: 70,
        titleStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    ]));
  }
}
