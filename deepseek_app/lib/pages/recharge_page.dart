// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/constants.dart';
import '../core/input_validation.dart';
import '../core/refresh_notifier.dart';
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

  /// 支付状态轮询：下单成功后每 3 秒确认一次是否到账。
  /// 只在该订单仍处于待支付时运行，成功/失败/离开页面都会停。
  Timer? _pollTimer;
  int _pollTicks = 0;
  String _paymentStatus = '';
  bool _paymentDone = false;

  // 下单后最多轮询 5 分钟（100 次 × 3 秒），之后提示用户手动核对。
  static const int _maxPollTicks = 100;
  static const Duration _pollInterval = Duration(seconds: 3);

  @override
  void dispose() {
    _pollTimer?.cancel();
    _customAmountController.dispose();
    super.dispose();
  }

  String get _effectiveAmount =>
      _useCustomAmount ? _customAmountController.text.trim() : _selectedAmount;

  Future<void> _createPayment() async {
    final normalizedAmount = normalizePaymentAmount(_effectiveAmount);
    if (normalizedAmount == null) {
      setState(() => _errorMessage = '金额需在 1 – 100000 元之间，最多两位小数');
      return;
    }
    _pollTimer?.cancel();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _order = null;
      _paymentStatus = '';
      _paymentDone = false;
      _pollTicks = 0;
    });
    try {
      final order = await deepSeekApi.createPayment(
        normalizedAmount,
        _selectedMethod,
        terminal: AppConstants.terminalWeb,
      );
      if (!mounted) return;
      setState(() => _order = order);
      if (order.payUrl.isEmpty) {
        setState(() => _errorMessage = '支付链接未能生成，请重试或改用其它支付方式');
        return;
      }
      if (order.orderId.isNotEmpty) {
        _startStatusPolling(order.orderId);
      }
    } on ApiException catch (e) {
      setState(() => _errorMessage = '下单失败：${e.message}');
    } catch (e) {
      appLog.error('Pay', '下单异常', e);
      setState(() => _errorMessage = '下单失败，请检查网络后重试');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 启动支付状态轮询。到账后立即停止并广播刷新余额/账单；
  /// 明确失败则停止并提示；网络抖动（返回空）容忍，直到超时。
  void _startStatusPolling(String orderId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _pollTicks++;
      final status = await deepSeekApi.queryPaymentStatus(orderId);
      if (!mounted) return;

      final upper = status.toUpperCase();
      if (upper == 'SUCCESS' || upper == 'PAID') {
        timer.cancel();
        setState(() {
          _paymentStatus = 'SUCCESS';
          _paymentDone = true;
        });
        _showMessage('支付成功，余额已更新');
        notifyDataChanged();
        return;
      }
      if (upper == 'FAILED' || upper == 'CLOSED' || upper == 'CANCELLED') {
        timer.cancel();
        setState(() {
          _paymentStatus = upper;
          _paymentDone = true;
        });
        _showMessage('订单已关闭，如已扣款请联系客服');
        return;
      }
      setState(() => _paymentStatus = upper.isEmpty ? 'PENDING' : upper);
      if (_pollTicks >= _maxPollTicks) {
        timer.cancel();
        _showMessage('暂未确认到账，请到「充值记录」核对');
      }
    });
  }

  /// 手动核对：立刻查一次状态，不打断用户。
  Future<void> _checkStatusNow() async {
    final order = _order;
    if (order == null || order.orderId.isEmpty) return;
    _showMessage('正在核对支付状态…');
    final status = await deepSeekApi.queryPaymentStatus(order.orderId);
    if (!mounted) return;
    final upper = status.toUpperCase();
    if (upper == 'SUCCESS' || upper == 'PAID') {
      _pollTimer?.cancel();
      setState(() {
        _paymentStatus = 'SUCCESS';
        _paymentDone = true;
      });
      notifyDataChanged();
      _showMessage('支付成功，余额已更新');
    } else {
      _showMessage('仍未确认到账，稍后会自动核对');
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
            // 两种情况都给二维码：微信/支付宝的收银台链接本身就是可扫码内容。
            // 之前支付宝只给一条链接，用户拿不到码，这里补齐。
            if (_paymentDone)
              _buildStatusBanner(colorScheme)
            else if (order.payUrl.isNotEmpty)
              QrImageView(
                data: order.payUrl,
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            const SizedBox(height: 12),
            Text(
              _paymentDone
                  ? '支付已完成'
                  : (order.method == AppConstants.payWechat
                      ? '请用微信扫一扫完成支付'
                      : '请用支付宝扫一扫完成支付'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (!_paymentDone) ...[
              const SizedBox(height: 8),
              TextField(
                controller: TextEditingController(text: order.payUrl),
                maxLines: 2,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: '若扫码失败，可复制链接在浏览器打开',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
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
                  onPressed: _checkStatusNow,
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('我已支付'),
                )),
                IconButton(
                  onPressed: () => _openLink(order.payUrl),
                  icon: const Icon(Icons.open_in_browser),
                  tooltip: '在浏览器打开',
                ),
              ]),
            ],
            const SizedBox(height: 12),
            Text(
              _paymentDone
                  ? '余额与充值记录已自动刷新'
                  : '二维码 15 分钟内有效 · 支付完成后余额自动刷新',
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

  Widget _buildStatusBanner(ColorScheme scheme) {
    final success = _paymentStatus == 'SUCCESS';
    final color = success ? scheme.primary : scheme.error;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Column(children: [
        Icon(success ? Icons.check_circle_outline : Icons.error_outline,
            size: 48, color: color),
        const SizedBox(height: 12),
        Text(success ? '支付成功' : '订单已关闭',
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(color: color, fontWeight: FontWeight.bold)),
      ]),
    );
  }
}
