// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/deepseek_api.dart';
import 'api_exception.dart';
import 'constants.dart';
import 'app_log.dart';

/// 短信验证码登录的提交通道。
///
/// 为什么不直接用 http 打接口：`login_by_mobile_sms` 在网关侧挂了两道闸——
/// 请求体必须用 RSA-OAEP 换出的 AES 密钥加密，并附带 `x-request-encryption-key`；
/// 同时还要先取 guest PoW 挑战、解出 `X-DS-Guest-PoW-Response`。
/// 后者用的是一套字节序被改过的 Keccak 变体，Dart 里复刻既啰嗦又容易随版本失效。
///
/// 所以这里让一个**完全不可见**的 WebView 去跑官方前端：它自己取挑战、解 PoW、
/// 加密请求体、处理风控，我们只做三件事——填手机号和验证码、点登录、把
/// `localStorage.userToken` 读回来。用户看到的界面仍然是原生的。
class WebSmsLogin {
  const WebSmsLogin._();

  /// 提交一次验证码登录，成功返回网页签发的 token。
  ///
  /// 失败会抛 [ApiException]，消息已经是能直接展示的中文。
  static Future<String> submit(
    BuildContext context, {
    required String phone,
    required String code,
  }) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(ApiConfig.webUserAgent)
      ..setBackgroundColor(const Color(0xFF000000));

    final completer = Completer<String>();
    OverlayEntry? entry;
    Timer? watchdog;
    bool finished = false;

    void cleanup() {
      watchdog?.cancel();
      entry?.remove();
      entry = null;
    }

    void succeed(String token) {
      if (finished) return;
      finished = true;
      cleanup();
      if (!completer.isCompleted) completer.complete(token);
    }

    void fail(String message) {
      if (finished) return;
      finished = true;
      cleanup();
      appLog.warn('Auth', '短信登录未通过：$message');
      if (!completer.isCompleted) {
        completer.completeError(ApiException(ApiCodes.clientUnknown, message));
      }
    }

    /// 拿到业务结果后读 token：登录成功后前端会把凭证写进 localStorage，
    /// 但写盘和跳转不是同一帧的事，所以给几轮重试。
    Future<void> grabToken() async {
      for (var i = 0; i < 25; i++) {
        final token = await _readToken(controller);
        if (token != null && token.isNotEmpty) {
          appLog.info('Auth', '短信验证码登录成功');
          succeed(token);
          return;
        }
        await Future.delayed(const Duration(milliseconds: 400));
        if (finished) return;
      }
      fail('登录已通过但没有拿到凭证，请重试或改用微信扫码');
    }

    controller
      ..addJavaScriptChannel(
        'DsLogin',
        onMessageReceived: (message) async {
          Map<String, dynamic> data;
          try {
            data = jsonDecode(message.message) as Map<String, dynamic>;
          } catch (_) {
            return;
          }
          if (data['t'] == 'captcha') {
            fail('这次登录要求人机验证，请重试一次');
            return;
          }
          if (data['t'] != 'result') return;
          final bizCode = data['code'] is int ? data['code'] as int : -1;
          final bizMsg = (data['msg'] as String?) ?? '';
          if (bizCode == 0) {
            await grabToken();
          } else {
            fail(_friendly(bizMsg, bizCode));
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            await _installHooks(controller);
            await Future.delayed(const Duration(milliseconds: 900));
            await _fillAndSubmit(controller, phone: phone, code: code);
          },
          onWebResourceError: (e) {
            if (e.errorCode == -3 || finished) return;
            fail('登录页加载失败（${e.errorCode}），请检查网络');
          },
        ),
      )
      ..loadRequest(Uri.parse(ApiConfig.webSignInUrl));

    final created = OverlayEntry(
      builder: (_) => Positioned(
        // 放到屏幕外：既参与布局、让 JS 能正常跑，又完全不出现在用户视野里。
        left: -1400,
        top: 0,
        width: 400,
        height: 820,
        child: WebViewWidget(controller: controller),
      ),
    );
    entry = created;
    overlay.insert(created);

    watchdog = Timer(const Duration(seconds: 35), () {
      fail('登录超时，请检查网络后重试');
    });

