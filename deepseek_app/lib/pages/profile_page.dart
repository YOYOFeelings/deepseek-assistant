// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/service_locator.dart';
import '../models/models.dart';
import '../widgets/account_sheet.dart';
import '../widgets/skeleton.dart';
import '../widgets/update_dialog.dart';
import 'about_page.dart';
import 'legal_page.dart';
import 'logs_page.dart';
import 'settings_page.dart';

/// 我的页：账号信息、账号安全、协议、设置与退出登录。
///
/// 账号信息优先读本地缓存，进页面先显示上次的内容，再静默刷新；
/// 不再每次进来先空一块再填上，视觉上不会闪。
class ProfilePage extends StatefulWidget {
  final VoidCallback onLogout;

  const ProfilePage({super.key, required this.onLogout});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  UserProfile? _profile;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final cached = dataCache.profile;
    if (cached != null) {
      _profile = cached;
      _isLoading = false;
    }
    _loadProfile(silent: cached != null);
  }

  Future<void> _loadProfile({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final profile = await deepSeekApi.fetchCurrentUser();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _errorMessage = null;
      });
      await dataCache.saveProfile(profile);
    } on ApiException catch (e) {
      if (!mounted) return;
      // 有缓存就只提示一句，不把页面变成错误页。
      if (_profile != null) {
        appLog.warn('Profile', '账号信息刷新失败：${e.message}');
      } else {
        setState(() => _errorMessage = e.message);
      }
    } catch (e) {
      if (!mounted) return;
      appLog.error('Profile', '账号信息加载异常', e);
      if (_profile == null) setState(() => _errorMessage = '账号信息加载失败：$e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openAccountManager() {
    final profile = _profile;
    if (profile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('账号信息还没加载出来，稍等一下再点')),
      );
      return;
    }
    AccountSheet.show(
      context,
      profile: profile,
      onLoggedOut: widget.onLogout,
    );
  }

  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('将清除本机登录凭证、本地缓存和内嵌网页的登录状态，'
            '下次需要重新登录。确定退出吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await deepSeekApi.logout();
              widget.onLogout();
            },
            child: const Text('退出'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(
            onPressed: () => _loadProfile(silent: _profile != null),
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadProfile(silent: true),
        child: ListView(
          padding: const EdgeInsets.all(AppStyles.pagePadding),
          children: [
            _accountCard(),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppStyles.itemGap),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.policy_outlined),
                  title: const Text('服务协议与隐私政策'),
                  subtitle: const Text('官方原文内置，点击直接看'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(const LegalPage()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.devices_other_outlined),
                  title: const Text('登录设备与账号安全'),
                  subtitle: const Text('查看登录设备、注销设备、全部登出'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openAccountManager,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: const Text('运行日志'),
                  subtitle: Text('${appLog.entries.length} 条 · 排查异常用'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(const LogsPage()),
                ),
              ]),
            ),
            const SizedBox(height: AppStyles.itemGap),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('设置'),
                  subtitle: const Text('主题 · 下载线路 · 测速 · 自动更新'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(const SettingsPage()),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.system_update_alt),
                  title: const Text('检查更新'),
                  subtitle: const Text('从 GitHub Releases 获取最新版本'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => checkForUpdate(context, manual: true),
                ),
              ]),
            ),
            const SizedBox(height: AppStyles.itemGap),
            const Card(
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.cloud_done_outlined),
                  title: Text('数据连接'),
                  subtitle: Text('直连 DeepSeek 官方服务器 · 无需后端'),
                ),
                Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('登录凭证'),
                  subtitle: Text('加密保存在本机，不上传任何第三方'),
                ),
              ]),
            ),
            const SizedBox(height: AppStyles.itemGap),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('关于与开源许可'),
                  subtitle: const Text('项目地址 · 贡献者 · AGPL-3.0'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(const AboutPage()),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.copyright_outlined),
                  title: Text('版权所有者'),
                  subtitle: Text('YOYOFeelings · 2026'),
                ),
              ]),
            ),
            const SizedBox(height: AppStyles.itemGap),
            Card(
              child: ListTile(
                leading: const Icon(Icons.logout, color: AppColors.danger),
                title: const Text('退出登录'),
                onTap: _confirmLogout,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 整张卡都能点，包括头像和空白处。
  Widget _accountCard() {
    final profile = _profile;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openAccountManager,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 8, 18),
          child: Row(
            children: [
              _avatar(profile),
              const SizedBox(width: 14),
              Expanded(
                child: _isLoading && profile == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          ShimmerBlock(width: 120, height: 18),
                          SizedBox(height: 8),
                          ShimmerBlock(width: 168, height: 14),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile == null || profile.nickname.isEmpty
                                ? 'DeepSeek 账号'
                                : profile.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            profile == null
                                ? '点击查看账号信息'
                                : [
                                    if (profile.phoneMasked.isNotEmpty)
                                      profile.phoneMasked,
                                    if (profile.emailMasked.isNotEmpty)
                                      profile.emailMasked,
                                    profile.verified ? '已实名' : '未实名',
                                  ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '账号信息 · 登录设备',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
              ),
              const Icon(Icons.chevron_right),
              const SizedBox(width: 8),
            ],
          ),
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

  /// 有头像就加载，失败或没有就退回首字母。
  Widget _avatar(UserProfile? profile) {
    final scheme = Theme.of(context).colorScheme;
    final name = profile?.nickname ?? '';
    final fallback = CircleAvatar(
      radius: 28,
      backgroundColor: AppColors.toppedUp,
      foregroundColor: AppColors.onDark,
      child: Text(
        name.isEmpty ? 'D' : name.substring(0, 1),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
    );
    final url = profile?.avatarUrl ?? '';
    if (url.isEmpty) return fallback;
    return CircleAvatar(
      radius: 28,
      backgroundColor: scheme.surfaceContainerHighest,
      child: ClipOval(
        child: Image.network(
          url,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          headers: _avatarHeaders(),
          errorBuilder: (_, __, ___) => SizedBox(
            width: 56,
            height: 56,
            child: fallback,
          ),
        ),
      ),
    );
  }
}
