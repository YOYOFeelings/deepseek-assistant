// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// Regression probes for P0-1 / P0-2 from the static audit.
//
// Assertions describe the EXPECTED behaviour after PR #2
// (auto/fix-p0-auth-session-3a7f) is merged. PR #3 must be merged AFTER PR #2;
// on the pre-fix main baseline these tests fail by design.
//
// Cases that still need a real device/account (P1-3/4/5/7/8/9/10) are not
// faked here.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/core/api_exception.dart';
import 'package:deepseek_app/core/app_log.dart';
import 'package:deepseek_app/core/constants.dart';
import 'package:deepseek_app/core/token_store.dart';

class _MemoryTokenStore extends TokenStore {
  _MemoryTokenStore({this.stored});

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

const _okUser = {
  'code': 0,
  'data': {
    'biz_code': 0,
    'biz_data': {
      'nickname': 'user',
      'mobile': '138****0000',
      'identity_verification_id': 'v1',
    },
  },
};

http.Response _okUserResponse() => http.Response.bytes(
      utf8.encode(jsonEncode(_okUser)),
      200,
      headers: {'content-type': 'application/json'},
    );

const _oldToken = 'v1_old_valid_token_abcdefghijkl';
const _newToken = 'v2_new_valid_token_abcdefghijkl';

void main() {
  setUp(() async {
    await appLog.clear();
  });

  group('P0-1 WAF HTML detection before status check', () {
    test('403 + HTML still logs the snippet (expected after PR #2)', () async {
      final client = MockClient((_) async => http.Response(
            '<html><body>WAF challenge verifycode</body></html>',
            403,
            headers: {'content-type': 'text/html'},
          ));
      final api = DeepSeekApi(client: client);

      ApiException? caught;
      try {
        await api.fetchBalance();
      } on ApiException catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      expect(caught!.code, ApiCodes.badResponse);
      expect(
        [...appLog.entries, ...appLog.requestEntries].any((e) =>
            e.message.contains('返回 HTML 而不是 JSON') ||
            (e.detail ?? '').contains('WAF challenge')),
        isTrue,
        reason: 'HTML detection must run before _checkHttpStatus',
      );
    });

    test('429 + HTML returns badResponse and keeps the snippet (FIXED by PR #2)',
        () async {
      final client = MockClient((_) async => http.Response(
            '<html><body>rate limited by WAF</body></html>',
            429,
            headers: {'content-type': 'text/html'},
          ));
      final api = DeepSeekApi(client: client);

      ApiException? caught;
      try {
        await api.fetchBalance();
      } on ApiException catch (e) {
        caught = e;
      }

      expect(caught?.code, ApiCodes.badResponse,
          reason: 'PR #2 moved HTML detection ahead of the 429 status branch');
      expect(
        [...appLog.entries, ...appLog.requestEntries].any((e) => (e.detail ?? '').contains('rate limited')),
        isTrue,
        reason: 'snippet must be logged even for non-2xx + HTML',
      );
    });

    test('200 + HTML does log the snippet (control case)', () async {
      final client = MockClient((_) async => http.Response(
            '<html><body>WAF 200 challenge</body></html>',
            200,
            headers: {'content-type': 'text/html'},
          ));
      final api = DeepSeekApi(client: client);

      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      expect(
        [...appLog.entries, ...appLog.requestEntries].any(
            (e) => e.message.contains('返回 HTML 而不是 JSON')),
        isTrue,
      );
      expect(
        [...appLog.entries, ...appLog.requestEntries].any((e) => (e.detail ?? '').contains('WAF 200 challenge')),
        isTrue,
      );
    });
  });

  group('P0-2 auth scope and login transaction (after PR #2)', () {
    test('platform 401 triggers onAuthExpired with the triggering token',
        () async {
      final client = MockClient((_) async => _json({'code': 0}, status: 401));
      final api = DeepSeekApi(
        client: client,
        store: _MemoryTokenStore(stored: _oldToken),
      );
      await api.restore();
      final expiredTokens = <String?>[];
      api.onAuthExpired = (token) => expiredTokens.add(token);

      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      expect(expiredTokens, [_oldToken]);
      expect(api.isLoggedIn, isFalse);
    });

    test('chat-domain 401 does NOT trigger onAuthExpired and keeps the session',
        () async {
      final client = MockClient((_) async => _json({'code': 0}, status: 401));
      final api = DeepSeekApi(
        client: client,
        store: _MemoryTokenStore(stored: _oldToken),
      );
      await api.restore();
      final expiredTokens = <String?>[];
      api.onAuthExpired = (token) => expiredTokens.add(token);

      await expectLater(api.fetchLoginDevices(), throwsA(isA<ApiException>()));
      expect(expiredTokens, isEmpty,
          reason: 'chat-domain account API keeps the current session');
      expect(api.isLoggedIn, isTrue);
    });

    test('gateway 40003 on platform triggers onAuthExpired with token',
        () async {
      final client = MockClient(
          (_) async => _json({'code': ApiCodes.invalidToken, 'msg': 'expired'}));
      final api = DeepSeekApi(
        client: client,
        store: _MemoryTokenStore(stored: _oldToken),
      );
      await api.restore();
      final expiredTokens = <String?>[];
      api.onAuthExpired = (token) => expiredTokens.add(token);

      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      expect(expiredTokens, [_oldToken]);
      expect(api.isLoggedIn, isFalse);
    });

    test('gateway 40003 on chat domain does NOT trigger onAuthExpired', () async {
      final client = MockClient(
          (_) async => _json({'code': ApiCodes.invalidToken, 'msg': 'expired'}));
      final api = DeepSeekApi(
        client: client,
        store: _MemoryTokenStore(stored: _oldToken),
      );
      await api.restore();
      final expiredTokens = <String?>[];
      api.onAuthExpired = (token) => expiredTokens.add(token);

      await expectLater(api.fetchLoginDevices(), throwsA(isA<ApiException>()));
      expect(expiredTokens, isEmpty);
      expect(api.isLoggedIn, isTrue);
    });

    test('same credential 401 is idempotent: callback fires only once',
        () async {
      final client = MockClient((_) async => _json({'code': 0}, status: 401));
      final api = DeepSeekApi(
        client: client,
        store: _MemoryTokenStore(stored: _oldToken),
      );
      await api.restore();
      final expiredTokens = <String?>[];
      api.onAuthExpired = (token) => expiredTokens.add(token);

      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      await expectLater(api.fetchBalance(), throwsA(isA<ApiException>()));
      expect(expiredTokens, [_oldToken],
          reason: 'P2-12: one credential invalidates the session once');
    });

    test('FAILED login with a server error preserves the existing session',
        () async {
      final store = _MemoryTokenStore(stored: _oldToken);
      final client = MockClient((_) async =>
          _json({'code': 0, 'msg': 'server error'}, status: 500));
      final api = DeepSeekApi(client: client, store: store);
      await api.restore();
      expect(api.isLoggedIn, isTrue);

      await expectLater(
        api.login(_newToken),
        throwsA(isA<ApiException>()),
      );

      expect(api.isLoggedIn, isTrue,
          reason: 'PR #2 restores the old token when validation fails');
      expect(api.token, _oldToken);
      expect(store.stored, _oldToken);
      expect(store.saveCount, 0);
      expect(store.clearCount, 0);
    });

    test('SUCCESSFUL login replaces old token and saves once', () async {
      final store = _MemoryTokenStore(stored: _oldToken);
      final client = MockClient((_) async => _okUserResponse());
      final api = DeepSeekApi(client: client, store: store);
      await api.restore();

      final profile = await api.login(_newToken);

      expect(profile.nickname, 'user');
      expect(store.saveCount, 1);
      expect(store.stored, _newToken);
      expect(api.token, _newToken);
    });

    // P1-11 fixed by PR #2: a 401 on the *candidate* credential during
    // login() no longer wipes the previous session; the old token is restored.
    test('P1-11 fixed: candidate-credential 401 keeps old session',
        () async {
      final store = _MemoryTokenStore(stored: _oldToken);
      final client = MockClient((_) async => _json({'code': 0}, status: 401));
      final api = DeepSeekApi(client: client, store: store);
      await api.restore();

      await expectLater(api.login(_newToken), throwsA(isA<ApiException>()));

      expect(api.isLoggedIn, isTrue,
          reason: 'candidate 401 during login no longer clears the session');
      expect(api.token, _oldToken);
      expect(store.stored, _oldToken,
          reason: 'secure storage still holds the old credential');
    });
  });
}
