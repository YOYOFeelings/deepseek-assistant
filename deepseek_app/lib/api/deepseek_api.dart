// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';

import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/api_exception.dart';
import '../core/app_log.dart';
import '../core/app_prefs.dart';
import '../core/constants.dart';
import '../core/input_validation.dart';
import '../core/native_bridge.dart';
import '../core/token_store.dart';
import '../models/models.dart';

/// 所有接口地址与网络配置的唯一维护点。
///
/// DeepSeek 官方前端改版时，通常只需要改这里的路径或字段，其余业务代码不用动。
/// 路径来自官方前端 chunk 的实际调用，不是猜测值。
class ApiConfig {
  static const String baseUrl = 'https://platform.deepseek.com';
  static const String webLoginUrl = '$baseUrl/';
  static const String webSignInUrl = '$baseUrl/sign_in';

  /// 账号令牌（登录设备）接口挂在 chat 服务上，不在 platform。
  ///
  /// platform.deepseek.com 没有 /auth_token/* 路由，请求会掉进单页应用返回
  /// index.html，前端只会看到一段 HTML。这是设备列表一直报
  /// 「返回 HTML 而不是 JSON」的真正原因，路径换到 chat 域即可。
  static const String accountBaseUrl = 'https://chat.deepseek.com';
  static const String accountApi = '$accountBaseUrl/api/v0/users';

  /// 官方前端网关注入的 x-app-version，接口会校验该头。
  static const String appVersion = '20240425.0';
  static const String chatAppVersion = '20241129.1';
  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  /// 内嵌浏览器专用桌面 UA。
  ///
  /// 官方登录页在移动 UA 下会切成手机版：微信扫码整块不渲染、布局也变形。
  /// 只有桌面 UA 才能看到和电脑上一模一样的登录页与扫码入口。
  static const String webUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const Duration requestTimeout = Duration(seconds: 20);

  // ---- 账号与登录 ----
  static const String currentUser = '/auth-api/v0/users/current';
  static const String identityVerification = '/api/v1/my_identity_verification';
  static const String login = '/auth-api/v0/users/login';
  static const String loginByMobileSms =
      '/auth-api/v0/users/login_by_mobile_sms';
  static const String createSmsCode =
      '/api/v0/users/create_sms_verification_code';

  // ---- 登录设备与会话 ----
  // 与官方账号设置里的「登录设备」同一组接口，注意它在 chat 服务上：
  // list 返回全部登录令牌，revoke 注销单个设备，logout_all_sessions 踢掉全部。
  static const String authTokenList = '$accountApi/auth_token/list';
  static const String authTokenRevoke = '$accountApi/auth_token/revoke';
  static const String logoutAllSessions = '$accountApi/logout_all_sessions';

  /// 平台侧的同名动作，chat 域不认凭证时用它兜底。
  static const String platformLogoutAllSessions =
      '/auth-api/v0/users/logout_all_sessions';

  // ---- 余额与账单 ----
  static const String userSummary = '/api/v0/users/get_user_summary';
  static const String invoices = '/auth-api/v0/users/get_all_invoice';

  // ---- 用量 ----
  static const String usageByKeyAmount = '/api/v0/usage/by_api_key/amount';
  static const String usageByKeyCost = '/api/v0/usage/by_api_key/cost';

  // ---- API Key ----
  static const String apiKeys = '/api/v0/users/get_api_keys';
  static const String editApiKeys = '/api/v0/users/edit_api_keys';

  // ---- 支付 ----
  static const String payments = '/api/v1/payments';
  static String paymentCapture(String orderId) => '$payments/$orderId/capture';

  // ---- API Key 动作 ----
  static const String keyActionCreate = 'create';
  static const String keyActionDelete = 'delete';
}

/// DeepSeek 接口客户端。
///
/// 登录凭证由用户在内嵌浏览器完成人机验证后取得，存于系统安全存储。
/// 之后所有请求直接发往 platform.deepseek.com，不经第三方中转。
class DeepSeekApi {
  DeepSeekApi({http.Client? client, TokenStore? store})
      : _client = client ?? http.Client(),
        _store = store ?? TokenStore();

  final http.Client _client;
  final TokenStore _store;

  String? _token;

  /// 任意请求拿到 401 / 凭证失效时触发，外层据此自动退回登录页。
  ///
  /// [token] 是触发该请求的凭证标识：只清理这一份会话，避免换账号期间
  /// 旧凭证的 401 误清新写入的凭证。
  void Function(String? token)? onAuthExpired;

  /// 幂等门闩：同一份凭证失效只触发一次清理。
  String? _authExpiredToken;

  /// 登录校验期间用候选凭证发请求：此时的 401/40002/40003 只说明候选凭证
  /// 无效，不是当前会话过期，不能清掉内存凭证、触发回调或污染幂等门闩。
  /// 用计数而非布尔，避免并发/嵌套登录时先完成者提前关掉标记。
  int _loginValidationDepth = 0;

  bool get isLoggedIn => _token != null;

  /// 头像等图片资源也要带上同一个凭证，官方有时把头像放在需要登录的路径下。
  String? get token => _token;

  /// 启动恢复凭证。
  Future<void> restore() async {
    _token = await _store.read();
  }

  /// 校验凭证并登录。校验通过才写入内存与安全存储。
  ///
  /// 校验过程按候选凭证发请求，但只有校验通过才提交到 [_token]：换账号失败时
  /// 当前会话原样保留；401 回调按凭证标识比对，不会把「候选凭证无效」误判成当前会话过期。
  Future<UserProfile> login(String webToken) async {
    final trimmed = webToken.trim();
    if (trimmed.isEmpty) {
      throw const ApiException(ApiCodes.clientUnknown, '登录凭证为空');
    }
    final previous = _token;
    _token = trimmed;
    _loginValidationDepth++;
    try {
      final profile = await fetchCurrentUser();
      _token = trimmed;
      _authExpiredToken = null;
      await _store.save(trimmed);
      return profile;
    } catch (_) {
      // 校验失败一律恢复到调用 login() 前的凭证。401 可能已经动过 _token，
      // 因此这里无条件写回 previous，保证换账号失败时内存与存储都保留旧会话。
      _token = previous;
      rethrow;
    } finally {
      _loginValidationDepth--;
    }
  }

