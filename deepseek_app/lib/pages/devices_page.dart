// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/service_locator.dart';
import '../core/web_session.dart';
import '../models/models.dart';
import '../widgets/skeleton.dart';

/// 登录设备管理：列出账号当前所有登录记录，可注销单个设备或一次性全部登出。
///
/// 接口与官方账号设置里的「登录设备」一致：
/// GET /auth_token/list、POST /auth_token/revoke、POST logout_all_sessions。
class DevicesPage extends StatefulWidget {
  /// 全部登出后回到登录页由上层处理。
  final VoidCallback onLoggedOut;

  const DevicesPage({super.key, required this.onLoggedOut});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<LoginDevice> _devices = [];
  bool _isLoading = true;
  String? _errorMessage;
  String? _busyToken;
  bool _loggingOutAll = false;

  @override
  void initState() {
    super.initState();
    // 有缓存先显示，避免每次进来都先空一片。
    final cached = dataCache.devices;
    if (cached != null) {
      _devices = cached;
      _isLoading = false;
    }
    _load(silent: cached != null);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final devices = await deepSeekApi.fetchLoginDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _errorMessage = null;
      });
      await dataCache.saveDevices(devices);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_devices.isEmpty) {
        setState(() => _errorMessage = e.message);
      }
      appLog.warn('Devices', '读取登录设备失败：${e.message}');
    } catch (e) {
      if (!mounted) return;
      appLog.error('Devices', '读取登录设备异常', e);
      if (_devices.isEmpty) {
        setState(() => _errorMessage = '读取登录设备失败：$e');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _revoke(LoginDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('注销该设备'),
        content: Text('注销后「${device.name.isEmpty ? '该设备' : device.name}」'
            '需要重新登录才能继续使用。确定注销吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('注销'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyToken = device.tokenId);
    try {
      await deepSeekApi.revokeLoginDevice(device.tokenId);
      if (!mounted) return;
      final remaining =
          _devices.where((d) => d.tokenId != device.tokenId).toList();
      setState(() => _devices = remaining);
      await dataCache.saveDevices(remaining);
      _toast('已注销该设备');
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('注销失败：$e');
    } finally {
      if (mounted) setState(() => _busyToken = null);
    }
  }

  Future<void> _logoutAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('登出所有设备'),
        content: const Text('所有设备上的登录状态都会失效，包括这台手机。'
            '之后需要在浏览器重新登录，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('全部登出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _loggingOutAll = true);
    try {
      await deepSeekApi.logoutAllSessions();
      await Future.wait(
          [deepSeekApi.logout(), dataCache.clear(), WebSession.clear()]);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onLoggedOut();
    } on ApiException catch (e) {
      _toast(e.message);
      if (mounted) setState(() => _loggingOutAll = false);
    } catch (e) {
      _toast('操作失败：$e');
      if (mounted) setState(() => _loggingOutAll = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录设备'),
        actions: [
          IconButton(
            onPressed:
                _isLoading ? null : () => _load(silent: _devices.isNotEmpty),
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(silent: true),
        child: ListView(
          padding: const EdgeInsets.all(AppStyles.pagePadding),
          children: [
            if (_isLoading)
              ..._buildSkeleton()
            else if (_errorMessage != null)
              _buildError()
            else if (_devices.isEmpty)
              _buildEmpty()
            else ...[
              Text(
                '共 ${_devices.length} 台设备保持登录状态',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppStyles.itemGap),
              for (final device in _devices)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
                  child: _deviceCard(device),
                ),
            ],
            const SizedBox(height: AppStyles.sectionGap),
            _logoutAllCard(),
            const SizedBox(height: AppStyles.itemGap),
            Text(
              '只注销不用的设备，账号被盗时优先用「登出所有设备」。'
              '改密码和绑定手机号需要去官方网页操作。',
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSkeleton() => [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppStyles.itemGap),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppStyles.cardPadding),
                child: Row(children: const [
                  ShimmerBlock(width: 40, height: 40, radius: 20),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBlock(width: 120, height: 15),
                        SizedBox(height: 8),
                        ShimmerBlock(width: 88, height: 12),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
      ];

  Widget _buildError() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Column(children: [
            Icon(Icons.devices_other_outlined,
                size: 40, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ]),
        ),
      );

  Widget _buildEmpty() => Card(
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.cardPadding),
          child: Text(
            '没有读到登录记录。官方有时会限制这类查询，可以稍后重试，'
            '或到官方网页的账号设置里查看。',
            style: TextStyle(
              height: 1.6,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );

  Widget _deviceCard(LoginDevice device) {
    final scheme = Theme.of(context).colorScheme;
    final busy = _busyToken == device.tokenId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: scheme.surfaceContainerHighest,
              child: Icon(
                _iconFor(device.osLabel),
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(
                        device.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (device.isCurrent) ...[
                      const SizedBox(width: 6),
                      _tag('本机', AppColors.chartPrimary),
                    ] else if (device.label.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      _tag(device.label, scheme.onSurfaceVariant),
                    ],
                  ]),
                  const SizedBox(height: 3),
                  Text(
                    [
                      device.osLabel,
                      if (device.createdAt.isNotEmpty)
                        '登录于 ${device.createdAt}',
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (device.isCurrent)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('当前', style: TextStyle(fontSize: 12)),
              )
            else if (busy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: M3Progress(size: 18, strokeWidth: 2),
              )
            else
              TextButton(
                onPressed: () => _revoke(device),
                child: const Text('注销'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: color)),
      );

  IconData _iconFor(String osLabel) {
    switch (osLabel) {
      case 'Android':
        return Icons.phone_android;
      case 'iOS':
      case 'iPadOS':
        return Icons.phone_iphone;
      case 'Windows':
      case 'macOS':
      case 'Linux':
      case 'HarmonyOS':
        return Icons.computer;
      case '网页端':
        return Icons.language;
      default:
        return Icons.devices_other;
    }
  }

  Widget _logoutAllCard() => Card(
        child: ListTile(
          leading: const Icon(Icons.logout, color: AppColors.danger),
          title: const Text('登出所有设备'),
          subtitle: const Text('所有登录状态立即失效，包括本机'),
          trailing: _loggingOutAll
              ? const M3Progress(size: 18, strokeWidth: 2)
              : const Icon(Icons.chevron_right),
          onTap: _loggingOutAll ? null : _logoutAll,
        ),
      );
}
