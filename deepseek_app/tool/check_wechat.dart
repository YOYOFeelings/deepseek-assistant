// SPDX-License-Identifier: AGPL-3.0-only
// 手动验证：微信扫码会话能否真实拿到二维码与扫码状态。
//   flutter test tool/check_wechat.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:deepseek_app/core/wechat_qr.dart';

void main() {
  test('真实生成微信二维码并轮询一次', () async {
    final session = WechatQrSession(client: http.Client());
    final ok = await session.open();
    print('open=$ok uuid=${session.uuid}');
    expect(ok, isTrue);
    expect(session.uuid.length, greaterThan(8));

    final image = await session.loadImage();
    print('image bytes=${image?.length ?? 0}');
    expect(image, isNotNull);
    expect(image!.length, greaterThan(1000));
    File('/tmp/wechat_qr_check.jpg').writeAsBytesSync(image);

    final event = await session.poll(timeout: const Duration(seconds: 40));
    print('poll status=${event.status} code=${event.code}');
    expect(
      event.status,
      anyOf(WechatScanStatus.waiting, WechatScanStatus.scanned),
    );

    session.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
