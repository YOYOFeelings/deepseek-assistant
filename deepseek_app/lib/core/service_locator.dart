// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:http/http.dart' as http;

import '../api/deepseek_api.dart';
import '../api/github_api.dart';
import 'data_cache.dart';
import 'token_store.dart';
import 'update_service.dart';

/// 服务定位器。整个 App 共用一个 API 客户端实例，便于测试时替换。
final http.Client httpClient = http.Client();

final TokenStore tokenStore = TokenStore();

final DeepSeekApi deepSeekApi = DeepSeekApi(
  client: httpClient,
  store: tokenStore,
);

/// GitHub 公开数据客户端，只在关于页使用。
final GitHubApi gitHubApi = GitHubApi(client: httpClient);

/// 本地数据缓存，概览、记录、账号与设备页共用。
final DataCache dataCache = DataCache(tokenStore: tokenStore);

/// 版本检查与下载线路。
final UpdateService updateService = UpdateService(client: httpClient);
