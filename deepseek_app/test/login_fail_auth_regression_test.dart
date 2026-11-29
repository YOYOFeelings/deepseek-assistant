// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// T1b 回归：换账号校验失败（候选凭证 401/40003）必须保留原会话。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/core/api_exception.dart';
import 'package:deepseek_app/core/constants.dart';
import 'package:deepseek_app/core/token_store.dart';

class _MemoryTokenStore extends TokenStore {
  _MemoryTokenStore(this.stored);

  String? stored;
  int saveCount = 0;
  int clearCount = 0;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> save(String token) async {
    stored = token;
    saveCount++;
  }

  @override
  Future<void> clear() async {
    stored = null;
    clearCount++;
  }
}

http.Response _json(Object body, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

const _oldToken = 'v1_old_valid_token_abcdefghijkl';
const _newToken = 'v2_new_bad_token_abcdefghijkl';

void main() {
  group('T1b login-fail-401 keeps the old session', () {
    test('HTTP 401 on candidate token keeps in-memory token, storage and login state',
        () async {
      final store = _MemoryTokenStore(_oldToken);
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer $_newToken');
        return _json({'code': 0}, status: 401);
      });
      final api = DeepSeekApi(client: client, store: store);
      var expiredCalls = 0;
      api.onAuthExpired = (_) => expiredCalls++;
      await api.restore();

      await expectLater(
        api.login(_newToken),
        throwsA(isA<ApiException>()),
      );

      expect(api.isLoggedIn, isTrue,
          reason: 'old session must survive a failed credential switch');
      expect(api.token, _oldToken);
      expect(store.stored, _oldToken);
      expect(store.clearCount, 0);
      expect(store.saveCount, 0);
      expect(expiredCalls, 0,
          reason: 'candidate-token 401 must not push UI back to login');
    });

    test('gateway 40003 on candidate token keeps the old session', () async {
      final store = _MemoryTokenStore(_oldToken);
      final client = MockClient((_) async =>
          _json({'code': ApiCodes.invalidToken, 'msg': 'bad new token'}));
      final api = DeepSeekApi(client: client, store: store);
      var expiredCalls = 0;
      api.onAuthExpired = (_) => expiredCalls++;
      await api.restore();

      await expectLater(
        api.login(_newToken),
        throwsA(isA<ApiException>()),
      );

      expect(api.isLoggedIn, isTrue);
      expect(api.token, _oldToken);
      expect(store.stored, _oldToken);
      expect(expiredCalls, 0);
    });

    test('candidate-token 401 does not pollute the real-session idempotency latch',
        () async {
      final store = _MemoryTokenStore(_oldToken);
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        // 第一次：换账号校验，候选凭证 401。第二次：旧凭证的真实请求 401。
        return requestCount == 1
            ? _json({'code': 0}, status: 401)
            : _json({'code': 0}, status: 401);
      });
      final api = DeepSeekApi(client: client, store: store);
      var expiredCalls = 0;
      api.onAuthExpired = (_) => expiredCalls++;
      await api.restore();

      await expectLater(api.login(_newToken), throwsA(isA<ApiException>()));
      expect(expiredCalls, 0);

      // 真正的会话过期仍要正常清理，不能被候选凭证的失败"用掉"幂等门闩。
      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      expect(expiredCalls, 1);
      expect(api.isLoggedIn, isFalse);
    });
  });
}
