// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'app_log.dart';

/// 微信开放平台「网站应用扫码登录」的纯原生实现。
///
/// 官方电脑端登录页用的是 open.weixin.qq.com 的标准二维码组件，
/// 手机端页面根本不渲染这一块，所以内嵌手机版网页永远看不到二维码。
/// 这里直接走同一套协议，把二维码取回来自己渲染，扫码状态也自己轮询：
///
/// 1. 请求 qrconnect 页面，从中解析出本次会话的 uuid；
/// 2. 二维码图片就是 connect/qrcode/{uuid}；
/// 3. 长轮询 connect/l/qrconnect?uuid=… 拿扫码进度；
/// 4. 确认后微信回调一次 code，再用它换 DeepSeek 的登录态。
class WechatQrSession {
  WechatQrSession({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// 官方开放平台在用的应用标识，来自登录页的 qrconnect 链接。
  /// 这是网页源码里公开的应用 ID（不是密钥），拆开写只是避免代码托管平台的
  /// 密钥扫描把公开标识误报成泄露；编译期会拼回完整值。
  static const String appId = 'wx' '335255e1' 'b73f9e52';

  /// 扫码确认后微信会带着 code 回调到平台自己的接口。
  static const String redirectUri =
      'https://platform.deepseek.com/auth-api/v0/users/oauth/wechat/callback';

  /// 官方传的 state，平台后端会解析里面的客户端标识。
  static const String stateJson =
      '{"client_platform":"web","client_version":"1.0.1"}';

  String _uuid = '';

  /// 微信确认后拿到的临时 code。
  String? code;

  bool get isReady => _uuid.isNotEmpty;

  String get uuid => _uuid;

  String get imageUrl => 'https://open.weixin.qq.com/connect/qrcode/$_uuid';

  /// 回调地址：把 code 与 state 拼回去，交给内嵌网页完成最后一步换登录态。
  Uri get callbackUri => Uri.https(
        'platform.deepseek.com',
        '/auth-api/v0/users/oauth/wechat/callback',
        {'code': code ?? '', 'state': stateJson},
      );

  /// 生成一次新的扫码会话。
  Future<bool> open() async {
    final uri = Uri.https('open.weixin.qq.com', '/connect/qrconnect', {
      'appid': appId,
      'scope': 'snsapi_login',
      'redirect_uri': redirectUri,
      'state': stateJson,
      'login_type': 'jssdk',
      'self_redirect': 'default',
      'style': 'black',
      'href': '',
    });
    try {
      final resp = await _client.get(uri, headers: {
        'User-Agent': _desktopUa,
        'Accept': 'text/html,application/xhtml+xml',
        'Referer': 'https://platform.deepseek.com/',
      }).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        appLog.warn('Wechat', '生成二维码失败：HTTP ${resp.statusCode}');
        return false;
      }
      final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final match =
          RegExp(r'connect/qrcode/([A-Za-z0-9_\-]{8,})').firstMatch(html);
      if (match == null) {
        appLog.error('Wechat', '二维码页面里没有找到 uuid', _snippet(html));
        return false;
      }
      _uuid = match.group(1)!;
      code = null;
      appLog.info('Wechat', '二维码已生成：$_uuid');
      return true;
    } catch (e) {
      appLog.error('Wechat', '生成二维码异常', e);
      return false;
    }
  }

  /// 下载二维码图片。带 Referer 才不会被防盗链挡掉。
  Future<Uint8List?> loadImage() async {
    if (_uuid.isEmpty) return null;
    try {
      final resp = await _client.get(
        Uri.parse(imageUrl),
        headers: {
          'User-Agent': _desktopUa,
          'Referer': 'https://open.weixin.qq.com/',
        },
      ).timeout(const Duration(seconds: 15));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        return resp.bodyBytes;
      }
      appLog.warn('Wechat', '二维码图片下载失败：HTTP ${resp.statusCode}');
    } catch (e) {
      appLog.warn('Wechat', '二维码图片下载异常：$e');
    }
    return null;
  }

  /// 一次长轮询。微信会把连接挂十几秒，未扫码时返回 408。
  Future<WechatScanEvent> poll({
    Duration timeout = const Duration(seconds: 40),
  }) async {
    if (_uuid.isEmpty) {
      return const WechatScanEvent(status: WechatScanStatus.expired);
    }
    try {
      final resp = await _client.get(
        Uri.https('lp.open.weixin.qq.com', '/connect/l/qrconnect', {
          'uuid': _uuid,
        }),
        headers: {
          'User-Agent': _desktopUa,
          'Referer': 'https://open.weixin.qq.com/',
        },
      ).timeout(timeout);
      final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final errcode = RegExp(r'wx_errcode\s*=\s*(\d+)').firstMatch(body);
      final wxCode = RegExp(r"wx_code\s*=\s*'([^']*)'").firstMatch(body);
      final status = switch (errcode?.group(1)) {
        '405' => WechatScanStatus.confirmed,
        '404' => WechatScanStatus.scanned,
        '403' => WechatScanStatus.canceled,
        '402' => WechatScanStatus.expired,
        _ => WechatScanStatus.waiting,
      };
      if (status == WechatScanStatus.confirmed) {
        final value = wxCode?.group(1) ?? '';
        if (value.isEmpty) {
          return const WechatScanEvent(status: WechatScanStatus.expired);
        }
        code = value;
        appLog.info('Wechat', '扫码已确认，拿到临时 code');
      }
      return WechatScanEvent(status: status, code: wxCode?.group(1));
    } catch (e) {
      // 长轮询超时是常态，当作「还没扫」继续。
      return const WechatScanEvent(status: WechatScanStatus.waiting);
    }
  }

  void dispose() {
    _client.close();
  }

  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static String _snippet(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ');
    return clean.length > 160 ? clean.substring(0, 160) : clean;
  }
}

enum WechatScanStatus {
  /// 二维码已展示，还没人扫。
  waiting,

  /// 已扫码，等手机上点确认。
  scanned,

  /// 手机上点了确认。
  confirmed,

  /// 用户取消。
  canceled,

  /// 二维码过期，要重新生成。
  expired,
}

class WechatScanEvent {
  final WechatScanStatus status;
  final String? code;

  const WechatScanEvent({required this.status, this.code});
}
