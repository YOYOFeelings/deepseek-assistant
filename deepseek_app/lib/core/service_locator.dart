import 'package:http/http.dart' as http;

import '../api/deepseek_api.dart';
import 'data_cache.dart';
import 'token_store.dart';

/// 服务定位器。整个 App 共用一个 API 客户端实例，便于测试时替换。
final http.Client httpClient = http.Client();

final TokenStore tokenStore = TokenStore();

final DeepSeekApi deepSeekApi = DeepSeekApi(
  client: httpClient,
  store: tokenStore,
);

/// 本地数据缓存，概览与 API Key 页共用。
final DataCache dataCache = DataCache(tokenStore: tokenStore);
