// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)

import 'package:flutter_test/flutter_test.dart';
import 'package:deepseek_app/models/models.dart';

KeyUsagePoint _point(String model, {int tokens = 0, int requests = 0, double cost = 0}) =>
    KeyUsagePoint(
      date: '2026-11-20',
      hour: 10,
      tokens: tokens,
      requests: requests,
      cost: cost,
      model: model,
    );

void main() {
  group('按模型拆分用量', () {
    test('flash 与 pro 分开统计，不再合成一条', () {
      final group = KeyUsageGroup(
        keyName: 'main',
        trackingId: 'tk',
        models: const ['deepseek-flash', 'deepseek-pro'],
        points: [
          _point('deepseek-flash', tokens: 100, requests: 2, cost: 0.1),
          _point('deepseek-flash', tokens: 50, requests: 1, cost: 0.05),
          _point('deepseek-pro', tokens: 400, requests: 3, cost: 0.8),
        ],
      );
      final totals = group.modelTotals;
      expect(totals.length, 2);
      // 费用高的排前面。
      expect(totals.first.model, 'deepseek-pro');
      expect(totals.first.tokens, 400);
      expect(totals.first.cost, closeTo(0.8, 1e-9));
      final flash = totals.last;
      expect(flash.tokens, 150);
      expect(flash.requests, 3);
      expect(flash.cost, closeTo(0.15, 1e-9));
      expect(group.totalTokens, 550);
    });

    test('语音模型能被识别', () {
      expect(_point('deepseek-asr').model.isEmpty, isFalse);
      final asr = ModelUsage(model: 'whisper-asr-v1', tokens: 1, requests: 1, cost: 0);
      final tts = ModelUsage(model: 'tts-v2', tokens: 1, requests: 1, cost: 0);
      final chat = ModelUsage(model: 'deepseek-chat', tokens: 1, requests: 1, cost: 0);
      expect(asr.isAsr, isTrue);
      expect(tts.isTts, isTrue);
      expect(chat.isAsr, isFalse);
      expect(chat.isTts, isFalse);
    });

    test('没有模型信息时显示兜底名称', () {
      final usage = ModelUsage(model: '', tokens: 10, requests: 1, cost: 0.1);
      expect(usage.displayName, '未标注模型');
    });

    test('模型信息能随缓存往返', () {
      final group = KeyUsageGroup(
        keyName: 'k',
        trackingId: 't',
        models: const ['m1'],
        points: [_point('m1', tokens: 5)],
      );
      final restored = KeyUsageGroup.fromJson(group.toJson());
      expect(restored.points.single.model, 'm1');
      expect(restored.modelTotals.single.tokens, 5);
    });
  });
}
