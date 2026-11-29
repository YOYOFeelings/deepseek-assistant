// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// P1-6: createPayment() boundary validation probes.
// Expected after PR #2: Infinity/1e999 is rejected. NaN is a KNOWN OPEN
// defect (P1-6), still forwarded until a follow-up fix. Flip the NaN case
// when that fix lands.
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

  test('Infinity ("1e999") is rejected by upper bound', () async {
    await expectLater(
      api.createPayment('1e999', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty);
  });

  test('P1-6 fixed: NaN is rejected and never forwarded', () async {
    await expectLater(
      api.createPayment('NaN', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty,
        reason: 'normalizePaymentAmount rejects non-finite values');
  });

  test('negative Infinity is rejected by the lower bound', () async {
    await expectLater(
      api.createPayment('-1e999', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty);
  });

  test('valid decimal amount is accepted and forwarded unchanged', () async {
    await api.createPayment('12.50', AppConstants.payWechat);
    expect(submittedAmounts, ['12.50']);
  });

  test('zero and negative amounts are rejected', () async {
    await expectLater(
      api.createPayment('0', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      api.createPayment('-5', AppConstants.payWechat),
      throwsA(isA<ApiException>()),
    );
    expect(submittedAmounts, isEmpty);
  });
}
