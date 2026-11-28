// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/constants.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/skeleton.dart';

/// 充值页：选金额与支付方式，生成付款码或收银台链接。
class RechargePage extends StatefulWidget {
  const RechargePage({super.key});

  @override
  State<RechargePage> createState() => _RechargePageState();
}

class _RechargePageState extends State<RechargePage> {
  final TextEditingController _customAmountController = TextEditingController();

  String _selectedAmount = AppConstants.presetAmounts[1];
  bool _useCustomAmount = false;
  String _selectedMethod = AppConstants.payWechat;
  bool _isLoading = false;
  PaymentOrder? _order;
  String? _errorMessage;

  @override
  void dispose() {
    _customAmountController.dispose();
    super.dispose();
  }

  String get _effectiveAmount =>
      _useCustomAmount ? _customAmountController.text.trim() : _selectedAmount;

  Future<void> _createPayment() async {
    final amount = double.tryParse(_effectiveAmount);
    if (amount == null ||
        amount < AppConstants.minRechargeAmount ||
        amount > AppConstants.maxRechargeAmount) {
      setState(() => _errorMessage = '金额需在 1 – 100000 元之间');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _order = null;
    });
    try {
      final order = await deepSeekApi.createPayment(
        _effectiveAmount,
        _selectedMethod,
        terminal: AppConstants.terminalWeb,
      );
      setState(() => _order = order);
    } on ApiException catch (e) {
      setState(() => _errorMessage = '下单失败：${e.message}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _showMessage('已复制到剪贴板');
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      _showMessage('链接无效');
      return;
    }
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _copyToClipboard(url);
    }
  }

  void _selectPreset(String amount) {
    setState(() {
      _useCustomAmount = false;
      _selectedAmount = amount;
      _customAmountController.clear();
    });
  }

  void _setCustomMode(bool enabled) {
    setState(() {
      _useCustomAmount = enabled;
      if (!enabled) _customAmountController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('充值')),
      body: ListView(
        padding: const EdgeInsets.all(AppStyles.pagePadding),
        children: [
          Text('选择金额', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('选择余额')),
              ButtonSegment(value: true, label: Text('自定义金额')),
            ],
            selected: {_useCustomAmount},
            onSelectionChanged: (selection) => _setCustomMode(selection.first),
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            switchInCurve: Curves.easeOutCubic,
            child: _useCustomAmount
                ? TextField(
                    key: const ValueKey('custom'),
                    controller: _customAmountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '自定义金额（元）',
                      prefixText: '¥ ',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : Wrap(
                    key: const ValueKey('preset'),
                    spacing: AppStyles.chipGap,
                    children: AppConstants.presetAmounts
                        .map((amount) => ChoiceChip(
                              label: Text('¥$amount'),
                              selected: _selectedAmount == amount,
                              onSelected: (_) => _selectPreset(amount),
                            ))
                        .toList(),
                  ),
          ),
          const SizedBox(height: 20),
          Text('支付方式', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: AppConstants.payWechat,
                label: Text('微信支付'),
                icon: Icon(Icons.chat_bubble_outline),
              ),
              ButtonSegment(
                value: AppConstants.payAlipay,
                label: Text('支付宝'),
                icon: Icon(Icons.payment),
              ),
            ],
            selected: {_selectedMethod},
            onSelectionChanged: (selection) =>
                setState(() => _selectedMethod = selection.first),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _isLoading ? null : _createPayment,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            child: _isLoading
                ? const M3Progress(size: 20, strokeWidth: 2.5)
                : const Text('生成付款码'),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              style: const TextStyle(color: AppColors.danger),
              textAlign: TextAlign.center,
            ),
          ],
          if (_order != null) _buildPaymentResult(context, _order!),
        ],
      ),
    );
  }

  Widget _buildPaymentResult(BuildContext context, PaymentOrder order) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text('订单 ${order.orderId}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Text('金额 ¥${order.amount}',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            if (order.method == AppConstants.payWechat) ...[
              QrImageView(
                data: order.payUrl,
                version: QrVersions.auto,
                size: 200,
              ),
              const SizedBox(height: 12),
              Text('请用微信扫一扫完成支付',
                  style: Theme.of(context).textTheme.bodyMedium),
            ] else ...[
              TextField(
                controller: TextEditingController(text: order.payUrl),
                maxLines: 3,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: '收银台链接',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: OutlinedButton.icon(
                  onPressed: () => _copyToClipboard(order.payUrl),
                  icon: const Icon(Icons.copy),
                  label: const Text('复制链接'),
                )),
                const SizedBox(width: 12),
                Expanded(
                    child: FilledButton.icon(
                  onPressed: () => _openLink(order.payUrl),
                  icon: const Icon(Icons.open_in_browser),
                  label: const Text('打开链接'),
                )),
              ]),
            ],
            const SizedBox(height: 12),
            Text(
              '二维码 15 分钟内有效 · 支付完成后余额自动刷新',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ]),
        ),
      ),
    );
  }
}
