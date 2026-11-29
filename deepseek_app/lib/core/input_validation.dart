// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'constants.dart';

/// 中国大陆手机号：1 开头、第二段 3-9、共 11 位。
final RegExp mobilePattern = RegExp(r'^1[3-9]\d{9}$');

/// 邮箱：本地部分允许常见符号，域名至少一段点号。
final RegExp emailPattern =
    RegExp(r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$');

/// 6 位数字验证码。
final RegExp smsCodePattern = RegExp(r'^\d{6}$');

bool isValidMobile(String value) => mobilePattern.hasMatch(value);

bool isValidEmail(String value) => emailPattern.hasMatch(value);

/// 短信验证码固定 6 位数字；先 trim 再判断，避免空格混入后启动隐藏 WebView。
bool isValidSmsCode(String value) {
  final trimmed = value.trim();
  return smsCodePattern.hasMatch(trimmed);
}

/// 归一化充值金额。
///
/// `double.tryParse('NaN')` 会成功，且 `NaN < min` / `NaN > max` 均为 false，
/// 所以必须显式用 `isFinite` 拦掉 NaN 与各类无穷大。越界与非法输入返回 null，
/// 合法值统一保留两位小数，杜绝指数写法与多余小数位原样透传到下单接口。
String? normalizePaymentAmount(String raw) {
  final value = double.tryParse(raw.trim());
  if (value == null || !value.isFinite) return null;
  if (value < AppConstants.minRechargeAmount ||
      value > AppConstants.maxRechargeAmount) {
    return null;
  }
  return value.toStringAsFixed(2);
}
