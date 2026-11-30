// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/app_prefs.dart';
import '../core/provenance.dart';
import '../core/service_locator.dart';
import '../core/update_service.dart';
import '../widgets/update_dialog.dart';
import 'logs_page.dart';

/// 设置页：外观、更新、下载线路与日志。
///
/// 下载线路特意做得比较显眼：国内直连 GitHub 经常几十 KB/s，
/// 换一条中转能差出十几倍，测速比让用户自己猜要靠谱。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _probing = false;
  List<ProxyProbe> _probes = const [];

  Future<void> _save(VoidCallback change) async {
    setState(change);
    await appPrefs.save();
  }

  Future<void> _probe() async {
    setState(() {
      _probing = true;
      _probes = const [];
    });
    final results = await updateService.speedTest();
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probes = results;
    });
    final best = results.where((r) => r.ok).toList();
    if (best.isNotEmpty && appPrefs.downloadProxy == 'auto') {
      appPrefs.bestProxy = best.first.proxy.id;
      await appPrefs.save();
    }
  }

  Future<void> _pickProxy() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('下载线路',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: const Icon(Icons.auto_mode),
              title: const Text('自动'),
              subtitle: const Text('使用测速选出的最快线路'),
              trailing: appPrefs.downloadProxy == 'auto'
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, 'auto'),
            ),
            for (final proxy in kDownloadProxies)
              ListTile(
                leading: Icon(proxy.isDirect ? Icons.public : Icons.swap_horiz),
                title: Text(proxy.name),
                subtitle: Text(proxy.note),
                trailing: appPrefs.downloadProxy == proxy.id
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, proxy.id),
              ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('自定义线路'),
              subtitle: Text(
                appPrefs.customProxy.isEmpty
                    ? '自己填一个加速前缀'
                    : appPrefs.customProxy,
              ),
              trailing: appPrefs.downloadProxy == 'custom'
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, 'custom'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == 'custom') {
      await _editCustomProxy();
      return;
    }
    await _save(() => appPrefs.downloadProxy = picked);
  }

  Future<void> _editCustomProxy() async {
    final controller = TextEditingController(text: appPrefs.customProxy);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义加速线路'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '填一个加速前缀，下载时会把 GitHub 地址直接拼在后面。\n'
              '例如 https://example.com/',
              style: TextStyle(fontSize: 12, height: 1.6),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '前缀地址',
                hintText: 'https://example.com/',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    await _save(() {
      appPrefs.customProxy = value;
      appPrefs.downloadProxy = value.isEmpty ? 'auto' : 'custom';
    });
  }

  String get _proxyLabel {
    switch (appPrefs.downloadProxy) {
      case 'auto':
        final best = kDownloadProxies.firstWhere(
          (p) => p.id == appPrefs.bestProxy,
          orElse: () => kDownloadProxies.first,
        );
        return '自动 · 当前 ${best.name}';
      case 'custom':
        return appPrefs.customProxy.isEmpty ? '自定义（未填写）' : appPrefs.customProxy;
      default:
        return kDownloadProxies
            .firstWhere(
              (p) => p.id == appPrefs.downloadProxy,
              orElse: () => kDownloadProxies.first,
            )
            .name;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(AppStyles.pagePadding),
        children: [
          _sectionTitle('外观', scheme),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('主题', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('跟随系统'),
                        icon: Icon(Icons.brightness_auto, size: 16),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('浅色'),
                        icon: Icon(Icons.light_mode, size: 16),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('深色'),
                        icon: Icon(Icons.dark_mode, size: 16),
                      ),
                    ],
                    selected: {themeModeNotifier.value},
                    onSelectionChanged: (value) {
                      themeModeNotifier.value = value.first;
                      appPrefs.themeMode = value.first;
                      appPrefs.save();
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text('导航栏', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'liquid',
                        label: Text('液态玻璃'),
                        icon: Icon(Icons.waves, size: 16),
                      ),
                      ButtonSegment(
                        value: 'glass',
                        label: Text('悬浮'),
                        icon: Icon(Icons.blur_on, size: 16),
                      ),
                      ButtonSegment(
                        value: 'standard',
                        label: Text('经典'),
                        icon: Icon(Icons.view_agenda_outlined, size: 16),
                      ),
                    ],
                    selected: {navBarStyleNotifier.value},
                    onSelectionChanged: (value) => _save(() {
                      appPrefs.navBarStyle = value.first;
                      navBarStyleNotifier.value = value.first;
                    }),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    switch (appPrefs.navBarStyle) {
                      'liquid' => '液态玻璃，胶囊可拖拽形变，随主题明暗适配',
                      'glass' => '悬浮玻璃，可长按拖拽停靠到任意边',
                      _ => '系统默认的 Material 底部栏',
                    },
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppStyles.sectionGap),
          _sectionTitle('更新', scheme),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('下载源', style: TextStyle(fontSize: 13)),
                      const SizedBox(height: 8),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'github',
                            label: Text('GitHub'),
                            icon: Icon(Icons.cloud_download_outlined, size: 16),
                          ),
                          ButtonSegment(
                            value: 'cnb',
                            label: Text('CNB'),
                            icon: Icon(Icons.rocket_launch_outlined, size: 16),
                          ),
                          ButtonSegment(
                            value: 'beta',
                            label: Text('测试版'),
                            icon: Icon(Icons.science_outlined, size: 16),
                          ),
                        ],
                        selected: {appPrefs.downloadSource},
                        onSelectionChanged: (v) => _save(() {
                          appPrefs.downloadSource = v.first;
                        }),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        switch (appPrefs.downloadSource) {
                          'cnb' => 'CNB 国内直连，速度更快，无需加速',
                          'beta' => '测试版：先体验最新改动，确认稳定后再发正式版',
                          _ => 'GitHub 可使用加速线路（仅 https）',
                        },
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.system_update_alt),
                  title: const Text('启动时检查更新'),
                  subtitle: Text('打开 App 时静默查一次 ${appPrefs.downloadSource == 'cnb' ? 'CNB' : 'GitHub'} 最新版本'),
                  value: appPrefs.autoCheckUpdate,
                  onChanged: (value) =>
                      _save(() => appPrefs.autoCheckUpdate = value),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.refresh),
                  title: const Text('立即检查更新'),
                  subtitle: Text('当前版本 ${Provenance.appVersion}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => checkForUpdate(context, manual: true),
                ),
                // 以下加速相关项仅 GitHub 源有意义，CNB 直连无需加速。
                if (appPrefs.downloadSource == 'github') ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.route_outlined),
                    title: const Text('下载线路'),
                    subtitle: Text(_proxyLabel),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _pickProxy,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.vpn_lock_outlined),
                    title: const Text('检查更新也走加速'),
                    subtitle: const Text('直连 api.github.com 超时时自动换中转'),
                    value: appPrefs.proxyForApi,
                    onChanged: (value) =>
                        _save(() => appPrefs.proxyForApi = value),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.speed),
                    title: const Text('线路测速'),
                    subtitle: const Text('按实际下载速度排序，自动选最快的一条'),
                    trailing: _probing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow),
                    onTap: _probing ? null : _probe,
                  ),
                ],
                if (_probes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      children: [
                        for (final probe in _probes)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Icon(
                                  probe.ok
                                      ? Icons.check_circle_outline
                                      : Icons.cancel_outlined,
                                  size: 13,
                                  color: probe.ok
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    probe.proxy.name,
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                                Text(
                                  probe.speedLabel,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: probe.ok
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppStyles.sectionGap),
          _sectionTitle('诊断', scheme),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: const Text('运行日志'),
                  subtitle: Text('${appLog.entries.length} 条 · '
                      '接口异常、空响应都会记在这里'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const LogsPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('清除本地缓存'),
                  subtitle: const Text('不会退出登录，下次进入会重新拉取'),
                  onTap: () async {
                    await dataCache.clear();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('本地缓存已清除')),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppStyles.sectionGap),
          Center(
            child: Text(
              '${Provenance.appName} ${Provenance.appVersion}\n'
              '${Provenance.licenseId} · ${Provenance.ownerDisplay}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                height: 1.7,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, ColorScheme scheme) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
            letterSpacing: 0.4,
          ),
        ),
      );
}
