// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// 公告接口地址。网络优先拉取，失败时回退本地缓存或内置公告。
///
/// 使用仓库内公开的 announcements.json，经 CNB raw 端点匿名读取，
/// 与 version.json 同一套 CDN，无需登录、无需后端。更新公告只改仓库文件即可。
const String announcementUrl =
    'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/git/raw/main/announcements.json?raw=1';

/// 全局公告版本号。仓库检测到公告有变化时自增，页面据此提示用户。
final ValueNotifier<int> announcementRevision = ValueNotifier<int>(0);

/// 单条公告。
///
/// [markdown] 保留服务端原文，摘要由客户端按需截取，避免接口重复传字段。
class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.category,
    required this.publishedAt,
    required this.markdown,
    this.important = false,
  });

  final String id;
  final String title;
  final String category;
  final DateTime publishedAt;
  final String markdown;
  final bool important;

  /// 列表态摘要：去掉 Markdown 标记后取前 60 字，超长加省略号。
  String get summary {
    final plain = markdown
        .replaceAll('**', '')
        .replaceAll('`', '')
        .replaceAll(RegExp(r'^\s*[-#]+\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (plain.length <= _summaryLength) return plain;
    return '${plain.substring(0, _summaryLength)}$_summaryEllipsis';
  }

  static const int _summaryLength = 60;
  static const String _summaryEllipsis = '…';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'publishedAt': publishedAt.toIso8601String(),
        'markdown': markdown,
        'important': important,
      };

  factory Announcement.fromJson(Map<String, dynamic> json) => Announcement(
        id: '${json['id'] ?? ''}',
        title: '${json['title'] ?? ''}',
        category: '${json['category'] ?? ''}',
        publishedAt:
            DateTime.tryParse('${json['publishedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        markdown: '${json['markdown'] ?? ''}',
        important: json['important'] == true || json['important'] == 'true',
      );
}

/// 公告仓库：网络优先，缓存与内置公告兜底，保证断网也能看到历史消息。
class AnnouncementRepository {
  AnnouncementRepository({
    http.Client? client,
    FlutterSecureStorage? storage,
  })  : _client = client ?? http.Client(),
        _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final http.Client _client;
  final FlutterSecureStorage _storage;

  static const String _cacheKey = 'cache_announcements_v1';
  static const Duration _networkTimeout = Duration(seconds: 8);
  static const String _jsonAccept = 'application/json';
  static const String _dataField = 'data';
  static const String _signatureSeparator = '|';

  String? _lastSignature;
  bool _usedFallback = false;

  /// 本次加载是否走了缓存或内置数据，页面据此显示离线提示。
  bool get isOfflineSnapshot => _usedFallback;

  Future<List<Announcement>> load() async {
    final cached = await _readCache();

    if (announcementUrl.isNotEmpty) {
      try {
        final response = await _client
            .get(
              Uri.parse(announcementUrl),
              headers: <String, String>{'Accept': _jsonAccept},
            )
            .timeout(_networkTimeout);
        if (response.statusCode == _okStatusCode) {
          final remote = _parseList(jsonDecode(response.body));
          if (remote.isNotEmpty) {
            final sorted = _sort(remote);
            _usedFallback = false;
            await _writeCache(sorted);
            _notifyIfChanged(sorted);
            return sorted;
          }
        }
      } catch (_) {
        // 断网、超时、解析失败都走下面的缓存兜底。
      }
    }

    _usedFallback = true;
    final fallback = _sort(cached ?? _builtIn);
    _notifyIfChanged(fallback);
    return fallback;
  }

  static const int _okStatusCode = 200;

  /// 兼容裸数组与 `{"data": [...]}` 两种常见响应结构。
  List<Announcement> _parseList(dynamic decoded) {
    final source = decoded is Map ? decoded[_dataField] : decoded;
    if (source is! List) return const <Announcement>[];
    return source
        .whereType<Map>()
        .map((item) => Announcement.fromJson(Map<String, dynamic>.from(item)))
        .where((item) => item.id.isNotEmpty && item.title.isNotEmpty)
        .toList();
  }

  /// 重要公告置顶，同档内按发布时间倒序。
  List<Announcement> _sort(List<Announcement> items) {
    final sorted = List<Announcement>.from(items);
    sorted.sort((a, b) {
      if (a.important != b.important) return a.important ? -1 : 1;
      return b.publishedAt.compareTo(a.publishedAt);
    });
    return sorted;
  }

  Future<List<Announcement>?> _readCache() async {
    try {
      final raw = await _storage.read(key: _cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      final parsed = _parseList(decoded);
      return parsed.isEmpty ? null : parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(List<Announcement> items) async {
    try {
      await _storage.write(
        key: _cacheKey,
        value: jsonEncode(items.map((item) => item.toJson()).toList()),
      );
    } catch (_) {
      // 缓存写失败不影响本次展示。
    }
  }

  /// 首次加载只记录基线，后续内容变化才通知，避免刚进页面就提示「有新公告」。
  void _notifyIfChanged(List<Announcement> items) {
    final signature = items
        .map((item) => '${item.id}$_signatureSeparator${item.publishedAt.toIso8601String()}')
        .join(_signatureSeparator);
    if (_lastSignature == null) {
      _lastSignature = signature;
      return;
    }
    if (_lastSignature == signature) return;
    _lastSignature = signature;
    announcementRevision.value++;
  }

  /// 内置公告：带分类、版本号与日期，重要公告排在最前。
  static final List<Announcement> _builtIn = <Announcement>[
    Announcement(
      id: '2026-11-30-beta-channel',
      title: '测试版通道上线：先测试再发正式版',
      category: '更新',
      publishedAt: DateTime(2026, 11, 30),
      important: true,
      markdown: '''
## 测试版通道说明

从本次更新起，采用「**测试版先行、确认稳定后再发正式版**」的发布流程。

- 设置 → 下载源 → **测试版（Beta）**：优先体验最新改动
- 测试版确认无问题后，才会同步到**正式版**通道
- 想回到稳定版本，切回 **CNB / GitHub** 正式源即可

### 反馈
测试中发现任何问题，请带上「我的 → 设置 → 运行日志」通过仓库 Issue 反馈。
''',
    ),
    Announcement(
      id: '2026-11-30-v208',
      title: 'Deepseek KRY v2.0.8 发布',
      category: '更新',
      publishedAt: DateTime(2026, 11, 30),
      important: true,
      markdown: '''
## v2.0.8 更新说明

紧急修复两个影响使用的问题，建议所有 v2.0.7 用户升级。

- **修复充值下单失败**：v2.0.7 把金额写成 `50.00` 导致官方拒绝（`INVALID_AMOUNT`），现改回官方要求的**整数元**，充值恢复正常
- **修复检查更新失败**：CNB 的 Releases 接口需登录，匿名检查一直报 401；现改为读取公开版本清单，无需登录即可检查更新
''',
    ),
    Announcement(
      id: '2026-11-30-v207',
      title: 'Deepseek KRY v2.0.7 发布',
      category: '更新',
      publishedAt: DateTime(2026, 11, 30),
      important: true,
      markdown: '''
## v2.0.7 更新说明

本次集中修复登录、支付与下载体验，并新增多项界面与隐私能力，建议升级。

- 修复支付页**二维码与支付状态**获取异常，支持下单后自动确认到账
- 修复网页已登录但客户端拿不到登录态的问题，登录更稳定
- 下载支持 GitHub / CNB 双线路，**5 线程加速**，已完成的安装包自动复用并在安装后清理
- 新增悬浮**液态玻璃导航栏**，可在设置里切换主题与栏样式
- 公告支持 Markdown 渲染，日志上限提升到 3000 行并分离请求日志
- 新增证书合法性校验，拦截自签名证书，**防止被抓包**

### 升级方式
在应用内「我的 → 设置 → 检查更新」下载安装，或从 Releases 获取。
''',
    ),
    Announcement(
      id: '2026-11-28-v206',
      title: 'Deepseek KRY v2.0.6 正式发布',
      category: '更新',
      publishedAt: DateTime(2026, 11, 28),
      important: true,
      markdown: '''
## v2.0.6 更新说明

本次版本围绕稳定性与登录体验做了集中优化，建议所有用户升级。

- 修复弱网环境下偶发的登录态失效问题
- 优化概览页首屏加载，**冷启动速度提升约 30%**
- 新增设备列表的 `最后活跃时间` 展示

### 升级方式
在应用内「关于」页面检查更新，或从 Releases 下载安装包。
''',
    ),
    Announcement(
      id: '2026-11-20-security',
      title: '关于账号安全与验证码的提醒',
      category: '安全提示',
      publishedAt: DateTime(2026, 11, 20),
      important: true,
      markdown: '''
## 账号安全提醒

近期发现少量用户反馈收到仿冒的验证码短信。请注意：

- 官方不会通过短信或电话索取你的**登录密码**与 `API Key`
- 验证码仅在登录页输入，不要转发给任何人
- 如发现异常登录，请立即在「设备」页移除陌生设备

### 反馈渠道
如仍有疑问，请通过仓库 Issue 反馈，维护者会尽快回复。
''',
    ),
    Announcement(
      id: '2026-11-12-event',
      title: '冬季回馈活动：专业版额度加赠',
      category: '活动',
      publishedAt: DateTime(2026, 11, 12),
      important: false,
      markdown: '''
## 冬季回馈活动

活动时间：2026 年 11 月 12 日至 12 月 12 日。

- 活动期间充值**任意档位**，额外赠送 10% 额度
- 赠送额度实时到账，可在概览页查看
- 每个账号活动期间最多享受 `3` 次

详情见充值页说明，额度到账时间以页面提示为准。
''',
    ),
    Announcement(
      id: '2026-10-30-v205',
      title: 'v2.0.5 维护公告：接口兼容调整',
      category: '更新',
      publishedAt: DateTime(2026, 10, 30),
      important: false,
      markdown: '''
## v2.0.5 维护公告

为适配服务端接口调整，客户端已完成兼容改造。

- 统一请求超时与重试策略，减少 `请求失败` 提示
- 修复部分机型深色模式下文字对比度不足
- 优化日志页的**导出与清理**流程

### 影响范围
使用 v2.0.4 及更早版本的用户可能无法正常加载用量数据，请尽快升级。
''',
    ),
  ];
}
