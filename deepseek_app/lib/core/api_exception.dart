import 'constants.dart';

/// App 内部统一异常。携带业务码与可直接展示给用户的中文消息。
class ApiException implements Exception {
  final int code;
  final String message;

  const ApiException(this.code, this.message);

  bool get isAuthExpired => code == ApiCodes.invalidToken ||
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
