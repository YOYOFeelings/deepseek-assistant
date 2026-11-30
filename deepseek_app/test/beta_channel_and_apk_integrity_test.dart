// SPDX-License-Identifier: AGPL-3.0-only
// 回归证明：
//  1) 测试版通道读取 beta 分支 version.json，不走 GitHub 加速；
//  2) 语义化版本比较正确处理 beta / 正式版；
//  3) version.json 的 sha256 被解析进 ReleaseInfo，供下载完整性校验。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/core/app_prefs.dart';
import 'package:deepseek_app/core/update_service.dart';

void main() {
  Map<String, dynamic> manifestWithSha(String tag, String sha) => {
        'tag_name': tag,
        'name': 'Deepseek KRY $tag',
        'body': '说明',
        'html_url': 'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases',
        'published_at': '2026-11-30T06:05:00Z',
        'draft': false,
        'prerelease': tag.contains('-'),
        'assets': [
          {
            'name': 'Deepseek-KRY-$tag.apk',
            'size': 57313970,
            'sha256': sha,
            'browser_download_url':
                'https://cnb.cool/YOYOFeelings/deepseek-assistant/-/releases/download/$tag/Deepseek-KRY-$tag.apk',
          }
        ],
      };

  test('beta source reads version.json from beta branch, no proxy', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      return http.Response.bytes(
        utf8.encode(jsonEncode(manifestWithSha('v2.0.9-beta.1', 'abc123'))),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final prefs = AppPrefs.instance..downloadSource = 'beta';
    final service = UpdateService(client: client, prefs: prefs);

    final release = await service.checkLatest();

    expect(release.tag, 'v2.0.9-beta.1');
    expect(release.apkSha256, 'abc123');
    expect(requested, hasLength(1));
    expect(requested.first, contains('/-/git/raw/beta/version.json'));
    // 测试版直连，不经任何加速代理。
    expect(service.wrapUrl('https://example.com/a.apk'), 'https://example.com/a.apk');
  });

  test('sha256 from digest field is parsed too', () async {
    final manifest = manifestWithSha('v2.0.9', '');
    (manifest['assets'] as List).first['digest'] =
        'sha256:deadbeef';
    final client = MockClient((_) async => http.Response.bytes(
          utf8.encode(jsonEncode(manifest)),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final prefs = AppPrefs.instance..downloadSource = 'cnb';
    final release = await UpdateService(client: client, prefs: prefs).checkLatest();
    expect(release.apkSha256, 'deadbeef');
  });

  group('semantic version comparison', () {
    final service = UpdateService(client: MockClient((_) async => http.Response('', 200)));

    test('beta is newer than previous stable', () {
      expect(service.isNewer('2.0.9-beta.1', '2.0.8'), isTrue);
    });

    test('stable is newer than its beta', () {
      expect(service.isNewer('2.0.9', '2.0.9-beta.1'), isTrue);
      expect(service.isNewer('2.0.9-beta.1', '2.0.9'), isFalse);
    });

    test('later beta is newer than earlier beta', () {
      expect(service.isNewer('2.0.9-beta.2', '2.0.9-beta.1'), isTrue);
      expect(service.isNewer('2.0.9-beta.1', '2.0.9-beta.2'), isFalse);
    });

    test('equal versions are not newer', () {
      expect(service.isNewer('2.0.9-beta.1', '2.0.9-beta.1'), isFalse);
      expect(service.isNewer('v2.0.8', '2.0.8'), isFalse);
    });
  });
}
