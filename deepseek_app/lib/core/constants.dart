/// 通用业务常量（非接口地址）。
///
/// 所有接口地址与网络配置已统一收敛到 `lib/api/deepseek_api.dart` 的
/// `ApiConfig`，官方改版时只需改那一个类。
class AppConstants {
  // 充值金额限制（元）
  static const double minRechargeAmount = 1;
  static const double maxRechargeAmount = 100000;
  static const List<String> presetAmounts = ['10', '50', '100'];

  // 用量统计默认天数
  static const int defaultUsageRange = 7;

  // 支付方式
  static const String payWechat = 'WECHAT';
  static const String payAlipay = 'ALIPAY';
  static const String terminalWeb = 'WEB';
  static const String terminalWap = 'WAP';
  static const List<String> supportedPayMethods = [
    payWechat, payAlipay, 'ALIPAY_WAP', 'CMB_UNIONPAY',
  ];

  // 本地存储键
  static const String storageKeyToken = 'ds_web_token';
}

/// 服务端业务码。DeepSeek 网关把错误放在响应体 code 字段，HTTP 状态多为 200。
class ApiCodes {
  static const int success = 0;
  static const int missingToken = 40002;
  static const int invalidToken = 40003;

  // 客户端自定义错误码（负数，避免与服务端冲突）
  static const int clientUnknown = -1;
  static const int badResponse = -2;
  static const int timeout = -3;
  static const int noConnection = -4;
  static const int network = -5;
}
