// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/refresh_notifier.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/skeleton.dart';

/// 充值记录页：合并展示充值订单与赠送额度到账记录。
class RechargeRecordsPage extends StatefulWidget {
  const RechargeRecordsPage({super.key});

  @override
  State<RechargeRecordsPage> createState() => _RechargeRecordsPageState();
}

class _RechargeRecordsPageState extends State<RechargeRecordsPage> {
  List<BillingRecord> _records = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // 有缓存就直接显示，不再每次都先闪一遍骨架。
    final cached = dataCache.billing;
    if (cached != null) {
      _records = cached;
      _isLoading = false;
    }
    _loadRecords(silent: cached != null);
    // 支付到账后静默刷新记录。
    dataRefreshNotifier.addListener(_onDataChanged);
  }

  void _onDataChanged() {
    if (mounted) _loadRecords(silent: true);
  }

  @override
  void dispose() {
    dataRefreshNotifier.removeListener(_onDataChanged);
    super.dispose();
  }

  Future<void> _loadRecords({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final records = await deepSeekApi.fetchBillingRecords();
      if (!mounted) return;
      setState(() {
        _records = records;
        _errorMessage = null;
      });
      await dataCache.saveBilling(records);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_records.isNotEmpty) {
        // 已有内容就只提示，不要把整页换成错误页。
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('刷新失败，显示的是缓存记录：${e.message}')),
        );
      } else {
        setState(() => _errorMessage = e.message);
      }
    } catch (e) {
      if (!mounted) return;
      if (_records.isEmpty) setState(() => _errorMessage = '读取账单失败：$e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('充值记录'),
        actions: [
          IconButton(
            onPressed: () => _loadRecords(silent: _records.isNotEmpty),
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _records.isEmpty) {
      return _buildSkeleton();
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 48, color: AppColors.danger),
            const SizedBox(height: 12),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _loadRecords(),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ]),
        ),
      );
    }
    if (_records.isEmpty) {
      return const Center(child: Text('暂无充值记录'));
    }

    final total = _records.fold<double>(
      0,
      (sum, record) =>
          record.isGift || _isSuccess(record) ? sum + record.amount : sum,
    );

    return RefreshIndicator(
      onRefresh: () => _loadRecords(silent: true),
      child: ListView.builder(
        padding: const EdgeInsets.all(AppStyles.pagePadding),
        itemCount: _records.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildSummaryCard(total);
          }
          return _buildRecordTile(_records[index - 1], index - 1);
        },
      ),
    );
  }

  /// 骨架屏：汇总卡 + 列表项，卡片尺寸和内部间距与真实内容逐项对齐，
  /// 数据到达时不会跳位，只把占位块换成文字。
  Widget _buildSkeleton() {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppStyles.pagePadding),
      children: [
        Card(
          color: AppColors.balanceCard,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerBlock(width: 64, height: 15, color: Colors.white24),
                    SizedBox(height: 8),
                    ShimmerBlock(width: 88, height: 12, color: Colors.white24),
                  ],
                ),
                ShimmerBlock(
                    width: 96, height: 28, radius: 8, color: Colors.white24),
              ],
            ),
          ),
        ),
        for (var i = 0; i < 7; i++) _skeletonRecordTile(),
      ],
    );
  }

  Widget _skeletonRecordTile() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: const [
            ShimmerBlock(width: 40, height: 40, radius: 20),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBlock(width: 128, height: 15),
                  SizedBox(height: 8),
                  ShimmerBlock(width: 176, height: 12),
                ],
              ),
            ),
            SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ShimmerBlock(width: 64, height: 15),
                SizedBox(height: 8),
                ShimmerBlock(width: 40, height: 11),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(double total) {
    return Card(
      color: AppColors.balanceCard,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('累计到账',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                SizedBox(height: 4),
                Text('含充值与赠送',
                    style: TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
            Text(
              '¥${total.toStringAsFixed(2)}',
              style: const TextStyle(
                color: AppColors.onDark,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordTile(BillingRecord record, int index) {
    final success = _isSuccess(record);
    final color = record.isGift ? AppColors.granted : AppColors.toppedUp;
    final icon = record.isGift ? Icons.card_giftcard : Icons.payments;
    final statusText = _statusText(record);

    // 不再给每条记录做入场动画：列表滚动回收时会反复重播，
    // 看起来就是整屏一直在闪。内容直接出现反而更稳。
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(icon, color: color, size: 20),
        ),
        title: Text(
          record.isGift
              ? '赠送额度'
              : '充值 · ${record.channel.isEmpty ? "在线支付" : record.channel}',
        ),
        subtitle: Text(
          '${record.createdAt}'
          '${record.note != null && record.note!.isNotEmpty ? " · ${record.note}" : ""}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${record.isGift ? "+" : ""}¥${record.amount.toStringAsFixed(2)}',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              statusText,
              style: TextStyle(
                color: success ? AppColors.granted : AppColors.consumed,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isSuccess(BillingRecord record) {
    if (record.isGift) {
      return record.status.toUpperCase() == 'ACTIVE';
    }
    return record.status.toUpperCase() == 'SUCCESS';
  }

  String _statusText(BillingRecord record) {
    final status = record.status.toUpperCase();
    if (record.isGift) {
      switch (status) {
        case 'ACTIVE':
          return '生效中';
        case 'EXPIRED':
          return '已过期';
        case 'EXHAUSTED':
          return '已用完';
        default:
          return status.isEmpty ? '赠送' : status;
      }
    }
    switch (status) {
      case 'SUCCESS':
        return '支付成功';
      case 'PENDING':
        return '待支付';
      case 'FAILED':
        return '支付失败';
      default:
        return status.isEmpty ? '已完成' : status;
    }
  }
}
