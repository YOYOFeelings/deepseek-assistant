// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../models/models.dart';

/// 账号管理弹窗，字段全部来自真实接口，缺失的显示未获取。
class AccountSheet extends StatelessWidget {
  final UserProfile profile;
  final VoidCallback onManageDevices;

  const AccountSheet({
    super.key,
    required this.profile,
    required this.onManageDevices,
  });

  static void show(
    BuildContext context, {
    required UserProfile profile,
    required VoidCallback onManageDevices,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AccountSheet(
        profile: profile,
        onManageDevices: onManageDevices,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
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
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                _row('用户名', profile.nickname),
                _divider(),
                _row('邮箱', profile.emailMasked),
                _divider(),
                _row(
                  '手机号码',
                  profile.areaCode.isNotEmpty && profile.phoneMasked.isNotEmpty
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
            child: ListTile(
              leading: const Icon(Icons.devices_other_outlined),
              title: const Text('登录设备管理'),
              subtitle: const Text('在官方网页查看与管理已登录设备'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: onManageDevices,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '微信绑定状态接口未提供，请在官方网页账号设置中查看',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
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
