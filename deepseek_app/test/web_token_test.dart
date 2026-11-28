// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_app/core/web_token.dart';

void main() {
  // 官方存在 localStorage.userToken 里的真实形态之一：
  // {"value":null,"__version":"0"}，登录后 value 才有值。
  const token = 'v1_abcdefghijklmnopqrstuvwxyz0123456789';

  group('WebToken.parseStored', () {
    test('取出 appkit 存储里的 value', () {
      expect(WebToken.parseStored('{"value":"$token","__version":"0"}'), token);
    });

    test('value 为 null 时不当作凭证', () {
      expect(WebToken.parseStored('{"value":null,"__version":"0"}'), isNull);
    });

    test('裸串原样返回', () {
      expect(WebToken.parseStored(token), token);
    });

    test('被多序列化一层的字符串也能解出', () {
      expect(WebToken.parseStored('"$token"'), token);
    });

    test('太短或含空格的内容直接丢弃', () {
      expect(WebToken.parseStored('short'), isNull);
      expect(WebToken.parseStored('this looks like a sentence not a token'),
          isNull);
    });

    test('HTML 片段不会被误判成凭证', () {
      expect(WebToken.parseStored('<html><body>login</body></html>'), isNull);
    });
  });
}
