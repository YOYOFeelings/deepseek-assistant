// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/deepseek_api.dart';
import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/constants.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/account_sheet.dart';
import '../widgets/skeleton.dart';
import 'api_keys_page.dart';

/// 概览页：余额、仿官方用量趋势、余额构成、账号信息。
///
/// 骨架屏与真实内容共用同一套 build 结构，只替换内容不替换布局，
/// 数据到达时卡片尺寸和间距完全一致，不会整页跳位。
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  Balance? _balance;
  UserProfile? _profile;
  List<KeyUsageGroup> _usageGroups = [];
  bool _showFab = true;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;
  String? _cacheNotice;

  @override
  void initState() {
    super.initState();
    // 有缓存先显示缓存，再后台静默刷新，不闪骨架。
    final cached = dataCache.overview;
    if (cached != null) {
      _balance = cached.balance;
      _profile = cached.profile;
      _usageGroups = cached.usageGroups;
      _isLoading = false;
    }
    _loadData(silent: cached != null);
  }

  Future<void> _loadData({bool silent = false}) async {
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
        deepSeekApi.fetchUsageByKey(range: AppConstants.defaultUsageRange),
      ]);
      if (!mounted) return;
      final balance = results[0] as Balance;
      final profile = results[1] as UserProfile;
      final usage = results[2] as List<KeyUsageGroup>;
      setState(() {
        _balance = balance;
        _profile = profile;
        _usageGroups = usage;
        _errorMessage = null;
        _cacheNotice = null;
      });
      await dataCache.saveOverview(balance, profile, usage);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (silent && _balance != null) {
        setState(() => _cacheNotice = '刷新失败，当前显示缓存数据');
      } else {
        setState(() => _errorMessage = e.message);
      }
    } catch (e) {
      if (!mounted) return;
      if (silent && _balance != null) {
        setState(() => _cacheNotice = '刷新失败，当前显示缓存数据');
      } else {
        setState(() => _errorMessage = '加载失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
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

  Future<void> _openAccountManager() async {
    final profile = _profile;
    if (profile == null) return;
    final uri = Uri.parse('${ApiConfig.baseUrl}/');
    AccountSheet.show(
      context,
      profile: profile,
      onManageDevices: () async {
        Navigator.pop(context);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final skeleton = _isLoading;
    if (_errorMessage != null && !skeleton) return _buildErrorView(context);

    // 骨架与真实共用一个 Balance，骨架分支不会读取它的值。
    final balance = _balance ??
        const Balance(total: 0, granted: 0, toppedUp: 0, consumed: 0);
    final profile = _profile;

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
                      label: '充值余额', value: balance.toppedUp,
                      icon: Icons.account_balance_wallet_outlined,
                      level: 0, skeleton: skeleton,
                    )),
                    const SizedBox(width: AppStyles.itemGap),
                    Expanded(child: _buildStatCard(
                      label: '赠送额度', value: balance.granted,
                      icon: Icons.card_giftcard_outlined,
                      level: 1, skeleton: skeleton,
                    )),
                  ]),
                  const SizedBox(height: AppStyles.itemGap),
                  _buildStatCard(
                    label: '累计消费', value: balance.consumed,
                    icon: Icons.trending_up, level: 2, skeleton: skeleton,
                  ),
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
              const SizedBox(height: AppStyles.sectionGap),
              _sectionTitle('账号信息', skeleton),
              const SizedBox(height: AppStyles.itemGap),
              if (skeleton)
                const ShimmerBlock(height: 72, radius: 12)
              else
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.toppedUp,
                      foregroundColor: AppColors.onDark,
                      child: Text((profile?.nickname ?? 'U').substring(0, 1)),
                    ),
                    title: Text(profile?.nickname ?? '未获取'),
                    subtitle: Text(
                      '${profile?.phoneMasked ?? ''} · '
                      '${profile?.verified == true ? '已实名' : '未实名'}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openAccountManager,
                  ),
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
    required int level,
    required bool skeleton,
  }) {
    final color = level == 0
        ? AppColors.toppedUp
        : level == 1
            ? AppColors.granted
            : AppColors.consumed;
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
    final totalCost = _usageGroups.fold<double>(0, (s, g) => s + g.totalCost);
    final totalRequests = _usageGroups.fold<int>(0, (s, g) => s + g.totalRequests);
    final totalTokens = _usageGroups.fold<int>(0, (s, g) => s + g.totalTokens);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: skeleton
              ? const [
                  ShimmerBlock(width: 96, height: 20),
                  ShimmerBlock(width: 72, height: 14),
                ]
              : [
                  Text('用量信息', style: theme.textTheme.titleMedium),
                  Text('最近 ${AppConstants.defaultUsageRange} 天',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
        ),
        const SizedBox(height: AppStyles.itemGap),
        Row(children: [
          Expanded(child: skeleton
              ? _skeletonMetricCard()
              : _buildMetricCard('消费金额', '¥${totalCost.toStringAsFixed(2)}')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(child: skeleton
              ? _skeletonMetricCard()
              : _buildMetricCard('API 请求次数', '$totalRequests 次')),
          const SizedBox(width: AppStyles.itemGap),
          Expanded(child: skeleton
              ? _skeletonMetricCard()
              : _buildMetricCard('Tokens', _formatCompact(totalTokens))),
        ]),
        const SizedBox(height: AppStyles.sectionGap),
        if (skeleton) ...[
          _skeletonChartCard(),
          const SizedBox(height: AppStyles.itemGap),
          _skeletonKeyBlock(),
        ] else if (_usageGroups.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppStyles.cardPadding),
              child: Text('暂无用量数据',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ),
          )
        else ...[
          _buildHourChartCard('消费金额 (CNY)', '¥${totalCost.toStringAsFixed(2)}',
              _hourlyValues((p) => p.cost), Icons.attach_money),
          const SizedBox(height: AppStyles.itemGap),
          ..._usageGroups.map((group) => Padding(
                padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
                child: _buildKeyBlock(group),
              )),
          _buildHourChartCard('Tokens', _formatCompact(totalTokens),
              _hourlyValues((p) => p.tokens.toDouble()), Icons.data_usage),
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

  /// 取最新一天的数据，聚合成 24 个小时槽。
  List<double> _hourlyValues(double Function(KeyUsagePoint) pick) {
    if (_usageGroups.isEmpty) return List.filled(24, 0);
    String latestDate = '';
    for (final group in _usageGroups) {
      for (final point in group.points) {
        if (point.date.compareTo(latestDate) > 0) latestDate = point.date;
      }
    }
    final slots = List<double>.filled(24, 0);
    for (final group in _usageGroups) {
      for (final point in group.points) {
        if (point.date == latestDate && point.hour >= 0 && point.hour < 24) {
          slots[point.hour] += pick(point);
        }
      }
    }
    return slots;
  }

  Widget _buildHourChartCard(String title, String value, List<double> hourly,
      IconData icon) {
    final peak = hourly.reduce((a, b) => a > b ? a : b);
    if (peak <= 0) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppStyles.cardPadding),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: AppColors.chartPrimary),
            const SizedBox(width: 6),
            Text('$title  $value', style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 12),
          SizedBox(height: 140, child: _buildBarChart(hourly)),
        ]),
      ),
    );
  }

  Widget _buildKeyBlock(KeyUsageGroup group) {
    final hourly = <double>[];
    for (var h = 0; h < 24; h++) {
      var sum = 0.0;
      for (final point in group.points) {
        if (point.hour == h) sum += point.cost;
      }
      hourly.add(sum);
    }
    final title = group.keyName.isEmpty
        ? (group.model.isEmpty ? '未命名 Key' : group.model)
        : group.keyName;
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
          SizedBox(height: 120, child: _buildAreaChart(hourly)),
        ]),
      ),
    );
  }

  /// 24 小时横轴只在 0/6/12/18/23 打刻度，避免 24 个标签挤成一团。
  SideTitles _hourBottomTitles() => SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final h = value.toInt();
          if (h == 0 || h == 6 || h == 12 || h == 18 || h == 23) {
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${h.toString().padLeft(2, '0')}:00',
                  style: const TextStyle(fontSize: 10)),
            );
          }
          return const SizedBox.shrink();
        },
      );

  Widget _buildBarChart(List<double> hourly) {
    final peak = hourly.reduce((a, b) => a > b ? a : b);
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
        bottomTitles: AxisTitles(sideTitles: _hourBottomTitles()),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      barGroups: [
        for (var i = 0; i < hourly.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: hourly[i],
              color: peak > 0 && hourly[i] == peak
                  ? AppColors.chartPrimary
                  : AppColors.chartPrimarySoft,
              width: 8,
              borderRadius: BorderRadius.circular(3),
            ),
          ]),
      ],
    ));
  }

  Widget _buildAreaChart(List<double> hourly) {
    final spots = <FlSpot>[
      for (var i = 0; i < hourly.length; i++) FlSpot(i.toDouble(), hourly[i]),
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
        bottomTitles: AxisTitles(sideTitles: _hourBottomTitles()),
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