    return completer.future;
  }

  /// 拦截登录接口的响应，顺便盯一眼有没有弹出人机验证。
  static Future<void> _installHooks(WebViewController controller) async {
    const script = r"""
(function(){
  if (window.__dsSmsHooked) return 'ok';
  window.__dsSmsHooked = true;

  function post(obj){ try { DsLogin.postMessage(JSON.stringify(obj)); } catch(e){} }

  function parse(text){
    try {
      var j = JSON.parse(text);
      var d = j && j.data;
      if (d && typeof d.biz_code === 'number') {
        post({t:'result', code:d.biz_code, msg:d.biz_msg || ''});
        return true;
      }
    } catch(e){}
    return false;
  }

  var of = window.fetch;
  if (of) {
    window.fetch = function(){
      var p = of.apply(this, arguments);
      try {
        var a = arguments[0];
        var url = typeof a === 'string' ? a : ((a && a.url) || '');
        if (url.indexOf('login_by_mobile_sms') >= 0) {
          p.then(function(r){ return r.clone().text(); })
           .then(function(t){ if (!parse(t)) post({t:'result', code:-1, msg:'响应格式异常'}); })
           .catch(function(){ post({t:'result', code:-1, msg:'网络异常'}); });
        }
      } catch(e){}
      return p;
    };
  }

  var oo = XMLHttpRequest.prototype.open;
  var os = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(m, u){ this.__dsUrl = u; return oo.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function(){
    var self = this;
    try {
      if (String(self.__dsUrl || '').indexOf('login_by_mobile_sms') >= 0) {
        self.addEventListener('load', function(){
          if (!parse(self.responseText)) post({t:'result', code:-1, msg:'响应格式异常'});
        });
      }
    } catch(e){}
    return os.apply(this, arguments);
  };

  // 万一风控又要求人机验证，早点告诉原生，别让用户干等。
  setInterval(function(){
    if (window.__dsSmsCaptcha) return;
    if (document.querySelector('.ds-modal-wrapper')) {
      window.__dsSmsCaptcha = true;
      post({t:'captcha'});
    }
  }, 400);

  return 'ok';
})()
""";
    try {
      await controller.runJavaScript(script);
    } catch (e) {
      appLog.warn('Auth', '注入登录钩子失败', e);
    }
  }

  /// 填手机号 + 验证码，然后点「登录」。
  static Future<void> _fillAndSubmit(
    WebViewController controller, {
    required String phone,
    required String code,
  }) async {
    final safePhone = phone.replaceAll("'", '');
    final safeCode = code.replaceAll("'", '');
    final script = """
(function(){
  var phone = '$safePhone';
  var code = '$safeCode';

  function setVal(el, v){
    var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    setter.call(el, v);
    el.dispatchEvent(new Event('input', {bubbles:true}));
    el.dispatchEvent(new Event('change', {bubbles:true}));
  }

  function fill(){
    var phoneBox = null, codeBox = null;
    var inputs = document.querySelectorAll('input');
    for (var i = 0; i < inputs.length; i++) {
      var ph = inputs[i].getAttribute('placeholder') || '';
      if (!phoneBox && ph.indexOf('手机号') >= 0) phoneBox = inputs[i];
      if (!codeBox && ph.indexOf('验证码') >= 0) codeBox = inputs[i];
    }
    if (!phoneBox || !codeBox) return false;
    setVal(phoneBox, phone);
    setVal(codeBox, code);
    return true;
  }

  function clickLogin(){
    // 先点真正的按钮容器，没有就退到最内层的文字节点（事件会冒泡上去）。
    var nodes = document.querySelectorAll('button, .ds-button, [role=button]');
    for (var i = nodes.length - 1; i >= 0; i--) {
      if ((nodes[i].innerText || '').trim() === '登录') { nodes[i].click(); return true; }
    }
    var all = document.querySelectorAll('span, div');
    for (var j = all.length - 1; j >= 0; j--) {
      if ((all[j].innerText || '').trim() === '登录') { all[j].click(); return true; }
    }
    return false;
  }

  if (!fill()) {
    setTimeout(fill, 600);
    setTimeout(fill, 1500);
  }
  setTimeout(function(){ if (!clickLogin()) setTimeout(clickLogin, 900); }, 1100);
  return 'ok';
})()
""";
    try {
      await controller.runJavaScript(script);
    } catch (e) {
      appLog.warn('Auth', '自动填写登录信息失败', e);
    }
  }

  static Future<String?> _readToken(WebViewController controller) async {
    const script = r'''
(function(){
  var keys = ['userToken', 'deepseek_session'];
  for (var i = 0; i < keys.length; i++) {
    var raw = localStorage.getItem(keys[i]);
    if (!raw) continue;
    try {
      var obj = JSON.parse(raw);
      if (obj && typeof obj === 'object' && obj.value) return obj.value;
      if (typeof obj === 'string' && obj.length > 20) return obj;
    } catch (e) {
      if (raw.length > 20) return raw;
    }
  }
  return '';
})()
''';
    try {
      final result = await controller.runJavaScriptReturningResult(script);
      var value = result.toString().trim();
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

  /// 把服务端的英文业务码翻译成能看懂的话。
  static String _friendly(String raw, int code) {
    final upper = raw.toUpperCase();
    if (upper.contains('EXPIRED')) return '验证码已过期，请重新获取';
    if (upper.contains('INVALID') ||
        upper.contains('INCORRECT') ||
        upper.contains('MISMATCH')) {
      return '验证码不正确，请检查后重试';
    }
    if (upper.contains('TOO_MANY') ||
        upper.contains('FREQUENT') ||
        upper.contains('LIMIT')) {
      return '尝试太频繁，请稍后再试';
    }
    if (upper.contains('NOT_EXIST') || upper.contains('NOT_FOUND')) {
      return '这个手机号还没有注册，请先到官网注册';
    }
    if (upper.contains('BANNED')) return '账号已被限制登录';
    return raw.isEmpty ? '登录失败（错误码 $code）' : '登录失败：$raw';
  }
}
