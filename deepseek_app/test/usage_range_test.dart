// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_app/models/models.dart';

void main() {
  group('UsageRange', () {
    final now = DateTime(2026, 11, 28, 15, 30);

    test('今天按自然日切分，不跟着当前时刻走', () {
      final (start, end) = const UsageRange(UsagePreset.today).resolve(now);
      expect(start, DateTime(2026, 11, 28));
      expect(end, DateTime(2026, 11, 29));
      expect(const UsageRange(UsagePreset.today).isHourly, isTrue);
    });

    test('近 7 天包含今天在内的 7 个自然日', () {
      final (start, end) = const UsageRange(UsagePreset.last7).resolve(now);
      expect(start, DateTime(2026, 11, 22));
      expect(end, DateTime(2026, 11, 29));
      expect(const UsageRange(UsagePreset.last7).isHourly, isFalse);
    });

    test('自定义范围把结束日整天算进来', () {
      final range = UsageRange.custom(
        DateTime(2026, 11, 3, 9),
        DateTime(2026, 11, 18, 22),
      );
      final (start, end) = range.resolve(now);
      expect(start, DateTime(2026, 11, 3));
      expect(end, DateTime(2026, 11, 19));
      expect(range.label, '11/03 - 11/18');
    });

    test('起止日期填反时自动交换', () {
      final range = UsageRange.custom(DateTime(2026, 11, 18), DateTime(2026, 11, 3));
      final (start, end) = range.resolve(now);
      expect(start, DateTime(2026, 11, 3));
      expect(end, DateTime(2026, 11, 19));
      expect(range.label, '11/03 - 11/18');
      expect(range.isHourly, isFalse);
    });

    test('自定义范围可以完整往返序列化', () {
      final range = UsageRange.custom(DateTime(2026, 10, 1), DateTime(2026, 10, 31));
      final restored = UsageRange.fromJson(range.toJson());
      expect(restored.preset, UsagePreset.custom);
      expect(restored.customStart, DateTime(2026, 10, 1));
      expect(restored.customEnd, DateTime(2026, 10, 31));
      expect(restored.label, range.label);
    });
  });

  group('KeyUsageGroup', () {
    test('旧缓存里的单个 model 会补成列表', () {
      final group = KeyUsageGroup.fromJson({
        'keyName': 'demo',
        'trackingId': 'abc',
        'model': 'deepseek-v3.2-flash',
        'points': [],
      });
      expect(group.models, ['deepseek-v3.2-flash']);
      expect(group.modelLabel, 'deepseek-v3.2-flash');
    });

    test('多个模型都保留下来', () {
      final group = KeyUsageGroup.fromJson({
        'keyName': 'demo',
        'trackingId': 'abc',
        'models': ['deepseek-v3.2-flash', 'deepseek-v3.2-pro'],
        'points': [],
      });
      expect(group.models.length, 2);
      expect(group.modelLabel, contains('pro'));
    });
  });
}
