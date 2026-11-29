import 'package:flutter_test/flutter_test.dart';
import 'package:deepseek_app/core/wechat_qr.dart';

void main() {
  test('微信 AppID 拼接后仍为官方完整值', () {
    expect(WechatQrSession.appId, 'wx335255e1b73f9e52');
    expect(WechatQrSession.appId.length, 18);
  });
}
