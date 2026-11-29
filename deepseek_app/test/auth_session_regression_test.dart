// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/core/api_exception.dart';
import 'package:deepseek_app/core/constants.dart';
import 'package:deepseek_app/core/token_store.dart';
import 'package:deepseek_app/models/models.dart';

/// 内存版凭证存储：测试换账号时，持久化层里的旧 token 不能被候选凭证的 401 清掉。
class _MemoryTokenStore extends TokenStore {
  String? _token;

  _MemoryTokenStore(this._token);

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> save(String token) async => _token = token;

  @override
  Future<void> clear() async => _token = null;
}

Map<String, dynamic> _successBody() => {
      'code': 0,
      'data': {
        'biz_code': 0,
        'biz_data': {
          'mobile': '138****0000',
          'nickname': 'tester',
        },
      },
    };

void main() {
  test('chat 域 401 只报错不清会话（P0-2 chat 域例外不回退）', () async {
    final callbackTokens = <String?>[];
    final store = _MemoryTokenStore('tok-old');
    final client = MockClient((request) async => http.Response(
          '{"code":40002,"msg":"invalid token"}',
          401,
          headers: {'content-type': 'application/json'},
        ));

    final api = DeepSeekApi(client: client, store: store);
    api.onAuthExpired = callbackTokens.add;
    await api.restore();

    // 登录设备列表挂在 chat.deepseek.com，401 只报错不踢下线。
    await expectLater(
      api.fetchLoginDevices(),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiCodes.invalidToken)),
    );

    expect(api.isLoggedIn, isTrue, reason: 'chat 域 401 不应清除当前会话');
    expect(api.token, 'tok-old');
    expect(callbackTokens, isEmpty, reason: 'chat 域 401 不应触发退登录回调');
  });

  test('同一凭证多次 401 只触发一次回调（P0-2 幂等不回退）', () async {
    final callbackTokens = <String?>[];
    final client = MockClient((request) async => http.Response(
          '{"code":40002,"msg":"invalid token"}',
          401,
          headers: {'content-type': 'application/json'},
        ));

    final api = DeepSeekApi(client: client, store: _MemoryTokenStore('tok-old'));
    api.onAuthExpired = callbackTokens.add;
    await api.restore();

    for (var i = 0; i < 3; i++) {
      await expectLater(
        api.fetchBalance(),
        throwsA(isA<ApiException>()),
      );
    }
    expect(callbackTokens, ['tok-old']);
  });

  test('候选凭证校验成功时正常换账号', () async {
    final store = _MemoryTokenStore('tok-old');
    final client = MockClient((request) async {
      final auth = request.headers['Authorization'];
      expect(auth, 'Bearer tok-new', reason: '校验必须携带候选凭证');
      return http.Response.bytes(utf8.encode(jsonEncode(_successBody())), 200,
          headers: {'content-type': 'application/json'});
    });

    final api = DeepSeekApi(client: client, store: store);
    await api.restore();

    final profile = await api.login('tok-new');
    expect(profile, isA<UserProfile>());
    expect(api.token, 'tok-new');
    expect(await store.read(), 'tok-new');
  });
}
