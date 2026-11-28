// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'constants.dart';

/// App 内部统一异常。携带业务码与可直接展示给用户的中文消息。
class ApiException implements Exception {
  final int code;
  final String message;

  const ApiException(this.code, this.message);

  bool get isAuthExpired =>
      code == ApiCodes.invalidToken ||
      code == ApiCodes.missingToken ||
      code == HttpStatus.unauthorized;

  @override
  String toString() => message;
}

/// HTTP 状态码。
class HttpStatus {
  static const int ok = 200;
  static const int endRange = 300;
  static const int unauthorized = 401;
  static const int tooManyRequests = 429;
  static const int serverError = 500;
}
