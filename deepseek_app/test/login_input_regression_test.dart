// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// T9 / P1-4 动态证明：登录接口在发请求前拒绝非法账号与纯空白密码，
// 且合法密码（含空格/特殊字符）原样透传。复用 MockClient 探针模式。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/core/api_exception.dart';
import 'package:deepseek_app/core/token_store.dart';

const _token = 'v1_mock_valid_token_abcdefghijklmnop';

class _MemoryTokenStore extends TokenStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> save(String token) async {}

  @override
  Future<void> clear() async {}
}

http.Response _loginResponse() => http.Response.bytes(
      utf8.encode(jsonEncode({
        'code': 0,
        'data': {
          'biz_code': 0,
          'biz_data': {'token': _token},
        },
      })),
      200,
      headers: {'content-type': 'application/json'},
    );

void main() {
  late List<Map<String, dynamic>> bodies;
  late DeepSeekApi api;

  setUp(() {
    bodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.body.isNotEmpty) {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      }
      if (request.url.path == '/auth-api/v0/users/current') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'biz_code': 0,
              'biz_data': {'nickname': 'user'},
            },
          })),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return _loginResponse();
    });
    api = DeepSeekApi(client: client, store: _MemoryTokenStore());
  });

  test('invalid account formats are rejected locally without a request',
      () async {
    for (final account in ['123456', '12800138000', 'plainaddress', 'a@b']) {
      await expectLater(
        api.loginWithPassword(account: account, password: 'pass'),
        throwsA(isA<ApiException>()),
      );
    }
    expect(bodies, isEmpty);
  });

  test('whitespace-only password is rejected locally', () async {
    await expectLater(
      api.loginWithPassword(account: '13800138000', password: '   '),
      throwsA(isA<ApiException>()),
    );
    expect(bodies, isEmpty);
  });

  test('password with spaces and special characters is submitted unchanged',
      () async {
    const rawPassword = ' p@ss word! ';
    await api.loginWithPassword(
      account: 'user@example.com',
      password: rawPassword,
    );
    // 只有登录 POST 带 body；随后的资料校验是 GET，不进入 bodies。
    expect(bodies, hasLength(1));
    expect(bodies.single['email'], 'user@example.com');
    expect(bodies.single.containsKey('mobile_number'), isFalse);
    expect(bodies.single['password'], rawPassword);
  });
}
