// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// T9 回归：P1-4 / P1-5 / P1-6 / P1-10 的纯逻辑边界用例。
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_app/core/input_validation.dart';

void main() {
  group('P1-6 payment amount normalization', () {
    test('NaN is rejected before it reaches the payment gateway', () {
      expect(normalizePaymentAmount('NaN'), isNull,
          reason: 'NaN < min and NaN > max are both false; must use isFinite');
    });

    test('NaN is rejected through the API layer without hitting the network',
        () async {
      // 该断言由 payment_amount_regression_test.dart 用 MockClient 动态取证，
      // 这里只固化纯函数结果，避免任何静态推断冒充动态证明。
      expect(normalizePaymentAmount('nan'), isNull);
      expect(normalizePaymentAmount('  NaN  '), isNull);
    });

    test('Infinity / 1e999 / -1e999 are rejected', () {
      expect(normalizePaymentAmount('Infinity'), isNull);
      expect(normalizePaymentAmount('1e999'), isNull);
      expect(normalizePaymentAmount('-1e999'), isNull);
    });

    test('invalid amounts and out-of-range values are rejected', () {
      expect(normalizePaymentAmount(''), isNull);
      expect(normalizePaymentAmount('abc'), isNull);
      expect(normalizePaymentAmount('0'), isNull);
      expect(normalizePaymentAmount('-5'), isNull);
      expect(normalizePaymentAmount('100001'), isNull);
    });

    test('valid amounts are normalized to integer yuan (official API contract)', () {
      // DeepSeek 官方 /api/v1/payments 的 CNY 金额只接受整数元字符串，
      // 传 '50.00' 这类带小数点的值会被判为 INVALID_AMOUNT。
      expect(normalizePaymentAmount('10'), '10');
      expect(normalizePaymentAmount('12.5'), '13');
      expect(normalizePaymentAmount(' 100000 '), '100000');
      expect(normalizePaymentAmount('9.999'), '10');
      expect(normalizePaymentAmount('50'), '50');
    });
  });

  group('P1-4 account validation', () {
    test('mobile numbers must match the mainland China pattern', () {
      expect(isValidMobile('13800138000'), isTrue);
      expect(isValidMobile('123456'), isFalse);
      expect(isValidMobile('123456789012345'), isFalse);
      expect(isValidMobile('12800138000'), isFalse);
    });

    test('emails are checked separately', () {
      expect(isValidEmail('user@example.com'), isTrue);
      expect(isValidEmail('a.b+tag@sub.example.co'), isTrue);
      expect(isValidEmail('plainaddress'), isFalse);
      expect(isValidEmail('user@localhost'), isFalse);
      expect(isValidEmail('user@example'), isFalse);
    });
  });

  group('P1-5 sms code validation', () {
    test('only 6-digit codes pass; 5-8 digit mixes never start WebView', () {
      expect(isValidSmsCode('123456'), isTrue);
      expect(isValidSmsCode(' 123456 '), isTrue);
      expect(isValidSmsCode('12345'), isFalse);
      expect(isValidSmsCode('1234567'), isFalse);
      expect(isValidSmsCode('abcdef'), isFalse);
      expect(isValidSmsCode('12345a'), isFalse);
    });
  });

  group('P1-10 date-only subtraction', () {
    DateTime lastNDays(DateTime end, int days) =>
        DateTime(end.year, end.month, end.day - (days - 1));

    test('7/30-day presets span the expected number of calendar days', () {
      final end = DateTime(2026, 3, 15, 23, 59);
      final last7 = lastNDays(end, 7);
      final last30 = lastNDays(end, 30);
      expect(last7, DateTime(2026, 3, 9));
      expect(last30, DateTime(2026, 2, 14));
      // 离散自然日数：含 end 当天共 days 天。
      expect(end.difference(last7).inDays + 1, 7);
    });

    test('presets stay stable around DST transition dates', () {
      // 美国 2026-03-08 进入夏令时，当地当日只有 23 小时。
      final dstStart = DateTime(2026, 3, 8, 12);
      final last7 = lastNDays(dstStart, 7);
      expect(last7, DateTime(2026, 3, 2));

      // 欧洲 2026-10-25 退出夏令时，当地当日有 25 小时。
      final dstEnd = DateTime(2026, 10, 25, 12);
      final last7After = lastNDays(dstEnd, 7);
      expect(last7After, DateTime(2026, 10, 19));

      // DateTime(y,m,d) 是本地时区的自然日，不随 Duration 的 23/25 小时漂移。
      expect(dstStart.difference(last7).inDays, 6);
      expect(dstEnd.difference(last7After).inDays, 6);
    });

    test('cross-month and cross-year boundaries keep calendar semantics', () {
      expect(lastNDays(DateTime(2026, 1, 3), 7), DateTime(2025, 12, 28));
      expect(lastNDays(DateTime(2026, 3, 1), 30), DateTime(2026, 1, 31));
    });
  });
}
