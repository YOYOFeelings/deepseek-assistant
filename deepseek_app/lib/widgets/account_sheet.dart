// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../pages/devices_page.dart';
import '../pages/legal_page.dart';

/// 账号管理弹窗，字段全部来自真实接口，缺失的显示未获取。
class AccountSheet extends StatelessWidget {
  final UserProfile profile;

  /// 登出所有设备后要把外层也切回登录页。
  final VoidCallback onLoggedOut;

  /// 退出本机登录（只影响这台设备），切回登录页。
  final VoidCallback onLogout;

  const AccountSheet({
    super.key,
    required this.profile,
    required this.onLoggedOut,
    required this.onLogout,
  });

  static void show(
    BuildContext context, {
    required UserProfile profile,
    required VoidCallback onLoggedOut,
    required VoidCallback onLogout,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AccountSheet(
        profile: profile,
        onLoggedOut: onLoggedOut,
        onLogout: onLogout,
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('将清除本机登录凭证并回到登录页，确定退出吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await deepSeekApi.logout();
    if (!context.mounted) return;
    Navigator.pop(context);
    onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('账号管理', style: theme.textTheme.titleLarge),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _profileHeader(context),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  _row('用户名', profile.nickname),
                  _divider(),
                  _row('邮箱', profile.emailMasked),
                  _divider(),
                  _row(
                    '手机号码',
                    profile.areaCode.isNotEmpty &&
                            profile.phoneMasked.isNotEmpty
                        ? '+${profile.areaCode} ${profile.phoneMasked}'
                        : profile.phoneMasked,
                  ),
                  _divider(),
                  _row(
                    '实名认证',
                    profile.verified ? '已认证' : '未认证',
                    valueColor: profile.verified ? AppColors.granted : null,
                  ),
                  if (profile.verified) ...[
                    _divider(),
                    _row('实名姓名', profile.realNameMasked),
                    _divider(),
                    _row('证件号码', profile.idCardMasked),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.devices_other_outlined),
                  title: const Text('登录设备管理'),
                  subtitle: const Text('查看已登录设备，注销单个或全部登出'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DevicesPage(onLoggedOut: onLoggedOut),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.policy_outlined),
                  title: const Text('服务协议与隐私政策'),
                  subtitle: const Text('官方原文，内置可直接查看'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const LegalPage(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout, color: AppColors.danger),
                  title: const Text('退出登录'),
                  subtitle: const Text('只退出本机，不影响其它设备'),
                  onTap: () => _confirmLogout(context),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(
              '登出所有设备会让所有登录状态失效，包括这台手机。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        _avatar(context, 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.nickname.isEmpty ? 'DeepSeek 账号' : profile.nickname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (profile.phoneMasked.isNotEmpty) profile.phoneMasked,
                  profile.verified ? '已实名' : '未实名',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 头像加载失败就退回首字母，不让这里空一块。
  Widget _avatar(BuildContext context, double radius) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.toppedUp,
      foregroundColor: AppColors.onDark,
      child: Text(
        profile.nickname.isEmpty ? 'D' : profile.nickname.substring(0, 1),
        style: TextStyle(fontSize: radius * 0.8),
      ),
    );
    if (profile.avatarUrl.isEmpty) return fallback;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.surfaceContainerHighest,
      child: ClipOval(
        child: Image.network(
          profile.avatarUrl,
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          headers: _avatarHeaders(),
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }

  Map<String, String>? _avatarHeaders() {
    final token = deepSeekApi.token;
    return token == null || token.isEmpty
        ? null
        : {'Authorization': 'Bearer $token'};
  }

  Widget _row(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value.isEmpty ? '未获取' : value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: valueColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() => const Divider(height: 1, indent: 16, endIndent: 16);
}
