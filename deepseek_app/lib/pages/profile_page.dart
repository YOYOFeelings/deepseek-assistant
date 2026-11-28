import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/deepseek_api.dart';
import '../core/api_exception.dart';
import '../core/app_colors.dart';
import '../core/service_locator.dart';
import '../widgets/account_sheet.dart';
import '../models/models.dart';

/// 我的页：账号信息、账号管理、数据连接说明、退出登录。
class ProfilePage extends StatefulWidget {
  final VoidCallback onLogout;

  const ProfilePage({super.key, required this.onLogout});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  UserProfile? _profile;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    try {
      final profile = await deepSeekApi.fetchCurrentUser();
      if (mounted) setState(() => _profile = profile);
    } on ApiException {
      // 账号信息不是核心流程，失败时保留空状态。
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openAccountManager() {
    final profile = _profile;
    if (profile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('账号信息尚未加载，请稍后再试')),
      );
      return;
    }
    AccountSheet.show(
      context,
      profile: profile,
      onManageDevices: () async {
        Navigator.pop(context);
        await _openOfficialSite();
      },
    );
  }

  Future<void> _openOfficialSite() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('退出后需重新在浏览器完成登录，确定吗？'),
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
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(
            onPressed: _loadProfile,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadProfile,
        child: ListView(
          padding: const EdgeInsets.all(AppStyles.pagePadding),
          children: [
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppColors.toppedUp,
                  foregroundColor: AppColors.onDark,
                  child: profile == null
                      ? const Icon(Icons.person)
                      : Text(profile.nickname.isEmpty
                          ? 'U'
                          : profile.nickname.substring(0, 1)),
                ),
                title: Text(profile?.nickname ?? (_isLoading ? '加载中...' : '未获取')),
                subtitle: Text(
                  profile == null
                      ? '点击查看账号管理'
                      : '${profile.phoneMasked} · '
                          '${profile.verified ? '已实名' : '未实名'}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openAccountManager,
              ),
            ),
            const SizedBox(height: AppStyles.itemGap),
            const Card(child: Column(children: [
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
            ])),
            const SizedBox(height: AppStyles.itemGap),
            Card(
              child: ListTile(
                leading: const Icon(Icons.logout, color: AppColors.danger),
                title: const Text('退出登录'),
                onTap: _confirmLogout,
              ),
            ),
            const SizedBox(height: AppStyles.itemGap),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('关于'),
                subtitle: Text('DeepSeek 助手 v1.0 · Material Design 3'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
