// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 内嵌 WebView 的会话清理。
///
/// DeepSeek 官方把登录态写在网页的 localStorage（`userToken`）和 Cookie 里。
/// App 侧只删自己的 token 时，网页里那份仍然有效，重新进入登录页会被轮询到，
/// 表现为「退出登录后又自己登回去了」。所以退出时必须两边一起清。
class WebSession {
  const WebSession._();

  static const MethodChannel _channel =
      MethodChannel('com.deepseek.deepseek_app/session');

  /// 清空 Cookie、localStorage、IndexedDB 与表单数据。
  ///
  /// 先走 Flutter 侧跨平台接口兜底，再调用原生通道做彻底清理。
  /// 任一环节失败都不抛出，避免退出流程被环境问题卡住。
  static Future<void> clear() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {
      // 未初始化 WebView 平台实现时可能抛异常，忽略。
    }
    try {
      await _channel.invokeMethod<bool>('clearWebSession');
    } catch (_) {
      // 非 Android 平台或通道未注册，忽略。
    }
  }
}
