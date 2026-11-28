// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)

import 'package:flutter_test/flutter_test.dart';
import 'package:deepseek_app/models/models.dart';

LoginDevice _device({String os = '', String name = '', String label = ''}) =>
    LoginDevice(
      tokenId: 't',
      name: name,
      os: os,
      createdAt: '',
      label: label,
    );

void main() {
  group('登录设备的系统名', () {
    test('可读文本原样保留', () {
      expect(_device(os: 'Android 14').osLabel, 'Android 14');
      expect(_device(os: 'iOS 17.2').osLabel, 'iOS 17.2');
    });

    test('大写枚举转成常用写法', () {
      expect(_device(os: 'ANDROID').osLabel, 'Android');
      expect(_device(os: 'WINDOWS').osLabel, 'Windows');
      expect(_device(os: 'MACOS').osLabel, 'macOS');
    });

    test('数字枚举能识别', () {
      expect(_device(os: '1').osLabel, 'Android');
      expect(_device(os: '2').osLabel, 'iOS');
      expect(_device(os: '3').osLabel, '网页端');
      expect(_device(os: '4').osLabel, 'Windows');
    });

    test('web 归到网页端', () {
      expect(_device(os: 'web').osLabel, '网页端');
      expect(_device(os: 'browser').osLabel, '网页端');
    });

    test('空值从设备名推断', () {
      expect(_device(name: 'Xiaomi 14').osLabel, 'Android');
      expect(_device(name: 'iPhone 15').osLabel, 'iOS');
      expect(_device(name: 'MacBook Pro').osLabel, 'macOS');
    });

    test('认不出时给出兜底文案而不是空白', () {
      expect(_device(os: '').osLabel, '未知设备');
      expect(_device(os: '???').osLabel, '未知设备');
    });

    test('标题优先设备名，没有就用系统名', () {
      expect(_device(name: 'Pixel 8', os: 'ANDROID').title, 'Pixel 8');
      expect(_device(os: 'ANDROID').title, 'Android 设备');
    });
  });
}
