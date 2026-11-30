// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:io';

import 'app_log.dart';

/// HTTPS 证书合法性守卫（防抓包）。
///
/// 原理：系统默认会为「用户手动安装的根证书」（Charles/Fiddler/HttpCanary
/// 这类抓包工具往系统装的 CA）签发证书链。这类证书在浏览器里也会被信任，
/// 但我们的 App 不该接受——一旦接受，账号令牌、请求内容全被中间人看到。
///
/// 这里的策略是 **只信任系统内置的可信 CA**：当 Dart 的证书校验已经判定
/// 这张证书「有问题」（onBadCertificate 被触发，典型就是自签名或私有 CA），
/// 直接拒绝，而不是像默认那样放行。系统信任的正规站点证书不会走到这个回调，
/// 所以正常联网完全不受影响，也不会因为官网换证书而误伤。
class CertificateGuard {
  CertificateGuard._();

  /// 全局开关。默认开启；极端情况下（企业内网自签环境）可在设置里关。
  static bool enabled = true;

  static bool _installed = false;

  /// 在 main() 里、任何网络请求之前调用一次。
  static void install() {
    if (_installed) return;
    _installed = true;
    HttpOverrides.global = _StrictHttpOverrides();
  }
}

/// 拒绝一切不被系统默认信任链的证书。
class _StrictHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback =
        (X509Certificate cert, String host, int port) {
      if (!CertificateGuard.enabled) return true;
      // 走到这里说明系统校验没通过（自签名 / 私有 CA / 抓包证书）。
      appLog.warn(
        'Security',
        '拒绝不可信证书：$host:$port（疑似抓包或自签名证书）',
        '${cert.subject} / ${cert.issuer}',
      );
      return false;
    };
    return client;
  }
}
