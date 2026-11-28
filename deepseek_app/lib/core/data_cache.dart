// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/models.dart';
import 'token_store.dart';

/// 概览页缓存快照。
class OverviewSnapshot {
  final Balance balance;
  final UserProfile profile;
  final List<KeyUsageGroup> usageGroups;

  /// 本次用量覆盖到的模型，用于在概览页标注。
  final List<String> models;

  /// 这份用量对应的统计范围。切换范围后旧快照仍保留，
  /// 但只有范围一致时才会直接用，避免把 7 天的数字显示成「今天」。
  final UsageRange period;
  final DateTime savedAt;

  const OverviewSnapshot({
    required this.balance,
    required this.profile,
    required this.usageGroups,
    required this.period,
    this.models = const [],
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
        'balance': balance.toJson(),
        'profile': profile.toJson(),
        'usageGroups': usageGroups.map((g) => g.toJson()).toList(),
        'models': models,
        'period': period.toJson(),
        'savedAt': savedAt.toIso8601String(),
      };

  factory OverviewSnapshot.fromJson(Map<String, dynamic> j) => OverviewSnapshot(
        balance:
            Balance.fromJson(Map<String, dynamic>.from(j['balance'] ?? {})),
        profile:
            UserProfile.fromJson(Map<String, dynamic>.from(j['profile'] ?? {})),
        usageGroups: (j['usageGroups'] as List?)
                ?.whereType<Map>()
                .map(
                    (g) => KeyUsageGroup.fromJson(Map<String, dynamic>.from(g)))
                .toList() ??
            [],
        period: j['period'] is Map
            ? UsageRange.fromJson(Map<String, dynamic>.from(j['period']))
            : const UsageRange(UsagePreset.last7),
        models: (j['models'] as List?)
                ?.map((m) => '$m')
                .where((m) => m.isNotEmpty)
                .toList() ??
            [],
        savedAt: DateTime.tryParse((j['savedAt'] as String?) ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// 本地数据缓存。
///
/// 用 Keystore 加密的 secure storage 持久化，启动时预读到内存；
/// 页面优先展示缓存，再在后台静默刷新，避免每次进入都走骨架屏。
/// 缓存按账号 token 尾号隔离，换账号自动失效。
class DataCache {
  DataCache({TokenStore? tokenStore})
      : _tokenStore = tokenStore ?? TokenStore(),
        _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true),
        );

  final TokenStore _tokenStore;
  final FlutterSecureStorage _storage;

  static const _keyOverview = 'cache_overview_v1';
  static const _keyApiKeys = 'cache_api_keys_v1';
  static const _keyBilling = 'cache_billing_v1';
  static const _keyDevices = 'cache_devices_v1';
  static const _keyProfile = 'cache_profile_v1';

  String? _account;
  OverviewSnapshot? _overview;
  List<ApiKeyInfo>? _apiKeys;
  List<BillingRecord>? _billing;
  List<LoginDevice>? _devices;
  UserProfile? _profile;

  OverviewSnapshot? get overview => _overview;
  List<ApiKeyInfo>? get apiKeys => _apiKeys;
  List<BillingRecord>? get billing => _billing;
  List<LoginDevice>? get devices => _devices;

  /// 账号信息优先用独立缓存，没有就退回概览快照里的那份。
  UserProfile? get profile => _profile ?? _overview?.profile;

  /// 用 token 尾号区分账号，换账号后缓存自动失效。
  Future<String> _currentAccount() async {
    final token = await _tokenStore.read();
    return (token != null && token.length > 8)
        ? token.substring(token.length - 8)
        : (token ?? '');
  }

  /// App 启动时调用一次，预读缓存到内存。
  Future<void> init() async {
    _account = await _currentAccount();

    _overview = await _readSnapshot(_keyOverview, (map) {
      if (map['account'] != _account) return null;
      return OverviewSnapshot.fromJson(
          Map<String, dynamic>.from(map['data'] ?? {}));
    });

    final keysMap = await _readMap(_keyApiKeys);
    if (keysMap != null && keysMap['account'] == _account) {
      _apiKeys = (keysMap['data'] as List?)
              ?.whereType<Map>()
              .map((k) => ApiKeyInfo.fromJson(Map<String, dynamic>.from(k)))
              .toList() ??
          [];
    }

    final billingMap = await _readMap(_keyBilling);
    if (billingMap != null && billingMap['account'] == _account) {
      _billing = (billingMap['data'] as List?)
              ?.whereType<Map>()
              .map((r) => BillingRecord.fromJson(Map<String, dynamic>.from(r)))
              .toList() ??
          [];
    }

    final devicesMap = await _readMap(_keyDevices);
    if (devicesMap != null && devicesMap['account'] == _account) {
      _devices = (devicesMap['data'] as List?)
              ?.whereType<Map>()
              .map((d) => LoginDevice.fromJson(Map<String, dynamic>.from(d)))
              .toList() ??
          [];
    }

    final profileMap = await _readMap(_keyProfile);
    if (profileMap != null && profileMap['account'] == _account) {
      final data = profileMap['data'];
      if (data is Map) {
        _profile = UserProfile.fromJson(Map<String, dynamic>.from(data));
      }
    }
  }

  Future<Map<String, dynamic>?> _readMap(String key) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<T?> _readSnapshot<T>(
    String key,
    T? Function(Map<String, dynamic>) parse,
  ) async {
    final map = await _readMap(key);
    if (map == null) return null;
    try {
      return parse(map);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveOverview(
    Balance balance,
    UserProfile profile,
    List<KeyUsageGroup> usageGroups,
    UsageRange period, {
    List<String> models = const [],
  }) async {
    final snapshot = OverviewSnapshot(
      balance: balance,
      profile: profile,
      usageGroups: List<KeyUsageGroup>.from(usageGroups),
      period: period,
      models: List<String>.from(models),
      savedAt: DateTime.now(),
    );
    _overview = snapshot;
    _profile = profile;
    await _write(_keyOverview, {
      'account': await _currentAccount(),
      'data': snapshot.toJson(),
    });
  }

  Future<void> saveBilling(List<BillingRecord> records) async {
    _billing = List<BillingRecord>.from(records);
    await _write(_keyBilling, {
      'account': await _currentAccount(),
      'data': records.map((r) => r.toJson()).toList(),
    });
  }

  Future<void> saveDevices(List<LoginDevice> devices) async {
    _devices = List<LoginDevice>.from(devices);
    await _write(_keyDevices, {
      'account': await _currentAccount(),
      'data': devices.map((d) => d.toJson()).toList(),
    });
  }

  Future<void> saveProfile(UserProfile profile) async {
    _profile = profile;
    await _write(_keyProfile, {
      'account': await _currentAccount(),
      'data': profile.toJson(),
    });
  }

  Future<void> saveApiKeys(List<ApiKeyInfo> keys) async {
    _apiKeys = List<ApiKeyInfo>.from(keys);
    await _write(_keyApiKeys, {
      'account': await _currentAccount(),
      'data': keys.map((k) => k.toJson()).toList(),
    });
  }

  Future<void> _write(String key, Map<String, dynamic> value) async {
    try {
      await _storage.write(key: key, value: jsonEncode(value));
    } catch (_) {
      // 缓存写入失败不影响主流程。
    }
  }

  /// 退出登录或切换账号时清空，避免串号。
  Future<void> clear() async {
    _overview = null;
    _apiKeys = null;
    _billing = null;
    _devices = null;
    _profile = null;
    await Future.wait([
      _storage.delete(key: _keyOverview),
      _storage.delete(key: _keyApiKeys),
      _storage.delete(key: _keyBilling),
      _storage.delete(key: _keyDevices),
      _storage.delete(key: _keyProfile),
    ]);
  }
}
