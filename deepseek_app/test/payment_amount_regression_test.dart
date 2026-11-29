// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// T9 / P1-6 动态证明：NaN 在 API 层被拦截，不会到达下单网络请求。
// 复用 PR #3 的 MockClient 探针模式，断言「期望行为」而非 KNOWN GAP。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/core/api_exception.dart';
import 'package:deepseek_app/core/constants.dart';

void main() {
  late List<String> submittedAmounts;
  late DeepSeekApi api;

  setUp(() {
    submittedAmounts = <String>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final order = body['order_info'] as Map<String, dynamic>;
      submittedAmounts.add('${order['amount']}');
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'code': 0,
          'data': {
            'biz_code': 0,
            'biz_data': {
              'payment_order_id': 'p1',
              'url': 'https://example.test/pay',
              'amount': order['amount'],
            },
          },
        })),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    api = DeepSeekApi(client: client);
  });

  test('NaN is rejected by createPayment and never reaches the network',
      () async {
    await expectLater(
      api.createPayment('NaN', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty,
        reason: 'NaN must be stopped by isFinite before building order_info');
  });

  test('NaN with whitespace and lowercase spelling is also rejected',
      () async {
    await expectLater(
      api.createPayment('  nan ', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty);
  });

  test('valid decimal amounts are normalized before submission', () async {
    final order = await api.createPayment('12.5', AppConstants.payWechat);
    expect(submittedAmounts, ['12.50']);
    expect(order.amount, '12.50');
  });

  test('Infinity and out-of-range amounts remain rejected', () async {
    for (final amount in ['1e999', '-1e999', '0', '100001']) {
      await expectLater(
        api.createPayment(amount, AppConstants.payWechat),
        throwsA(isA<ApiException>()),
      );
    }
    expect(submittedAmounts, isEmpty);
  });
}
