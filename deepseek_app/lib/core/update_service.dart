// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/github_api.dart';
import 'app_log.dart';
import 'app_prefs.dart';
import 'provenance.dart';

/// 一条下载线路。
///
/// [prefix] 为空表示直连 GitHub；否则把原始地址拼在后面。
/// 这些是社区常用的 GitHub 加速入口，失效很常见，所以界面上必须能测速、
/// 能手动换线，代码里也要允许自定义。
class DownloadProxy {
  final String id;
  final String name;
  final String prefix;
  final String note;

  const DownloadProxy({
    required this.id,
    required this.name,
    required this.prefix,
    this.note = '',
  });

  bool get isDirect => prefix.isEmpty;

  /// 把原始下载链接套上线路。
  ///
  /// 支持两种模板：
  /// - `{url}` 占位符：`https://proxy/?url={url}` → 替换占位符；
  /// - 前缀式：`https://gh-proxy.com/` → 拼在前面。
  /// 加速地址必须是 https，避免明文下载被中间人篡改。
  String wrap(String url) {
    if (isDirect) return url;
    if (prefix.contains('{url}')) {
      final wrapped = prefix.replaceAll('{url}', url);
      return wrapped.startsWith('https://') ? wrapped : url;
    }
    if (!prefix.startsWith('https://')) return url;
    return '$prefix$url';
  }
}

/// 内置线路。测速会自动筛掉挂掉的那些。
const List<DownloadProxy> kDownloadProxies = [
  DownloadProxy(
    id: 'direct',
    name: '直连 GitHub',
    prefix: '',
    note: '不走中转，海外网络最快',
  ),
  DownloadProxy(
    id: 'ghproxy',
    name: 'gh-proxy',
    prefix: 'https://gh-proxy.com/',
    note: '老牌公共加速',
  ),
  DownloadProxy(
    id: 'ghfast',
    name: 'ghfast',
    prefix: 'https://ghfast.top/',
    note: '国内节点较多',
  ),
  DownloadProxy(
    id: 'ghproxy-net',
    name: 'ghproxy.net',
    prefix: 'https://ghproxy.net/',
    note: '支持 Release 大文件',
  ),
  DownloadProxy(
    id: 'llkk',
    name: 'gh.llkk.cc',
    prefix: 'https://gh.llkk.cc/',
    note: '移动网络下较稳',
  ),
  DownloadProxy(
    id: 'moeyy',
    name: 'github.moeyy.xyz',
    prefix: 'https://github.moeyy.xyz/',
    note: '社区维护',
  ),
  DownloadProxy(
    id: 'ghproxy-cn',
    name: 'ghproxy.cn',
    prefix: 'https://ghproxy.cn/',
    note: '备用线路',
  ),
  DownloadProxy(
    id: 'ghps',
    name: 'ghps.cc',
    prefix: 'https://ghps.cc/',
    note: '支持断点续传',
  ),
  DownloadProxy(
    id: 'gitmirror',
    name: 'hub.gitmirror.com',
    prefix: 'https://hub.gitmirror.com/',
    note: '老牌镜像',
  ),
  DownloadProxy(
    id: 'ddlc',
    name: 'gh.ddlc.top',
    prefix: 'https://gh.ddlc.top/',
    note: '备用线路',
  ),
  DownloadProxy(
    id: 'gitproxy',
    name: 'gitproxy.click',
    prefix: 'https://gitproxy.click/',
    note: '备用线路',
  ),
  DownloadProxy(
    id: 'ghproxy-cc',
    name: 'ghproxy.cc',
    prefix: 'https://ghproxy.cc/',
    note: '备用线路',
  ),
];

/// 测速结果。
class ProxyProbe {
  final DownloadProxy proxy;
  final bool ok;
  final int latencyMs;
  final int speedKbps;
  final String error;

  const ProxyProbe({
    required this.proxy,
    required this.ok,
    required this.latencyMs,
    required this.speedKbps,
    required this.error,
  });

  String get speedLabel {
    if (!ok) return error.isEmpty ? '不可用' : error;
    if (speedKbps <= 0) return '${latencyMs}ms';
    if (speedKbps >= 1024) {
      return '${(speedKbps / 1024).toStringAsFixed(1)} MB/s';
    }
    return '$speedKbps KB/s';
  }
}

