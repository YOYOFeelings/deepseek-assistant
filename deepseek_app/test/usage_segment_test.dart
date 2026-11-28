// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:deepseek_app/api/deepseek_api.dart';
import 'package:deepseek_app/models/models.dart';

/// 官方接口单次最多查 31 天，跨月范围必须切段。
/// 这个文件锁住「切段后请求参数正确、结果能合并」这两件事。
void main() {
  Map<String, dynamic> _body({List<Map<String, dynamic>> costSeries = const []}) {
    return {
      'code': 0,
      'data': {
        'biz_code': 0,
        'biz_data': {
          'series': const [],
          'data': [
            if (costSeries.isNotEmpty)
              {'currency': 'CNY', 'series': costSeries},
          ],
          'models': const ['deepseek-chat'],
        },
      },
    };
  }

  test('跨月范围被拆成多段，每段不超过 30 天', () async {
    final amountStarts = <int>[];
    final amountEnds = <int>[];
    final client = MockClient((request) async {
      final q = request.url.queryParameters;
      if (request.url.path.endsWith('/amount')) {
        amountStarts.add(int.parse(q['start']!));
        amountEnds.add(int.parse(q['end']!));
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode(_body())),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = DeepSeekApi(client: client);
    await api.fetchUsageByKey(
      range: UsageRange.custom(DateTime(2026, 10, 1), DateTime(2026, 11, 28)),
    );

    // 10/01 00:00 到 11/29 00:00 共 58 天，30 天一段 → 2 段。
    expect(amountStarts.length, 2);
    expect(amountEnds.length, 2);
    for (var i = 0; i < 2; i++) {
      final days = (amountEnds[i] - amountStarts[i]) ~/ 86400;
      expect(days, lessThanOrEqualTo(30), reason: '第 ${i + 1} 段超过 30 天');
    }
    // 段与段首尾相接，不能重叠也不能漏。
    expect(amountEnds[0], amountStarts[1]);
  });

  test('短范围不切段，只发一组请求', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response.bytes(
        utf8.encode(jsonEncode(_body())),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = DeepSeekApi(client: client);
    await api.fetchUsageByKey(range: const UsageRange(UsagePreset.last7));

    // amount + cost 各一次。
    expect(calls, 2);
  });

  test('分段结果按同一个 Key 合并，费用累加', () async {
    var call = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/amount')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode(_body())),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      // 两段各返回一天的费用：10/05 和 11/05。
      final day = call++ == 0 ? DateTime(2026, 10, 5) : DateTime(2026, 11, 5);
      final epoch = day.millisecondsSinceEpoch ~/ 1000;
      return http.Response.bytes(
        utf8.encode(jsonEncode(_body(costSeries: [
          {
            'api_key': {'tracking_id': 'k1', 'name': '主 Key'},
            'model': 'deepseek-chat',
            'buckets': [
              {'time': epoch, 'cost': 1.25},
            ],
          }
        ]))),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = DeepSeekApi(client: client);
    final snapshot = await api.fetchUsageByKey(
      range: UsageRange.custom(DateTime(2026, 10, 1), DateTime(2026, 11, 28)),
    );

    expect(snapshot.groups.length, 1);
    expect(snapshot.groups.first.trackingId, 'k1');
    expect(snapshot.groups.first.points.length, 2);
    expect(snapshot.groups.first.totalCost, closeTo(2.50, 0.001));
  });
}
