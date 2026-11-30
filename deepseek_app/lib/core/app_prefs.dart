// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_log.dart';
import '../widgets/glass_nav_bar.dart';

/// 本地偏好设置。
///
/// 放在加密存储里，和缓存共用一套介质，省掉一个依赖；
/// 数据量极小，读写都在内存里做，页面直接同步读取不会卡。
class AppPrefs {
  AppPrefs._();

  static final AppPrefs instance = AppPrefs._();

  static const String _key = 'app_prefs_v2';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// 启动时自动检查 GitHub 新版本。
  bool autoCheckUpdate = true;

  /// 下载源：github（GitHub Releases，可用加速）/ cnb（CNB Releases，直连不加速）。
  /// 默认 GitHub，保持原有行为。
  String downloadSource = 'github';

  /// 下载线路：auto（测速选最快）/ direct（直连 GitHub）/ 代理 id。
  /// 仅当下载源为 github 时生效；CNB 源不走代理。
  String downloadProxy = 'auto';

  /// 用户自定义代理模板，必须以 https:// 开头。
  ///
  /// 支持两种写法：
  /// - 前缀式：`https://gh-proxy.com/` → 拼成 `前缀+原地址`；
  /// - 模板式：`https://proxy.example.com/fetch?url={url}` → 把 `{url}` 替换成原地址。
  /// 非 https 的地址会被拒绝，避免明文下载被篡改。
  String customProxy = '';

  /// 上次测速选出的最快线路。下载线路为 auto 时用它。
  String bestProxy = 'direct';

  /// 检查更新是否也走代理。国内直连 api.github.com 经常超时。
  bool proxyForApi = true;

  ThemeMode themeMode = ThemeMode.system;

  /// 导航栏样式：
  /// - liquid（默认）：flutter_liquid_glass_kit 的液态玻璃，胶囊跟手拖拽形变；
  /// - glass：项目自研悬浮玻璃，支持四边停靠与长按拖拽换边；
  /// - standard：Material 3 系统底部栏。
  /// 默认值随大版本更新为 liquid，设置页可随时切回另两种。
  String navBarStyle = 'liquid';

  /// 悬浮导航栏停靠位置（底部/左/右/顶 + 沿边偏移），长按拖拽后保存。
  /// 仅 glass 样式使用；liquid 固定在底部。
  GlassNavPosition navBarPosition = GlassNavPosition.defaultPosition;

  static const String _navStandard = 'standard';
  static const String _navGlass = 'glass';
  static const String _navLiquid = 'liquid';

  /// 匿名设备标识，登录接口需要。只在本地生成，不含任何硬件信息。
  String deviceId = '';

  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw);
        if (map is Map) {
          autoCheckUpdate = map['autoCheckUpdate'] != false;
          downloadSource = (map['downloadSource'] as String?) ?? 'github';
          downloadProxy = (map['downloadProxy'] as String?) ?? 'auto';
          customProxy = (map['customProxy'] as String?) ?? '';
          bestProxy = (map['bestProxy'] as String?) ?? 'direct';
          proxyForApi = map['proxyForApi'] != false;
          themeMode = _parseTheme(map['themeMode']);
          navBarStyle = _parseNavBarStyle(map['navBarStyle']);
          navBarPosition = GlassNavPosition.fromJson(
            map['navBarPosition'] as Map<dynamic, dynamic>?,
          );
          deviceId = (map['deviceId'] as String?) ?? '';
        }
      }
    } catch (e) {
      appLog.warn('Prefs', '读取设置失败，使用默认值', e);
    }
    themeModeNotifier.value = themeMode;
    navBarStyleNotifier.value = navBarStyle;
    if (deviceId.isEmpty) {
      deviceId = _newDeviceId();
      await save();
    }
  }

  ThemeMode _parseTheme(dynamic value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String get themeName {
    switch (themeMode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  String _parseNavBarStyle(dynamic value) {
    if (value == _navStandard) return _navStandard;
    if (value == _navGlass) return _navGlass;
    return _navLiquid;
  }

  String _newDeviceId() {
    const hex = '0123456789abcdef';
    final random = Random.secure();
    return List.generate(32, (_) => hex[random.nextInt(16)]).join();
  }

  Future<void> save() async {
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'autoCheckUpdate': autoCheckUpdate,
          'downloadSource': downloadSource,
          'downloadProxy': downloadProxy,
          'customProxy': customProxy,
          'bestProxy': bestProxy,
          'proxyForApi': proxyForApi,
          'themeMode': themeName,
          'navBarStyle': navBarStyle,
          'navBarPosition': navBarPosition.toJson(),
          'deviceId': deviceId,
        }),
      );
    } catch (e) {
      appLog.warn('Prefs', '保存设置失败', e);
    }
  }

  /// 退出登录不清设置，只清账号相关数据。
  Future<void> resetDownloadSettings() async {
    downloadProxy = 'auto';
    customProxy = '';
    bestProxy = 'direct';
    proxyForApi = true;
    await save();
  }
}

/// 全局入口。
AppPrefs get appPrefs => AppPrefs.instance;

/// 主题模式。设置页改这里，根节点监听后立即换肤，不需要重启。
final ValueNotifier<ThemeMode> themeModeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.system);

/// 导航栏样式。设置页改这里，主页壳监听后立即切换，不需要重启。
final ValueNotifier<String> navBarStyleNotifier =
    ValueNotifier<String>('liquid');