/// GitHub 最新版本。
class ReleaseInfo {
  final String tag;
  final String name;
  final String notes;
  final String htmlUrl;
  final String apkName;
  final String apkUrl;
  final int apkSize;

  /// 安装包的 SHA-256 摘要（version.json 里提供），用于校验下载完整性。
  final String apkSha256;
  final DateTime publishedAt;

  const ReleaseInfo({
    required this.tag,
    required this.name,
    required this.notes,
    required this.htmlUrl,
    required this.apkName,
    required this.apkUrl,
    required this.apkSize,
    this.apkSha256 = '',
    required this.publishedAt,
  });

  String get version =>
      tag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');

  String get sizeLabel {
    if (apkSize <= 0) return '';
    const mb = 1024 * 1024;
    return '${(apkSize / mb).toStringAsFixed(1)} MB';
  }
}

/// 检查更新 / 测速 / 启动下载。
class UpdateService {
  UpdateService({http.Client? client, AppPrefs? prefs})
      : _client = client ?? http.Client(),
        _prefs = prefs ?? appPrefs;

  final http.Client _client;
  final AppPrefs _prefs;

  static const Duration _apiTimeout = Duration(seconds: 15);
  static const Duration _probeTimeout = Duration(seconds: 12);

  static String get _latestApi =>
      'https://api.github.com/repos/${GitHubConfig.owner}/${GitHubConfig.repo}/releases/latest';

  /// CNB 源版本清单。
  ///
  /// CNB 的 `api.cnb.cool/.../-/releases` 必须登录，匿名请求会返回 401，
  /// 客户端无法在未经用户授权的情况下调用。改用仓库内公开的 `version.json`，
  /// 经 CNB raw 端点匿名读取（不存在返回 404），结构与 GitHub release 对齐，
  /// 共用 _parseRelease。国内直连快，无需任何加速代理。
  static const String _cnbLatestApi =
      'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/git/raw/main/version.json?raw=1';

  /// 测试版（Beta）版本清单：读取 beta 分支上的 version.json。
  /// 与正式版共用结构，但先发出来给用户验证，确认稳定后才合入 main 正式发布。
  static const String _betaLatestApi =
      'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/git/raw/beta/version.json?raw=1';

  /// 当前是否使用 CNB 下载源。
  bool get useCnb => _prefs.downloadSource == 'cnb';

  /// 当前是否使用测试版通道。
  bool get useBeta => _prefs.downloadSource == 'beta';

  /// 是否走 CNB 直连（CNB 正式源与测试版都不需要加速代理）。
  bool get _useDirectCnb => useCnb || useBeta;

  Future<ReleaseInfo> checkLatest() async {
    Object? lastError;
    for (final url in _apiCandidates()) {
      try {
        final response = await _client.get(
          Uri.parse(url),
          headers: const {
            'Accept': 'application/vnd.cnb.api+json, application/vnd.github+json',
            'User-Agent': 'Deepseek-KRY-Updater',
          },
        ).timeout(_apiTimeout);
        if (response.statusCode == 404) {
          throw const UpdateException('仓库还没有发布任何版本');
        }
        if (response.statusCode == 403 || response.statusCode == 429) {
          throw const UpdateException('接口访问太频繁，请稍后再试');
        }
        if (response.statusCode != 200) {
          throw UpdateException('服务器返回 ${response.statusCode}');
        }
        // raw 文件可能带 BOM 或首尾空白，trim 后再解码。
        final decoded = utf8.decode(response.bodyBytes).replaceFirst('\uFEFF', '').trim();
        final data = jsonDecode(decoded);
        // GitHub 的 /releases/latest 返回单个对象；CNB 的 version.json 也是单个对象。
        // 保留列表分支以兼容旧版「CNB /releases 返回数组」的解析。
        dynamic releaseBody = data;
        if (data is List) {
          if (data.isEmpty) {
            throw const UpdateException('仓库还没有发布任何版本');
          }
          releaseBody = data.firstWhere(
            (r) => r is Map && r['draft'] != true,
            orElse: () => data.first,
          );
        }
        if (releaseBody is! Map) {
          throw const UpdateException('版本信息格式异常');
        }
        final release = _parseRelease(Map<String, dynamic>.from(releaseBody));
        final sourceLabel = useBeta ? '测试版' : (useCnb ? 'CNB' : 'GitHub');
        appLog.info('Update', '检测到最新版本 ${release.tag}（$sourceLabel）',
            release.htmlUrl);
        return release;
      } catch (e) {
        lastError = e;
        appLog.warn('Update', '检查更新失败：$url', e);
      }
    }
    if (lastError is UpdateException) throw lastError;
    final sourceLabel = useBeta ? '测试版' : (useCnb ? 'CNB' : 'GitHub');
    throw UpdateException('暂时连不上版本服务器（$sourceLabel），请检查网络');
  }