  Future<void> logout() async {
    _token = null;
    _authExpiredToken = null;
    await _store.clear();
  }

  /// 手机号 + 短信验证码登录。
  ///
  /// payload 与官方前端 login_by_mobile_sms 完全一致：
  /// {region, locale, mobile_number, area_code, sms_verification_code, device_id, os}。
  /// 验证码由官方页面在完成人机验证后发出，App 不代替用户过验证。
  Future<UserProfile> loginBySms({
    required String mobile,
    required String code,
    String areaCode = '+86',
  }) async {
    final device = await NativeBridge.deviceInfo();
    final result = await _sendWithHeaders(
      ApiConfig.loginByMobileSms,
      method: 'POST',
      body: {
        'region': 'CN',
        'locale': 'zh_CN',
        'mobile_number': mobile,
        'area_code': areaCode,
        'sms_verification_code': code,
        'device_id': appPrefs.deviceId,
        'os': device.os,
      },
    );
    final token = _extractToken(result.data, result.headers);
    if (token.isEmpty) {
      appLog.warn('Auth', '短信登录成功但响应里没有凭证');
      throw const ApiException(
        ApiCodes.clientUnknown,
        '登录成功但没有拿到凭证，请改用微信扫码登录',
      );
    }
    return login(token);
  }

  /// 账号密码登录。
  ///
  /// 官方平台主入口已经改成验证码与微信扫码，密码登录只在部分账号上可用；
  /// 失败时如实提示，不假装成功。
  Future<UserProfile> loginWithPassword({
    required String account,
    required String password,
  }) async {
    final value = account.trim();
    if (value.isEmpty || password.trim().isEmpty) {
      throw const ApiException(ApiCodes.clientUnknown, '请输入账号和密码');
    }
    final isPhone = isValidMobile(value);
    if (!isPhone && !isValidEmail(value)) {
      throw const ApiException(ApiCodes.clientUnknown, '请输入正确的手机号或邮箱');
    }
    final device = await NativeBridge.deviceInfo();
    final result = await _sendWithHeaders(
      ApiConfig.login,
      method: 'POST',
      body: {
        if (isPhone) 'mobile_number': value,
        if (isPhone) 'area_code': '+86',
        if (!isPhone) 'email': value,
        'password': password,
        'locale': 'zh_CN',
        'device_id': appPrefs.deviceId,
        'os': device.os,
      },
    );
    final token = _extractToken(result.data, result.headers);
    if (token.isEmpty) {
      throw const ApiException(
        ApiCodes.clientUnknown,
        '这个账号没有开通密码登录，请用验证码或微信扫码登录',
      );
    }
    return login(token);
  }

