// SPDX-License-Identifier: AGPL-3.0-only
// 回归证明：CNB 下载源经公开的 version.json（raw 端点）匿名读取版本，
// 不再调用必须登录、匿名必返 401 的 api.cnb.cool/.../-/releases。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/core/app_prefs.dart';
import 'package:deepseek_app/core/update_service.dart';

void main() {
  const manifest = {
    'tag_name': 'v2.0.7',
    'name': 'Deepseek KRY v2.0.7',
    'body': '更新说明',
    'html_url': 'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases',
    'published_at': '2026-11-30T05:40:22Z',
    'draft': false,
    'prerelease': false,
    'assets': [
      {
        'name': 'Deepseek-KRY-v2.0.7.apk',
        'size': 57313970,
        'browser_download_url':
            'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases/download/v2.0.7/Deepseek-KRY-v2.0.7.apk',
      }
    ],
  };

  test('CNB source reads version.json from raw endpoint, not login-gated API',
      () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      return http.Response.bytes(
        utf8.encode(jsonEncode(manifest)),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final prefs = AppPrefs.instance..downloadSource = 'cnb';
    final service = UpdateService(client: client, prefs: prefs);

    final release = await service.checkLatest();

    expect(release.tag, 'v2.0.7');
    expect(release.version, '2.0.7');
    expect(release.apkName, 'Deepseek-KRY-v2.0.7.apk');
    expect(release.apkSize, 57313970);
    expect(release.apkUrl, contains('/releases/download/v2.0.7/'));
    expect(requested, hasLength(1));
    expect(requested.first, contains('/-/git/raw/main/version.json'));
    expect(requested.first, isNot(contains('api.cnb.cool')));
  });

  test('CNB raw 401 no longer possible: a 401 is surfaced as a clear error',
      () async {
    final client = MockClient((_) async => http.Response('unauthorized', 401));
    final prefs = AppPrefs.instance..downloadSource = 'cnb';
    final service = UpdateService(client: client, prefs: prefs);
    await expectLater(
      service.checkLatest(),
      throwsA(isA<UpdateException>()),
    );
  });

  test('BOM-prefixed manifest is still parsed', () async {
    final client = MockClient((_) async => http.Response.bytes(
          utf8.encode('\uFEFF' + jsonEncode(manifest)),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final prefs = AppPrefs.instance..downloadSource = 'cnb';
    final service = UpdateService(client: client, prefs: prefs);
    final release = await service.checkLatest();
    expect(release.tag, 'v2.0.7');
  });
}