  /// 按下载源挑 API 候选。
  /// - 测试版：读取 beta 分支的 version.json，不走代理；
  /// - CNB：直接拉 releases 列表（取第一个），不走代理；
  /// - GitHub：直连优先，国内网络下再走两个公共中转。
  List<String> _apiCandidates() {
    if (useBeta) return const [_betaLatestApi];
    if (useCnb) return const [_cnbLatestApi];
    final list = <String>[_latestApi];
    if (_prefs.proxyForApi) {
      list.add('https://gh-proxy.com/$_latestApi');
      list.add('https://ghfast.top/$_latestApi');
    }
    return list;
  }

  ReleaseInfo _parseRelease(Map<String, dynamic> data) {
    final assets = data['assets'];
    String apkUrl = '';
    String apkName = '';
    var apkSize = 0;
    var apkSha256 = '';
    if (assets is List) {
      for (final asset in assets) {
        if (asset is! Map) continue;
        final name = '${asset['name'] ?? ''}';
        if (!name.toLowerCase().endsWith('.apk')) continue;
        apkUrl = '${asset['browser_download_url'] ?? ''}';
        apkName = name;
        apkSize = (asset['size'] as num?)?.toInt() ?? 0;
        apkSha256 = '${asset['sha256'] ?? ''}';
        // 有些源把摘要放在 digest 字段里（sha256:xxxx）。
        if (apkSha256.isEmpty) {
          final digest = '${asset['digest'] ?? ''}';
          if (digest.startsWith('sha256:')) {
            apkSha256 = digest.substring(7);
          }
        }
        break;
      }
    }
    if (apkUrl.isEmpty) {
      throw const UpdateException('这个版本没有附带安装包，请到 Releases 页面下载');
    }
    return ReleaseInfo(
      tag: '${data['tag_name'] ?? ''}',
      name: '${data['name'] ?? data['tag_name'] ?? ''}',
      notes: '${data['body'] ?? ''}',
      htmlUrl: '${data['html_url'] ?? Provenance.releasesUrl}',
      apkName: apkName,
      apkUrl: apkUrl,
      apkSize: apkSize,
      apkSha256: apkSha256,
      publishedAt:
          DateTime.tryParse('${data['published_at'] ?? ''}') ?? DateTime.now(),
    );
  }

  /// 多线路测速：并发取每个线路的前 256KB，按实际速度排序。
  ///
  /// 用 Range 只取一小段而不是完整下载，既不浪费流量，也能反映真实吞吐。
  Future<List<ProxyProbe>> speedTest({String? sampleUrl}) async {
    final url = sampleUrl ??
        'https://raw.githubusercontent.com/${GitHubConfig.owner}/'
            '${GitHubConfig.repo}/main/README.md';
    final results = <ProxyProbe>[];
    const batch = 6;
    for (var i = 0; i < kDownloadProxies.length; i += batch) {
      final slice = kDownloadProxies.skip(i).take(batch);
      final probes = await Future.wait(
        slice.map((proxy) => _probe(proxy, url)),
      );
      results.addAll(probes);
    }
    results.sort((a, b) {
      if (a.ok != b.ok) return a.ok ? -1 : 1;
      return b.speedKbps.compareTo(a.speedKbps);
    });
    return results;
  }

