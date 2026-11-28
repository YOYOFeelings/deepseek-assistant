// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/provenance.dart';

/// GitHub 公开接口配置。
///
/// 仓库地址只在 [Provenance.repository] 里写一次，这里从它解析 owner/repo，
/// 仓库改名或迁移时只改一处，关于页的统计与贡献者会跟着走。
class GitHubConfig {
  GitHubConfig._();

  static final Uri _repo = Uri.parse(Provenance.repository);

  static String get owner =>
      _repo.pathSegments.isNotEmpty ? _repo.pathSegments[0] : '';

  static String get repo =>
      _repo.pathSegments.length > 1 ? _repo.pathSegments[1] : '';

  static String get _api => 'https://api.github.com/repos/$owner/$repo';

  /// 仓库基本信息：star、fork、issue 数与描述。
  static String get repoEndpoint => _api;

  /// 贡献者列表，按提交数降序。50 个足够展示，也少占一次限流额度。
  static String get contributorsEndpoint => '$_api/contributors?per_page=50';

  static const Duration timeout = Duration(seconds: 12);
}

/// 一位贡献者。
class Contributor {
  final String login;
  final String avatarUrl;
  final String htmlUrl;
  final int contributions;

  const Contributor({
    required this.login,
    required this.avatarUrl,
    required this.htmlUrl,
    required this.contributions,
  });

  factory Contributor.fromJson(Map<String, dynamic> j) => Contributor(
        login: (j['login'] as String?) ?? '',
        avatarUrl: (j['avatar_url'] as String?) ?? '',
        htmlUrl: (j['html_url'] as String?) ?? '',
        contributions: (j['contributions'] as num?)?.toInt() ?? 0,
      );
}

/// 仓库概况 + 贡献者，一次请求拿全。
class ProjectStats {
  final int stars;
  final int forks;
  final int openIssues;
  final String description;
  final List<Contributor> contributors;
  final DateTime fetchedAt;

  const ProjectStats({
    required this.stars,
    required this.forks,
    required this.openIssues,
    required this.description,
    required this.contributors,
    required this.fetchedAt,
  });
}

/// GitHub 请求失败时抛出，带一句可以直接展示给用户的话。
class GitHubApiException implements Exception {
  final String message;

  const GitHubApiException(this.message);

  @override
  String toString() => message;
}

/// 只读 GitHub 公开数据的轻客户端，不需要登录，也不涉及用户隐私。
class GitHubApi {
  GitHubApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  ProjectStats? _cached;
  Future<ProjectStats>? _inflight;

  /// 内存缓存：同一次运行里反复进关于页不重复请求，
  /// 避免撞上 GitHub 未登录 60 次/小时的限流。
  ProjectStats? get cached => _cached;

  Future<ProjectStats> fetch({bool force = false}) {
    if (!force) {
      final hit = _cached;
      if (hit != null) return Future.value(hit);
    }
    final running = _inflight;
    if (running != null) return running;

    final future = _load().whenComplete(() => _inflight = null);
    _inflight = future;
    return future;
  }

  Future<ProjectStats> _load() async {
    final responses = await Future.wait([
      _get(GitHubConfig.repoEndpoint),
      _get(GitHubConfig.contributorsEndpoint),
    ]);

    final repoBody = responses[0];
    final contributorsBody = responses[1];

    final Map<String, dynamic> repo;
    final List<dynamic> rawContributors;
    try {
      repo = jsonDecode(repoBody) as Map<String, dynamic>;
      final decoded = jsonDecode(contributorsBody);
      rawContributors = decoded is List ? decoded : const [];
    } catch (_) {
      throw const GitHubApiException('仓库数据解析失败，可能接口有变更');
    }

    final contributors = rawContributors
        .whereType<Map>()
        .map((c) => Contributor.fromJson(Map<String, dynamic>.from(c)))
        .where((c) => c.login.isNotEmpty && !c.login.endsWith('[bot]'))
        .toList();

    final stats = ProjectStats(
      stars: (repo['stargazers_count'] as num?)?.toInt() ?? 0,
      forks: (repo['forks_count'] as num?)?.toInt() ?? 0,
      openIssues: (repo['open_issues_count'] as num?)?.toInt() ?? 0,
      description: (repo['description'] as String?) ?? '',
      contributors: contributors,
      fetchedAt: DateTime.now(),
    );
    _cached = stats;
    return stats;
  }

  Future<String> _get(String url) async {
    http.Response response;
    try {
      response = await _client.get(
        Uri.parse(url),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'DeepSeek-Assistant-App',
        },
      ).timeout(GitHubConfig.timeout);
    } catch (_) {
      throw const GitHubApiException('网络不可用，暂时无法获取仓库信息');
    }

    if (response.statusCode == 200) {
      return utf8.decode(response.bodyBytes);
    }
    if (response.statusCode == 403 || response.statusCode == 429) {
      throw const GitHubApiException('GitHub 接口访问太频繁，请稍后再试');
    }
    if (response.statusCode == 404) {
      throw const GitHubApiException('仓库不存在或已迁移');
    }
    throw GitHubApiException('GitHub 返回 ${response.statusCode}，稍后再试');
  }
}