  /// 从响应体、响应头、Set-Cookie 里找凭证。
  ///
  /// 官方不同端的登录接口返回位置不一致，这里逐一兜底；
  /// 找不到就返回空串，由调用方提示用户换一种登录方式。
  String _extractToken(dynamic data, Map<String, String> headers) {
    bool looksLikeToken(String value) =>
        value.length >= 30 && !value.contains(' ') && !value.contains('<');

    if (data is Map) {
      for (final key in const [
        'token',
        'access_token',
        'accessToken',
        'signature',
        'jwt',
      ]) {
        final value = data[key];
        if (value is String && looksLikeToken(value)) return value;
      }
      final user = data['user'];
      if (user is Map) {
        for (final key in const ['token', 'access_token', 'signature']) {
          final value = user[key];
          if (value is String && looksLikeToken(value)) return value;
        }
      }
    }

    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      if (name.contains('token') && looksLikeToken(entry.value)) {
        return entry.value;
      }
      if (name == 'set-cookie') {
        final match = RegExp(r'userToken=([^;,\s]+)').firstMatch(entry.value);
        if (match != null && looksLikeToken(match.group(1)!)) {
          return match.group(1)!;
        }
      }
    }
    return '';
  }

  Map<String, String> get _headers => {
        'User-Agent': ApiConfig.userAgent,
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Origin': ApiConfig.baseUrl,
        'Referer': '${ApiConfig.baseUrl}/',
        'x-app-version': ApiConfig.appVersion,
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  /// 按目标主机生成请求头。
  ///
  /// 账号令牌那组接口在 chat 域，Origin/Referer/x-app-version 必须跟着换，
  /// 否则网关会把它当成跨站请求直接挡掉或退化成网页。
  Map<String, String> _headersFor(Uri uri) {
    if (uri.host != Uri.parse(ApiConfig.accountBaseUrl).host) return _headers;
    return {
      'User-Agent': ApiConfig.userAgent,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Origin': ApiConfig.accountBaseUrl,
      'Referer': '${ApiConfig.accountBaseUrl}/',
      'x-app-version': ApiConfig.chatAppVersion,
      if (_token != null) 'Authorization': 'Bearer $_token',
    };
  }

  /// 统一请求入口：发请求、判 HTTP 状态、解三层响应体。
  ///
  /// 每一种失败都会写日志。上游返回空、返回 HTML（被 WAF 拦）、返回非 JSON
  /// 这几种最容易让页面直接崩，所以单独识别并给出能读懂的中文提示。
  Future<dynamic> _send(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final result = await _sendWithHeaders(
      path,
      method: method,
      body: body,
      query: query,
    );
    return result.data;
  }

  Future<({dynamic data, Map<String, String> headers})> _sendWithHeaders(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    // path 既可能是站内相对路径，也可能是带主机的完整地址（账号令牌那组）。
    final base = path.startsWith('http') ? path : '${ApiConfig.baseUrl}$path';
    final uri = Uri.parse(base).replace(queryParameters: query);
    // 账号令牌那组接口在 chat 域，凭证不被接受时只报错，不能把用户踢下线。
    final accountHost = Uri.parse(ApiConfig.accountBaseUrl).host;
    final authGuard = uri.host != accountHost;
    // 用于「触发本次请求的凭证」标识：401 只清理当时在用的会话，
    // 换账号期间旧凭证失效不能把刚写入的新凭证一起清掉。
    final tokenAtRequest = _token;
    final stopwatch = Stopwatch()..start();
    http.Response response;
    try {
      response =
          await _execute(uri, method, body).timeout(ApiConfig.requestTimeout);
    } on http.ClientException catch (e) {
      appLog.request('ERROR', 'API', '$method $path 连接失败', e.message);
      throw ApiException(ApiCodes.noConnection, '无法连接 DeepSeek：${e.message}');
    } catch (e) {
      appLog.request('ERROR', 'API', '$method $path 请求异常', e);
      throw _timeoutOrNetworkError(e);
    }

    final elapsed = stopwatch.elapsedMilliseconds;
    final status = response.statusCode;
    appLog.request('INFO', 'API', '$method $path → $status (${elapsed}ms)');

    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final head = text.trimLeft();
    // 风控拦截必须先于状态码判断：WAF 常以 403/429 + 验证页回应，
    // 先看状态会把页面片段丢掉，运行日志里只剩一个状态码。
    if (head.startsWith('<')) {
      // 返回 HTML 基本只有两种可能：被风控拦到验证页，或接口路径已经变了。
      final snippet = text
          .substring(0, math.min(180, text.length))
          .replaceAll(RegExp(r'\s+'), ' ');
      appLog.request('ERROR', 'API', '$method $path 返回 HTML 而不是 JSON',
          'HTTP $status $snippet');
      throw const ApiException(
        ApiCodes.badResponse,
        '接口返回了网页而不是数据，可能被风控拦截或接口已改版',
      );
    }
    // 空响应：网关 502 常见，直接说清楚，别让 JSON 解析抛原始异常。
    if (response.bodyBytes.isEmpty || head.isEmpty) {
      appLog.request('WARN', 'API', '$method $path 返回空响应（HTTP $status）');
      throw const ApiException(ApiCodes.badResponse, '服务器返回了空内容，请稍后重试');
    }

    _checkHttpStatus(status, authGuard: authGuard, tokenAtRequest: tokenAtRequest);

    final payload = _decodeJson(response.bodyBytes, path: path);
    return (
      data: _unwrap(payload,
          authGuard: authGuard, tokenAtRequest: tokenAtRequest),
      headers: response.headers
    );
  }

  Future<http.Response> _execute(
    Uri uri,
    String method,
    Map<String, dynamic>? body,
  ) {
    final headers = _headersFor(uri);
    final encodedBody = jsonEncode(body ?? {});
    switch (method) {
      case 'POST':
        return _client.post(uri, headers: headers, body: encodedBody);
      case 'DELETE':
        return _client.delete(uri, headers: headers, body: encodedBody);
      default:
        return _client.get(uri, headers: headers);
    }
  }

  /// 401 / 网关凭证失效：只有请求时的凭证仍是当前凭证，才触发退登录。
  ///
  /// 换账号校验期间旧凭证的 401 不会清掉刚验证通过的新会话。
  void _handleAuthExpired(String? tokenAtRequest) {
    // 登录校验用的是候选凭证，它的 401 不是会话过期；交给 login() 的 catch
    // 恢复旧会话即可，避免误清 token、误触发 UI 回登录页或污染幂等门闩。
    if (_loginValidationDepth > 0) return;
    if (tokenAtRequest == null || tokenAtRequest != _token) return;
    if (_authExpiredToken == tokenAtRequest) return;
    _authExpiredToken = tokenAtRequest;
    _token = null;
    appLog.request('WARN', 'API', '凭证失效（HTTP 401），退回登录页');
    onAuthExpired?.call(tokenAtRequest);
  }

  ApiException _timeoutOrNetworkError(Object error) {
    final text = error.toString();
    if (text.contains('TimeoutException')) {
      return const ApiException(ApiCodes.timeout, '连接 DeepSeek 超时，请检查网络');
    }
    return ApiException(ApiCodes.network, '网络错误：$error');
  }

  void _checkHttpStatus(
    int status, {
    bool authGuard = true,
    String? tokenAtRequest,
  }) {
    if (status == HttpStatus.unauthorized) {
      if (authGuard) {
        _handleAuthExpired(tokenAtRequest);
        throw const ApiException(ApiCodes.invalidToken, '登录凭证无效或已过期，请重新登录');
      }
      appLog.request('WARN', 'API', '账号接口拒绝了当前凭证（HTTP 401）');
      throw const ApiException(ApiCodes.invalidToken, '账号接口不认当前凭证，请重新登录后再试');
    }
    if (status == HttpStatus.tooManyRequests) {
      throw const ApiException(
          HttpStatus.tooManyRequests, '请求过于频繁或当前网络被风控，请稍后重试');
    }
    if (status >= HttpStatus.serverError) {
      throw ApiException(status, 'DeepSeek 服务暂时不可用（HTTP $status）');
    }
  }

  dynamic _decodeJson(List<int> bytes, {String path = ''}) {
    final text = utf8.decode(bytes, allowMalformed: true);
    try {
      return jsonDecode(text);
    } catch (e) {
      final snippet = text
          .substring(0, math.min(200, text.length))
          .replaceAll(RegExp(r'\s+'), ' ');
      appLog.request('ERROR', 'API', '上游返回非 JSON：$path', '${e.runtimeType}: $snippet');
      throw const ApiException(ApiCodes.badResponse, '上游返回非 JSON，请稍后重试');
    }
  }

  /// 拆 {code,msg,data:{biz_code,biz_msg,biz_data}} 三层外壳。
  dynamic _unwrap(
    dynamic payload, {
    bool authGuard = true,
    String? tokenAtRequest,
  }) {
    if (payload is! Map) {
      throw const ApiException(ApiCodes.badResponse, '上游返回格式异常');
    }

    final gatewayCode = _asCode(payload['code']);
    if (gatewayCode != ApiCodes.success) {
      if (gatewayCode == ApiCodes.invalidToken ||
          gatewayCode == ApiCodes.missingToken) {
        if (authGuard) {
          _handleAuthExpired(tokenAtRequest);
          throw const ApiException(ApiCodes.invalidToken, '登录凭证无效或已过期');
        }
        throw const ApiException(ApiCodes.invalidToken, '账号服务不认当前凭证，请重新登录后再试');
      }
      throw ApiException(
          gatewayCode, '${payload['msg'] ?? '网关错误 $gatewayCode'}');
    }

    final data = payload['data'];
    if (data is! Map) return data;

    final bizCode = _asCode(data['biz_code']);
    if (bizCode != ApiCodes.success) {
      throw ApiException(bizCode, '${data['biz_msg'] ?? '业务错误 $bizCode'}');
    }
    return data['biz_data'] ?? data;
  }

  int _asCode(dynamic value) =>
      value is int ? value : (int.tryParse('$value') ?? ApiCodes.clientUnknown);

  static double _toNum(dynamic value) =>
      value is num ? value.toDouble() : (double.tryParse('$value') ?? 0.0);

  /// _send 内部的 _unwrap 已经把 biz_data 解包返回，因此这里拿到的通常
  /// 就是业务数据本体。为兼容平台偶尔多包一层的情况，做一次兜底拆包。
  static Map? _bizMap(dynamic data) {
    if (data is! Map) return null;
    final nested = data['biz_data'];
    return nested is Map ? nested : data;
  }

  // ---------- 业务接口 ----------

  Future<Balance> fetchBalance() async {
    final data = await _send(ApiConfig.userSummary);
    final map = data is Map ? data : <String, dynamic>{};

    // 真实字段是钱包数组：normal_wallets 为充值余额，bonus_wallets 为赠送额度。
    final toppedUp = _sumWalletBalance(map['normal_wallets']);
    final granted = _sumWalletBalance(map['bonus_wallets']);
    final consumed = _sumCosts(map['total_costs']);

    return Balance(
      total: toppedUp + granted,
      granted: granted,
      toppedUp: toppedUp,
      consumed: consumed,
      currency: 'CNY',
    );
  }

  /// 钱包 balance 单位是元，按币种累加。
  double _sumWalletBalance(dynamic wallets) {
    if (wallets is! List) return 0;
    var total = 0.0;
    for (final wallet in wallets) {
      if (wallet is Map) total += _toNum(wallet['balance']);
    }
    return total;
  }

  double _sumCosts(dynamic costs) {
    if (costs is! List) return 0;
    var total = 0.0;
    for (final cost in costs) {
      if (cost is Map) total += _toNum(cost['amount']);
    }
    return total;
  }

  /// 充值与赠送记录。官方接口把两类账单分开放，这里合并成一条时间线。
  Future<List<BillingRecord>> fetchBillingRecords() async {
    final data = await _send(ApiConfig.invoices);
    final map = data is Map ? data : <String, dynamic>{};
    final invoices = map['invoices'] is Map ? map['invoices'] : {};
    final paid = invoices['payment_orders'];
    final gifts = invoices['bonus_orders'];

    final result = <BillingRecord>[];
    for (final order in (paid is List ? paid : <dynamic>[])) {
      if (order is! Map) continue;
      result.add(BillingRecord(
        id: '${order['payment_order_id'] ?? order['id'] ?? ''}',
        isGift: false,
        amount: _toNum(order['amount']),
        currency: '${order['currency'] ?? 'CNY'}',
        channel: '${order['payment_channel'] ?? ''}',
        status: '${order['payment_order_status'] ?? ''}',
        createdAt: _formatTimestamp(order['inserted_at']),
        effectiveAt: _formatTimestamp(order['paid_at']),
      ));
    }
    for (final order in (gifts is List ? gifts : <dynamic>[])) {
      if (order is! Map) continue;
      final note = order['note'];
      result.add(BillingRecord(
        id: '${order['id'] ?? ''}',
        isGift: true,
        amount: _toNum(order['amount']),
        currency: '${order['currency'] ?? 'CNY'}',
        channel: '赠送',
        status: '${order['bonus_order_status'] ?? ''}',
        createdAt: _formatTimestamp(order['inserted_at']),
        effectiveAt: _formatTimestamp(order['inserted_at']),
        note: note is Map ? '${note['zh'] ?? note['en'] ?? ''}' : null,
      ));
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  Future<UserProfile> fetchCurrentUser() async {
    final data = await _send(ApiConfig.currentUser);
    final map = data is Map ? data : <String, dynamic>{};
    final phone =
        '${map['mobile'] ?? map['mobile_number'] ?? map['phone'] ?? ''}';
    final profile = map['id_profile'];
    final nickname = map['nickname'] ??
        map['name'] ??
        (profile is Map ? profile['name'] ?? '' : '');

    // 实名以 identity_verification_id 为准，不能用 verified 之类的猜测字段。
    // 只要这个 id 存在就认定已实名；详情接口失败也不能把状态改回未实名。
    final verificationId = map['identity_verification_id'];
    final verified = verificationId != null &&
        '$verificationId'.isNotEmpty &&
        '$verificationId' != 'null';

    String realName = '';
    String idCard = '';
    if (verified) {
      final detail = await _fetchIdentityDetail();
      realName = detail.$1;
      idCard = detail.$2;
    }

    // 头像是相对路径时补全域名；字面量 "null" 当作没有。
    var avatar = profile is Map ? '${profile['picture'] ?? ''}' : '';
    if (avatar == 'null') avatar = '';
    if (avatar.startsWith('/')) avatar = '${ApiConfig.baseUrl}$avatar';
    return UserProfile(
      nickname: '$nickname',
      phoneMasked: _maskPhone(phone),
      emailMasked: _maskEmail('${map['email'] ?? ''}'),
      areaCode: '${map['area_code'] ?? ''}',
      verified: verified,
      realNameMasked: realName,
      idCardMasked: idCard,
      avatarUrl: avatar,
    );
  }

  /// 实名详情接口。失败时返回空串，由调用方以 identity_verification_id 兜底。
  Future<(String, String)> _fetchIdentityDetail() async {
    try {
      final data = await _send(ApiConfig.identityVerification);
      final map = data is Map ? data : <String, dynamic>{};
      return (
        '${map['name_desensitized'] ?? ''}',
        '${map['id_card_number_desensitized'] ?? ''}',
      );
    } on ApiException {
      return ('', '');
    }
  }

  String _maskPhone(String phone) {
    if (phone.length < 7) return phone;
    return phone.replaceAllMapped(RegExp(r'(\d{3})\d{4}(\d{4})'),
        (m) => '${m.group(1)}****${m.group(2)}');
  }

  String _maskEmail(String email) {
    final at = email.indexOf('@');
    if (at <= 1) return email;
    final name = email.substring(0, at);
    final domain = email.substring(at);
    final head = name.substring(0, name.length > 3 ? 3 : 1);
    final tail = name.length > 4 ? name.substring(name.length - 2) : '';
    return '$head****$tail$domain';
  }

  /// 用量桶的 time 是秒级时间戳，按本地时区转成日期与小时。
  (String, int) _bucketTime(dynamic timeValue) {
    final seconds =
        timeValue is num ? timeValue.toInt() : int.tryParse('$timeValue');
    if (seconds == null) return ('', 0);
    final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    final day = '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    return (day, date.hour);
  }

  /// 按 API Key 聚合的用量明细，仿官方用量页。
  ///
  /// 官方 amount 与 cost 两个接口都按「Key + 模型」拆 series，这里合并成
  /// 一个 Key 一块，模型收进列表，避免同一个 Key 用了多个模型时只显示一个。
  /// 传 trackingId 时走服务端过滤（api_key_tracking_id），拿到的就是这个 Key 的全部数据。
  ///
  /// 接口单次最多只查 31 天（官方页面原话是「只支持查询最多 31 天的数据」），
  /// 自定义范围一旦跨月就会被整段拒绝——这就是「选了 10 月到 11 月又跳回本月」
  /// 的真正原因。超过上限时按 30 天切段分别请求，再合并成一份结果。
  Future<UsageSnapshot> fetchUsageByKey({
    UsageRange range = const UsageRange(UsagePreset.last7),
    String? trackingId,
  }) async {
    final now = DateTime.now();
    final (start, end) = range.resolve(now);
    final segments = _splitSegments(start, end);
    if (segments.length == 1) {
      return _fetchUsageSegment(start, end, trackingId, now);
    }

    // 一次最多并 4 段，段数多时不至于把网关打得太多请求。
    final parts = <UsageSnapshot>[];
    for (var i = 0; i < segments.length; i += 4) {
      final batch = segments.skip(i).take(4);
      parts.addAll(await Future.wait([
        for (final segment in batch)
          _fetchUsageSegment(segment.$1, segment.$2, trackingId, now),
      ]));
    }
    appLog.info('Usage', '跨度超过 31 天，已按 ${segments.length} 段查询后合并');
    return _mergeSnapshots(parts);
  }

  /// 接口单次查询上限是 31 天，这里用 30 天，给边界留一天余量。
  static const int _maxSegmentDays = 30;

  List<(DateTime, DateTime)> _splitSegments(DateTime start, DateTime end) {
    // 官方上限是 31 天，「上月」正好 31 天，不必拆。
    if (end.difference(start).inDays <= 31) return [(start, end)];
    final segments = <(DateTime, DateTime)>[];
    var cursor = start;
    while (cursor.isBefore(end)) {
      // 用日历加法而不是 Duration，避免夏令时把零点挪成 23:00。
      var next =
          DateTime(cursor.year, cursor.month, cursor.day + _maxSegmentDays);
      if (next.isAfter(end)) next = end;
      segments.add((cursor, next));
      cursor = next;
    }
    return segments;
  }

  /// 合并多段结果：同一个 Key 的点全部摊平，再按「日期 + 小时 + 模型」去重累加。
  UsageSnapshot _mergeSnapshots(List<UsageSnapshot> parts) {
    final buckets = <String, List<KeyUsagePoint>>{};
    final names = <String, String>{};
    final modelsByKey = <String, List<String>>{};
    final allModels = <String>{};

    for (final part in parts) {
      allModels.addAll(part.models);
      for (final group in part.groups) {
        final id = group.trackingId.isNotEmpty
            ? group.trackingId
            : (group.keyName.isNotEmpty
                ? 'name:${group.keyName}'
                : 'untracked');
        buckets.putIfAbsent(id, () => []).addAll(group.points);
        if (group.keyName.isNotEmpty) {
          names.putIfAbsent(id, () => group.keyName);
        }
        final models = modelsByKey.putIfAbsent(id, () => []);
        for (final model in group.models) {
          if (model.isNotEmpty && !models.contains(model)) models.add(model);
        }
      }
    }
    return _assembleSnapshot(buckets, names, modelsByKey, allModels);
  }

  /// 把「Key → 点集」组装成快照，单段与多段合并共用同一套收尾逻辑。
  UsageSnapshot _assembleSnapshot(
    Map<String, List<KeyUsagePoint>> buckets,
    Map<String, String> names,
    Map<String, List<String>> modelsByKey,
    Set<String> allModels,
  ) {
    final groups = <KeyUsageGroup>[];
    for (final entry in buckets.entries) {
      groups.add(KeyUsageGroup(
        keyName: names[entry.key] ?? '',
        trackingId: entry.key.startsWith('name:') ? '' : entry.key,
        models: modelsByKey[entry.key] ?? const [],
        points: _mergePoints(entry.value),
      ));
    }
    groups.sort((a, b) => b.totalCost.compareTo(a.totalCost));
    return UsageSnapshot(groups: groups, models: allModels.toList());
  }

  Future<UsageSnapshot> _fetchUsageSegment(
    DateTime start,
    DateTime end,
    String? trackingId,
    DateTime now,
  ) async {
    final query = <String, String>{
      'start': '${start.millisecondsSinceEpoch ~/ 1000}',
      'end': '${end.millisecondsSinceEpoch ~/ 1000}',
      'tz': '${-now.timeZoneOffset.inSeconds}',
      if (trackingId != null && trackingId.isNotEmpty)
        'api_key_tracking_id': trackingId,
    };

    final amount = await _fetchAmountSeries(query);
    final cost = await _fetchCostSeries(query);
    // 两个接口都挂掉才是真的没数据；只挂一个时另一半仍然有用。
    if (amount.failed && cost.failed) {
      throw const ApiException(ApiCodes.network, '用量接口暂时不可用，请稍后重试');
    }

    final buckets = <String, List<KeyUsagePoint>>{};
    final names = <String, String>{};
    final modelsByKey = <String, List<String>>{};
    final allModels = <String>{...amount.models, ...cost.models};

    void absorb(List<KeyUsageGroup> series) {
      for (final group in series) {
        final id = group.trackingId.isNotEmpty
            ? group.trackingId
            : (group.keyName.isNotEmpty
                ? 'name:${group.keyName}'
                : 'untracked');
        buckets.putIfAbsent(id, () => []).addAll(group.points);
        if (group.keyName.isNotEmpty) {
          names.putIfAbsent(id, () => group.keyName);
        }
        final models = modelsByKey.putIfAbsent(id, () => []);
        for (final model in group.models) {
          if (model.isNotEmpty && !models.contains(model)) models.add(model);
          if (model.isNotEmpty) allModels.add(model);
        }
      }
    }

    absorb(amount.series);
    absorb(cost.series);
    return _assembleSnapshot(buckets, names, modelsByKey, allModels);
  }

  /// 同一时间槽的点累加：amount 与 cost 是两份独立数据，必须按 date+hour 合并。
  /// 模型也参与合并键，否则 flash 与 pro 会在同一格里相加，再也拆不开。
  List<KeyUsagePoint> _mergePoints(List<KeyUsagePoint> points) {
    final bySlot = <String, KeyUsagePoint>{};
    for (final point in points) {
      final slot = '${point.date}|${point.hour}|${point.model}';
      final current = bySlot[slot];
      bySlot[slot] = current == null
          ? point
          : KeyUsagePoint(
              date: current.date,
              hour: current.hour,
              model: current.model,
              tokens: current.tokens + point.tokens,
              requests: current.requests + point.requests,
              cost: current.cost + point.cost,
            );
    }
    return bySlot.values.toList()
      ..sort((x, y) => x.date.compareTo(y.date) == 0
          ? x.hour.compareTo(y.hour)
          : x.date.compareTo(y.date));
  }

  /// series 里的模型名。可能是字符串，也可能是 {name: ...} 对象。
  String _seriesModel(Map series) {
    final raw = series['model'];
    if (raw is String && raw.isNotEmpty) return raw;
    if (raw is Map) {
      for (final key in const ['name', 'label', 'model', 'model_name', 'id']) {
        final value = raw[key];
        if (value is String && value.isNotEmpty) return value;
      }
    }
    return '';
  }

  /// 接口的 models 字段结构不稳定，字符串、数组、对象都兼容一下。
  List<String> _parseModels(dynamic raw) {
    final out = <String>[];
    void add(dynamic value) {
      if (value is String) {
        if (value.isNotEmpty && !out.contains(value)) out.add(value);
      } else if (value is List) {
        for (final item in value) {
          add(item);
        }
      } else if (value is Map) {
        for (final key in const [
          'name',
          'label',
          'model',
          'model_name',
          'id'
        ]) {
          final candidate = value[key];
          if (candidate is String && candidate.isNotEmpty) {
            add(candidate);
            return;
          }
        }
      }
    }

    add(raw);
    return out;
  }

  Future<({List<KeyUsageGroup> series, List<String> models, bool failed})>
      _fetchAmountSeries(Map<String, String> query) async {
    try {
      final data = await _send(ApiConfig.usageByKeyAmount, query: query);
      final bizData = _bizMap(data);
      if (bizData == null) {
        return (
          series: const <KeyUsageGroup>[],
          models: const <String>[],
          failed: true
        );
      }
      final result = <KeyUsageGroup>[];
      for (final series in (bizData['series'] ?? [])) {
        if (series is! Map) continue;
        final keyInfo = series['api_key'];
        final trackingId =
            keyInfo is Map ? '${keyInfo['tracking_id'] ?? ''}' : '';
        final keyName = keyInfo is Map ? '${keyInfo['name'] ?? ''}' : '';
        final modelName = _seriesModel(series);
        final points = <KeyUsagePoint>[];
        for (final bucket in (series['buckets'] ?? [])) {
          if (bucket is! Map) continue;
          final (date, hour) = _bucketTime(bucket['time']);
          if (date.isEmpty) continue;
          final usage = bucket['usage'];
          var tokens = 0;
          var requests = 0;
          if (usage is Map) {
            tokens += _toNum(usage['PROMPT_CACHE_HIT_TOKEN']).toInt();
            tokens += _toNum(usage['PROMPT_CACHE_MISS_TOKEN']).toInt();
            tokens += _toNum(usage['RESPONSE_TOKEN']).toInt();
            requests += _toNum(usage['REQUEST']).toInt();
          }
          points.add(KeyUsagePoint(
            date: date,
            hour: hour,
            tokens: tokens,
            requests: requests,
            model: modelName,
          ));
        }
        if (points.isNotEmpty) {
          result.add(KeyUsageGroup(
            keyName: keyName,
            trackingId: trackingId,
            models: [if (modelName.isNotEmpty) modelName],
            points: points,
          ));
        }
      }
      return (
        series: result,
        models: _parseModels(bizData['models']),
        failed: false,
      );
    } on ApiException {
      return (
        series: const <KeyUsageGroup>[],
        models: const <String>[],
        failed: true
      );
    }
  }

  Future<({List<KeyUsageGroup> series, List<String> models, bool failed})>
      _fetchCostSeries(
    Map<String, String> query,
  ) async {
    try {
      final data = await _send(ApiConfig.usageByKeyCost, query: query);
      final bizData = _bizMap(data);
      if (bizData == null) {
        return (
          series: const <KeyUsageGroup>[],
          models: const <String>[],
          failed: true
        );
      }
      final result = <KeyUsageGroup>[];
      for (final currencyBlock in (bizData['data'] ?? [])) {
        if (currencyBlock is! Map) continue;
        for (final series in (currencyBlock['series'] ?? [])) {
          if (series is! Map) continue;
          final keyInfo = series['api_key'];
          final trackingId =
              keyInfo is Map ? '${keyInfo['tracking_id'] ?? ''}' : '';
          final keyName = keyInfo is Map ? '${keyInfo['name'] ?? ''}' : '';
          final modelName = _seriesModel(series);
          final points = <KeyUsagePoint>[];
          for (final bucket in (series['buckets'] ?? [])) {
            if (bucket is! Map) continue;
            final (date, hour) = _bucketTime(bucket['time']);
            if (date.isEmpty) continue;
            points.add(KeyUsagePoint(
              date: date,
              hour: hour,
              cost: _toNum(bucket['cost']),
              model: modelName,
            ));
          }
          if (points.isNotEmpty) {
            result.add(KeyUsageGroup(
              keyName: keyName,
              trackingId: trackingId,
              models: [if (modelName.isNotEmpty) modelName],
              points: points,
            ));
          }
        }
      }
      return (
        series: result,
        models: _parseModels(bizData['models']),
        failed: false,
      );
    } on ApiException {
      return (
        series: const <KeyUsageGroup>[],
        models: const <String>[],
        failed: true
      );
    }
  }

  /// 登录设备列表。与官方「登录设备」页同一个接口，返回 biz_data.auth_tokens。
  Future<List<LoginDevice>> fetchLoginDevices() async {
    final data = await _send(ApiConfig.authTokenList);
    final map = _bizMap(data) ?? const {};
    final tokens = map['auth_tokens'] ?? map['tokens'] ?? [];
    final devices = <LoginDevice>[];
    for (final item in tokens) {
      if (item is! Map) continue;
      final label = item['label'];
      // 官方不同端返回的 os 值格式不一致（枚举、数字、完整名称都见过），
      // 原样记一条日志，界面上认不出时能据此补充映射。
      appLog.info(
          'Devices',
          '设备 ${item['device_name'] ?? '?'} 的 os 原始值：'
              '${item['os'] ?? '(空)'}');
      devices.add(LoginDevice(
        tokenId: '${item['token_id'] ?? ''}',
        name: '${item['device_name'] ?? ''}',
        os: '${item['os'] ?? ''}',
        createdAt: _formatTimestamp(item['created_at']),
        isCurrent: item['is_current'] == true,
        label: label is Map ? '${label['text'] ?? ''}' : '',
      ));
    }
    return devices;
  }

  /// 注销单个登录设备（撤销该设备的登录令牌）。
  Future<void> revokeLoginDevice(String tokenId) async {
    if (tokenId.isEmpty) {
      throw const ApiException(ApiCodes.clientUnknown, '缺少设备标识，无法注销');
    }
    await _send(ApiConfig.authTokenRevoke, method: 'POST', body: {
      'token_id': tokenId,
    });
  }

  /// 登出所有设备：官方设置页的同一个动作，成功后本机凭证也一起失效。
  ///
  /// 账号令牌服务在 chat 域，但平台域也有一个同名入口，
  /// 万一 chat 域不认这份凭证就换一个再试，别让退出直接卡住。
  Future<void> logoutAllSessions() async {
    try {
      await _send(ApiConfig.logoutAllSessions, method: 'POST', body: const {});
    } on ApiException catch (e) {
      if (e.code != ApiCodes.invalidToken) rethrow;
      appLog.warn('Devices', 'chat 域登出未通过，改走平台域重试');
      await _send(ApiConfig.platformLogoutAllSessions,
          method: 'POST', body: const {});
    }
  }

  Future<List<ApiKeyInfo>> fetchApiKeys() async {
    final data = await _send(ApiConfig.apiKeys);
    final items = (data is Map ? data['api_keys'] ?? data['keys'] : data) ?? [];
    final result = <ApiKeyInfo>[];
    for (final item in items) {
      if (item is! Map) continue;
      // 官方返回 created_at 是秒级时间戳；前端乘以 1000 得到毫秒。
      final rawCreated = item['created_at'];
      final createdMs = rawCreated is num
          ? (rawCreated * 1000).round()
          : (int.tryParse('$rawCreated') ?? 0);
      final tracking = item['tracking_id'];
      result.add(ApiKeyInfo(
        sensitiveId: '${item['sensitive_id'] ?? item['id'] ?? ''}',
        name: '${item['name'] ?? ''}',
        masked:
            '${item['redacted_key'] ?? item['key'] ?? item['prefix'] ?? ''}',
        createdAt: _formatTimestamp(rawCreated),
        createdAtMs: createdMs,
        // 官方把字面量 "null" 视作无 tracking_id。
        trackingId:
            (tracking == null || '$tracking' == 'null') ? '' : '$tracking',
      ));
    }
    return result;
  }

  String _formatTimestamp(dynamic timestamp) {
    if (timestamp is! num) return '${timestamp ?? ''}';
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * 1000);
    return date.toLocal().toString().substring(0, 16);
  }

  /// 创建 Key。payload 严格对齐官方前端 fg()：
  /// {action, name, redacted_key, created_at, tracking_id, is_exp}
  Future<CreatedApiKey> createApiKey(String name) async {
    final data = await _send(
      ApiConfig.editApiKeys,
      method: 'POST',
      body: {
        'action': ApiConfig.keyActionCreate,
        'name': name,
        'redacted_key': null,
        'created_at': null,
        'tracking_id': null,
        'is_exp': false,
      },
    );
    final map = data is Map ? data : <String, dynamic>{};
    // 官方前端创建成功后直接把响应的 api_key.sensitive_id 拿去展示和复制
    // （fc 组件里 g(o.sensitiveId) 存进展示态），说明创建响应中的
    // sensitive_id 就是完整明文 Key；列表接口里的同名字段则是脱敏值。
    // 这里以 sensitive_id 为主，其余字段仅作兼容兜底。
    final rawKey = map['api_key'] ?? map['apiKey'];
    final keyData = rawKey is Map ? rawKey : const <String, dynamic>{};
    final candidate = _pickText([
      keyData['sensitive_id'],
      keyData['sensitiveId'],
      map['sensitive_id'],
      map['sensitiveId'],
      keyData['key'],
      keyData['plain_key'],
      map['key'],
      map['plain_key'],
    ]);
    final fullKey = _looksLikeFullKey(candidate) ? candidate : '';
    return CreatedApiKey(
      sensitiveId: candidate.isNotEmpty
          ? candidate
          : '${keyData['sensitive_id'] ?? map['sensitive_id'] ?? ''}',
      name: '${keyData['name'] ?? map['name'] ?? name}',
      fullKey: fullKey,
    );
  }

  /// 取第一个非空字符串，用于兼容不同版本的字段命名。
  static String _pickText(List<dynamic> candidates) {
    for (final value in candidates) {
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  /// 判断是否是可直接使用的完整 Key。
  ///
  /// 平台返回的脱敏值通常形如 `sk-****abcd`，长度偏短且含星号。
  /// 这里只接受形似完整 Key 的字符串：宁可提示"没拿到明文"，
  /// 也不把一个残缺值交给用户，免得粘贴进代码后白白 401。
  static bool _looksLikeFullKey(String value) {
    if (value.length < 24) return false;
    if (!value.startsWith('sk-')) return false;
    if (value.contains('*')) return false;
    return true;
  }

  /// 删除 Key。payload 严格对齐官方前端 fg() 的 delete 分支：
  /// 除了 action/redacted_key，还必须回传 name、created_at（秒）、tracking_id。
  Future<void> deleteApiKey(ApiKeyInfo key) async {
    await _send(
      ApiConfig.editApiKeys,
      method: 'POST',
      body: {
        'action': ApiConfig.keyActionDelete,
        'name': null,
        'redacted_key': key.sensitiveId,
        // 官方把毫秒时间戳除以 1000 回传；无时间戳时传 null。
        'created_at': key.createdAtMs > 0 ? key.createdAtMs / 1000 : null,
        'tracking_id': key.trackingId.isEmpty ? null : key.trackingId,
      },
    );
  }

  /// 生成支付幂等键，格式对齐官方 `crypto.randomUUID()` 的 UUID v4。
  /// 不依赖 dart:math 之外的包：时间戳 + 安全随机填充，保证每次下单唯一且非空。
  static String _newRequestId() {
    final random = math.Random();
    String hex(int len) {
      final buffer = StringBuffer();
      for (var i = 0; i < len; i++) {
        buffer.write(random.nextInt(16).toRadixString(16));
      }
      return buffer.toString();
    }

    final millis = DateTime.now().millisecondsSinceEpoch
        .toRadixString(16)
        .padLeft(12, '0');
    return '${millis.substring(0, 8)}-${millis.substring(8, 12)}-4${hex(3)}-'
        '${(random.nextInt(4) + 8).toRadixString(16)}${hex(3)}-${hex(12)}';
  }

  Future<PaymentOrder> createPayment(
    String amount,
    String method, {
    String terminal = AppConstants.terminalWeb,
  }) async {
    final normalizedAmount = normalizePaymentAmount(amount);
    if (normalizedAmount == null) {
      throw const ApiException(ApiCodes.clientUnknown, '金额需在 1–100000 元之间');
    }
    final paymentMethod = AppConstants.supportedPayMethods.contains(method)
        ? method
        : AppConstants.payWechat;
    final orderInfo = <String, dynamic>{
      'payment_method_type': paymentMethod,
      'amount': normalizedAmount,
      'currency': 'CNY',
      // 官方用 crypto.randomUUID() 生成非空幂等键，空串可能被网关拒。
      'request_id': _newRequestId(),
    };
    // os_type 在官方请求体里位于顶层，和 terminal_type 同级，不在 order_info 内。
    final body = <String, dynamic>{
      'order_info': orderInfo,
      'terminal_type': terminal,
      if (terminal == AppConstants.terminalWap) 'os_type': 'ANDROID',
    };
    final data = await _send(
      ApiConfig.payments,
      method: 'POST',
      body: body,
    );
    final map = data is Map ? data : <String, dynamic>{};
    // 支付链接官方可能放在不同字段，逐个兜底，避免空链接生成一张废二维码。
    final orderId = '${map['payment_order_id'] ?? map['order_id'] ?? ''}';
    final payUrl = [
      map['url'],
      map['pay_url'],
      map['qrcode'],
      map['qr_code'],
      map['checkout_url'],
    ].map((v) => v == null ? '' : '$v').firstWhere((v) => v.isNotEmpty, orElse: () => '');
    return PaymentOrder(
      orderId: orderId,
      payUrl: payUrl,
      amount: '${map['amount'] ?? amount}',
      method: method,
    );
  }

  /// 查询订单支付状态。
  ///
  /// capture 接口返回体里状态字段可能叫 status / payment_order_status /
  /// state，值大小写不一，这里统一归一成 SUCCESS / PENDING / FAILED / ''。
  /// 接口不通或字段缺失时返回空串，由调用方决定是否继续轮询，不抛异常打断 UI。
  Future<String> queryPaymentStatus(String orderId) async {
    if (orderId.isEmpty) return '';
    try {
      final data = await _send(ApiConfig.paymentCapture(orderId));
      final map = data is Map ? data : <String, dynamic>{};
      final raw = map['payment_order_status'] ?? map['status'] ?? map['state'] ?? '';
      final status = '$raw'.toUpperCase();
      // 网关有时把订单包一层，再找一次。
      final nested = map['payment_order'] ?? map['order'];
      if (status.isEmpty && nested is Map) {
        final inner = nested['payment_order_status'] ?? nested['status'] ?? '';
        return '$inner'.toUpperCase();
      }
      return status;
    } on ApiException catch (e) {
      appLog.warn('Pay', '查询支付状态失败：$orderId', e.message);
      return '';
    } catch (e) {
      appLog.warn('Pay', '查询支付状态异常：$orderId', e);
      return '';
    }
  }
}
