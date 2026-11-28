// SPDX-License-Identifier: AGPL-3.0-only
// 手动验证：版本检测与线路测速。只在需要时跑：
//   flutter test tool/check_update.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:deepseek_app/core/update_service.dart';

void main() {
  test('真实检查 GitHub 版本并测速', () async {
    final service = UpdateService(client: http.Client());
    final info = await service.checkLatest();
    print('tag=${info.tag} version=${info.version}');
    print('apk=${info.apkName} size=${info.sizeLabel}');
    print('url=${info.apkUrl}');
    print('比 2.0.0 新？ ${service.isNewer(info.version, '2.0.0')}');
    print('比 1.0.0 新？ ${service.isNewer(info.version, '1.0.0')}');

    final probes = await service.speedTest(sampleUrl: info.apkUrl);
    for (final probe in probes.take(6)) {
      print(
          '${probe.proxy.name.padRight(18)} ok=${probe.ok} ${probe.speedLabel}');
    }
    final usable = probes.where((p) => p.ok).length;
    print('可用线路 $usable / ${probes.length}');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
