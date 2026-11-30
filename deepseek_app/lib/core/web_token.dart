// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'app_log.dart';

/// 从内嵌网页里把登录凭证捞出来。
///
/// 官方前端经过几次改版，凭证的落点并不固定：
///
/// - 老版本直接写 `localStorage.userToken`（值是 `{value: "..."}` 的 JSON）；
/// - 新版换成了 appkit 的 storage handle，可能只留在 `sessionStorage`；
/// - 有的入口（微信回调）只在服务端下发 `Set-Cookie`，页面里根本看不到；
/// - 最兜底的一种：页面已登录，凭证只活在 JS 内存里，但每个接口请求都会带上
///   `Authorization: Bearer ...`。
///
/// 只赌其中一条就会「明明登录成功却拿不到凭证」，所以这里四路同时探：
/// 注入探针抓请求头与存储写入，原生侧再轮询存储、轮询 Cookie 作为兜底。
class WebToken {
  const WebToken._();

  /// 判定一个字符串像不像凭证。官方凭证是长串无空格的 base64url。
  static bool _looksLikeToken(String value) =>
      value.length >= 24 &&
      !value.contains(' ') &&
      !value.contains('<') &&
      !value.contains('"');

  /// 把存储里读到的原始值解成真正的凭证。
  ///
  /// 兼容三种形态：裸串、`{"value":"..."}`、`"..."`（被再序列化一次的字符串）。
  static String? parseStored(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('{') || trimmed.startsWith('"')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is String) return _looksLikeToken(decoded) ? decoded : null;
        if (decoded is Map) {
          for (final key in const ['value', 'token', 'access_token']) {
            final value = decoded[key];
            if (value is String && _looksLikeToken(value)) return value;
          }
        }
      } catch (_) {
        // 不是 JSON，按裸串处理。
      }
    }
    return _looksLikeToken(trimmed) ? trimmed : null;
  }

  /// 在页面里注入探针并持续上报凭证。
  ///
  /// 抓三样东西：fetch / XHR 的 `Authorization` 头、`localStorage` 与
  /// `sessionStorage` 里的 `userToken`、以及 `document.cookie`。
  /// 通过 [channel] 上报，消息形如 `{"t":"token","v":"..."}`。
  static Future<void> installProbe(
    WebViewController controller, {
    String channel = 'DsToken',
  }) async {
    final script = r"""
(function(){
  var CH = '__CHANNEL__';
  if (window.__dsProbeChannel === CH) { return 'ok'; }
  window.__dsProbeChannel = CH;

  function post(v){
    try {
      var ch = window[CH];
      if (ch && ch.postMessage) ch.postMessage(JSON.stringify({t:'token', v:v}));
    } catch(e){}
  }
  function ok(v){
    return typeof v === 'string' && v.length >= 24 && v.indexOf(' ') < 0 && v.indexOf('<') < 0;
  }

  function fromHeader(h){
    try {
      if (!h) return;
      var v = null;
      if (typeof h.get === 'function') { v = h.get('authorization'); }
      else if (Object.prototype.toString.call(h) === '[object Array]') {
        for (var i = 0; i < h.length; i++) {
          if (String(h[i][0]).toLowerCase() === 'authorization') v = h[i][1];
        }
      } else {
        for (var k in h) { if (String(k).toLowerCase() === 'authorization') v = h[k]; }
      }
      if (typeof v === 'string' && v.toLowerCase().indexOf('bearer ') === 0) {
        var t = v.slice(7).trim();
        if (ok(t)) post(t);
      }
    } catch(e){}
  }

  var of = window.fetch;
  if (of && !of.__dsWrapped) {
    var wrapped = function(input, init){
      try {
        if (init && init.headers) fromHeader(init.headers);
        if (input && input.headers) fromHeader(input.headers);
      } catch(e){}
      return of.apply(this, arguments);
    };
    wrapped.__dsWrapped = true;
    window.fetch = wrapped;
  }

  try {
    var osrh = XMLHttpRequest.prototype.setRequestHeader;
    if (!osrh.__dsWrapped) {
      var nsrh = function(k, v){
        try {
          if (String(k).toLowerCase() === 'authorization' &&
              typeof v === 'string' && v.toLowerCase().indexOf('bearer ') === 0) {
            var t = v.slice(7).trim();
            if (ok(t)) post(t);
          }
        } catch(e){}
        return osrh.apply(this, arguments);
      };
      nsrh.__dsWrapped = true;
      XMLHttpRequest.prototype.setRequestHeader = nsrh;
    }
  } catch(e){}

  function scan(){
    var keys = ['userToken','user_token','deepseek_session','deepseek-session',
                'dprt-token','dprt_token','token','access_token','accesstoken'];
    var stores = [];
    try { stores.push(window.localStorage); } catch(e){}
    try { stores.push(window.sessionStorage); } catch(e){}
    for (var s = 0; s < stores.length; s++) {
      // 先按已知键名找；再兜底遍历所有键，凡名字带 token/session 的都试。
      var all = [];
      try { for (var i=0;i<stores[s].length;i++) all.push(stores[s].key(i)); } catch(e){}
      var candidates = keys.concat(all.filter(function(k){
        var l = String(k).toLowerCase();
        return l.indexOf('token') >= 0 || l.indexOf('session') >= 0;
      }));
      for (var i = 0; i < candidates.length; i++) {
        var raw = null;
        try { raw = stores[s].getItem(candidates[i]); } catch(e){ continue; }
        if (!raw) continue;
        var v = raw;
        try {
          var o = JSON.parse(raw);
          if (o && typeof o === 'object') v = o.value || o.token || o.access_token || '';
          else if (typeof o === 'string') v = o;
        } catch(e){}
        if (ok(v)) { post(v); return; }
      }
    }
    // Cookie：逐个解析，凡名字像凭证且值像长串的都要，不再只认 userToken。
    try {
      var parts = document.cookie ? document.cookie.split(';') : [];
      for (var i=0;i<parts.length;i++) {
        var seg = parts[i].trim(); var eq = seg.indexOf('=');
        if (eq < 0) continue;
        var name = seg.slice(0, eq).trim().toLowerCase().replace(/[_-]/g,'');
        if (name.indexOf('token') < 0 && name.indexOf('session') < 0) continue;
        var c = decodeURIComponent(seg.slice(eq+1));
        if (ok(c)) { post(c); return; }
      }
    } catch(e){}
  }

  scan();
  try { setInterval(scan, 500); } catch(e){}
  return 'ok';
})()
""";
    try {
      await controller.runJavaScript(script.replaceAll('__CHANNEL__', channel));
    } catch (e) {
      appLog.warn('Auth', '注入凭证探针失败', e);
    }
  }

  /// 直接读一次页面里的存储（探针还没跑起来时的同步兜底）。
  static Future<String?> readFromPage(WebViewController controller) async {
    const script = r'''
(function(){
  function ok(v){
    return typeof v === 'string' && v.length >= 24 && v.indexOf(' ') < 0 && v.indexOf('<') < 0;
  }
  function un(raw){
    if (!raw) return '';
    var v = raw;
    try {
      var o = JSON.parse(raw);
      if (o && typeof o === 'object') v = o.value || o.token || '';
      else if (typeof o === 'string') v = o;
    } catch(e){}
    return v;
  }
  var keys = ['userToken','user_token','deepseek_session','deepseek-session',
              'dprt-token','dprt_token','token','access_token','accesstoken'];
  var stores = [];
  try { stores.push(window.localStorage); } catch(e){}
  try { stores.push(window.sessionStorage); } catch(e){}
  for (var s = 0; s < stores.length; s++) {
    var all = [];
    try { for (var j=0;j<stores[s].length;j++) all.push(stores[s].key(j)); } catch(e){}
    var candidates = keys.concat(all.filter(function(k){
      var l = String(k).toLowerCase();
      return l.indexOf('token') >= 0 || l.indexOf('session') >= 0;
    }));
    for (var i = 0; i < candidates.length; i++) {
      var raw = null;
      try { raw = stores[s].getItem(candidates[i]); } catch(e){ continue; }
      if (!raw) continue;
      var v = un(raw);
      if (ok(v)) return v;
    }
  }
  try {
    var parts = document.cookie ? document.cookie.split(';') : [];
    for (var i=0;i<parts.length;i++) {
      var seg = parts[i].trim(); var eq = seg.indexOf('=');
      if (eq < 0) continue;
      var name = seg.slice(0, eq).trim().toLowerCase().replace(/[_-]/g,'');
      if (name.indexOf('token') < 0 && name.indexOf('session') < 0) continue;
      var c = decodeURIComponent(seg.slice(eq+1));
      if (ok(c)) return c;
    }
  } catch(e){}
  return '';
})()
''';
    return _runString(controller, script);
  }

  /// 登录态可能落在的 Cookie 名。官方改版换过名字，全部兼容。
  ///
  /// 顺序有讲究：先认老牌的 usertoken / deepseek_session，再认新版可能的
  /// 会话 Cookie。凡是像凭证的长串都交给 [parseStored] 判定。
  static const Set<String> _tokenCookieNames = {
    'usertoken',
    'user_token',
    'deepseek_session',
    'deepseek-session',
    'dprt-token',
    'dprt_token',
    'session',
    'sessionid',
    'access_token',
    'accesstoken',
  };

  /// 从 WebView 的 Cookie 库里读。
  ///
  /// WebView 的 CookieManager 能读到 HttpOnly 的 Cookie，而 `document.cookie`
  /// 读不到。微信回调这类「只在响应头里下发登录态」的入口全靠这一步。
  ///
  /// 官网登录态可能写在 platform / chat / www 任一主机，甚至只挂在根域
  /// `.deepseek.com` 上——所以逐个域都查一遍，别只盯一个。
  static Future<String?> readFromCookies() async {
    const hosts = [
      'https://platform.deepseek.com',
      'https://chat.deepseek.com',
      'https://www.deepseek.com',
      'https://deepseek.com',
    ];
    for (final host in hosts) {
      try {
        final cookies =
            await WebViewCookieManager().getCookies(domain: Uri.parse(host));
        for (final cookie in cookies) {
          final name = cookie.name.toLowerCase().replaceAll(RegExp(r'[_\-]'), '');
          if (!_tokenCookieNames.any((n) => n.replaceAll(RegExp(r'[_\-]'), '') == name)) {
            continue;
          }
          final value = parseStored(cookie.value);
          if (value != null) return value;
        }
      } catch (e) {
        appLog.warn('Auth', '读取网页 Cookie 失败（$host）', e);
      }
    }
    return null;
  }

  /// 四条路合并探一次。
  static Future<String?> readOnce(WebViewController controller) async {
    final fromPage = await readFromPage(controller);
    if (fromPage != null && fromPage.isNotEmpty) return fromPage;
    return readFromCookies();
  }

  /// 轮询直到拿到凭证。
  ///
  /// [baseline] 是进入页面时的初始值：登录页可能残留上一次的凭证，
  /// 只有发生变化（或页面上本来就没有）才算本次登录成功。
  static Future<String?> wait(
    WebViewController controller, {
    String? baseline,
    Duration timeout = const Duration(seconds: 40),
    bool Function()? isAborted,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (isAborted?.call() ?? false) return null;
      final token = await readOnce(controller);
      if (token != null && token.isNotEmpty && token != baseline) return token;
      await Future.delayed(const Duration(milliseconds: 600));
    }
    return null;
  }

  /// 拿不到凭证时打印现场，只记长度不记内容，方便定位是哪一层断了。
  static Future<String> diagnose(WebViewController controller) async {
    const script = r'''
(function(){
  function len(fn){ try { var v = fn(); return v ? String(v).length : 0; } catch(e){ return -1; } }
  var out = {
    ls: len(function(){ return localStorage.getItem('userToken'); }),
    ss: len(function(){ return sessionStorage.getItem('userToken'); }),
    ck: len(function(){ return document.cookie; }),
    inputs: document.querySelectorAll('input').length,
    url: String(location.href).slice(0, 100)
  };
  return JSON.stringify(out);
})()
''';
    final raw = await _runString(controller, script);
    if (raw == null) return '页面脚本不可达';
    final cookies = await readFromCookies();
    return '$raw cookieToken=${cookies == null ? '无' : '有'}';
  }

  /// 跑一段返回字符串的 JS，处理 Android 端带引号的返回格式。
  static Future<String?> _runString(
      WebViewController controller, String script) async {
    try {
      final result = await controller.runJavaScriptReturningResult(script);
      var value = result.toString().trim();
      if (value == 'null' || value == 'undefined') return null;
      if (value.startsWith('"') && value.endsWith('"') && value.length > 2) {
        try {
          value = jsonDecode(value) as String;
        } catch (_) {
          value = value.substring(1, value.length - 1);
        }
      }
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }
}