  Future<ProxyProbe> _probe(DownloadProxy proxy, String sampleUrl) async {
    final target = proxy.wrap(sampleUrl);
    final stopwatch = Stopwatch()..start();
    try {
      final request = http.Request('GET', Uri.parse(target))
        ..headers['Range'] = 'bytes=0-262143'
        ..headers['User-Agent'] = 'Deepseek-KRY-Probe';
      final streamed = await _client.send(request).timeout(_probeTimeout);
      if (streamed.statusCode >= 400) {
        // 有的线路不支持 Range，退回 HEAD 只测延迟。
        final head =
            await _client.head(Uri.parse(target)).timeout(_probeTimeout);
        if (head.statusCode >= 400) {
          return ProxyProbe(
            proxy: proxy,
            ok: false,
            latencyMs: 0,
            speedKbps: 0,
            error: 'HTTP ${head.statusCode}',
          );
        }
        return ProxyProbe(
          proxy: proxy,
          ok: true,
          latencyMs: stopwatch.elapsedMilliseconds,
          speedKbps: 0,
          error: '',
        );
      }
      var bytes = 0;
      await for (final chunk in streamed.stream.timeout(_probeTimeout)) {
        bytes += chunk.length;
        if (bytes >= 262144) break;
      }
      final elapsed = stopwatch.elapsedMilliseconds;
      if (bytes <= 0) {
        return ProxyProbe(
          proxy: proxy,
          ok: false,
          latencyMs: elapsed,
          speedKbps: 0,
          error: '无数据',
        );
      }
      final kbps = elapsed <= 0 ? 0 : (bytes / 1024 * 1000 / elapsed).round();
      return ProxyProbe(
        proxy: proxy,
        ok: true,
        latencyMs: elapsed,
        speedKbps: kbps,
        error: '',
      );
    } catch (e) {
      return ProxyProbe(
        proxy: proxy,
        ok: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        speedKbps: 0,
        error: '连接失败',
      );
    }
  }

  /// 按当前设置挑一条线路。
  DownloadProxy resolveProxy(String? overrideId) {
    final id = overrideId ?? _prefs.downloadProxy;
    if (id == 'custom') {
      var prefix = _prefs.customProxy.trim();
      // 加速前缀必须 https；模板式（含 {url}）不加尾斜杠，前缀式补齐。
      if (prefix.isNotEmpty && !prefix.contains('{url}') && !prefix.endsWith('/')) {
        prefix = '$prefix/';
      }
      if (prefix.isNotEmpty && !prefix.startsWith('https://')) {
        appLog.warn('Update', '自定义加速地址不是 https，已忽略');
        prefix = '';
      }
      return DownloadProxy(
        id: 'custom',
        name: '自定义线路',
        prefix: prefix,
        note: prefix,
      );
    }
    if (id == 'auto') {
      return kDownloadProxies.firstWhere(
        (p) => p.id == _prefs.bestProxy,
        orElse: () => kDownloadProxies.first,
      );
    }
    return kDownloadProxies.firstWhere(
      (p) => p.id == id,
      orElse: () => kDownloadProxies.first,
    );
  }

  /// 把下载链接套上当前线路。CNB 源与测试版都直连，不加速（也无需加速）。
  String wrapUrl(String url) {
    if (_useDirectCnb) return url;
    return resolveProxy(null).wrap(url);
  }

  /// 语义化版本比较：先比核心数字段，再正确处理预发布标签。
  /// 约定：正式版 > 同号的任意预发布版；预发布版之间按标签字典序比较
  /// （beta.2 > beta.1）。这样 2.0.9-beta.1 不会被当成比 2.0.8 更旧，
  /// 也不会出现 beta 版之间互相「已是最新」的问题。
  bool isNewer(String latest, String current) {
    List<int> coreParts(String value) {
      final clean = value.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      final core = clean.split('-').first.split('+').first;
      return core
          .split('.')
          .map((part) => int.tryParse(part) ?? 0)
          .toList(growable: false);
    }

    String preRelease(String value) {
      final clean = value.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      final dash = clean.indexOf('-');
      if (dash < 0) return '';
      return clean.substring(dash + 1).split('+').first;
    }

    final aCore = coreParts(latest);
    final bCore = coreParts(current);
    final length = aCore.length > bCore.length ? aCore.length : bCore.length;
    for (var i = 0; i < length; i++) {
      final x = i < aCore.length ? aCore[i] : 0;
      final y = i < bCore.length ? bCore[i] : 0;
      if (x != y) return x > y;
    }

    // 核心号相同：无预发布标签的是正式版，比任何预发布版新。
    final aPre = preRelease(latest);
    final bPre = preRelease(current);
    if (aPre.isEmpty && bPre.isEmpty) return false;
    if (aPre.isEmpty) return true; // latest 是正式版，current 是 beta
    if (bPre.isEmpty) return false; // latest 是 beta，current 是正式版
    return aPre.compareTo(bPre) > 0;
  }
}

class UpdateException implements Exception {
  final String message;

  const UpdateException(this.message);

  @override
  String toString() => message;
}
