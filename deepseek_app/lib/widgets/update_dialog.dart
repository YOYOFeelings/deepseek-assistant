// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_log.dart';
import '../core/app_prefs.dart';
import '../core/native_bridge.dart';
import '../core/provenance.dart';
import '../core/service_locator.dart';
import '../core/update_service.dart';
import 'md3_select.dart';

/// 检查更新入口。手动检查时，没有新版本也会给一句明确反馈。
///
/// 判断顺序：先检测是否有新版本 → 有新版本再校验本地已下载的安装包是否可用
/// （大小 + APK 魔数 + sha256），可用则直接进「安装」态，否则才进入下载流程。
/// 把可用性判断放在这里而不是下载弹窗里，是为了避免用户点开弹窗后
/// 又要等一次校验、也避免坏包被当成「已下载」。
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (manual) {
    messenger.showSnackBar(
      const SnackBar(content: Text('正在检查新版本…')),
    );
  }
  try {
    final info = await updateService.checkLatest();
    if (!updateService.isNewer(info.version, Provenance.appVersion)) {
      if (manual) {
        messenger.showSnackBar(
          SnackBar(content: Text('已是最新版本 ${Provenance.appVersion}')),
        );
      }
      return;
    }
    if (!context.mounted) return;

    // 检测阶段就校验本地包是否可用，结果传给弹窗直接决定「下载 / 安装」。
    final fileName = 'DeepseekKRY-${info.version}.apk';
    final existing = await NativeBridge.checkExistingApk(
      fileName,
      expectedSize: info.apkSize,
      sha256: info.apkSha256,
    );
    if (!context.mounted) return;
    if (existing.usable) {
      appLog.info('Update', '检测更新时发现本地安装包可复用', existing.path);
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: !manual,
      builder: (_) => UpdateDialog(
        info: info,
        readyPath: existing.usable ? existing.path : null,
      ),
    );
  } on UpdateException catch (e) {
    appLog.warn('Update', '检查更新失败：${e.message}');
    if (manual) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  } catch (e) {
    appLog.error('Update', '检查更新异常', e);
    if (manual) {
      messenger.showSnackBar(SnackBar(content: Text('检查更新失败：$e')));
    }
  }
}

/// 更新弹窗：版本说明、线路测速、真实进度下载、安装。
class UpdateDialog extends StatefulWidget {
  final ReleaseInfo info;

  /// 检测更新阶段已校验通过的本地安装包路径；非空则直接进入「安装」态。
  final String? readyPath;

  const UpdateDialog({
    super.key,
    required this.info,
    this.readyPath,
  });

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  late String _proxyId = appPrefs.downloadProxy;

  bool _probing = false;
  List<ProxyProbe> _probes = const [];

  bool _downloading = false;
  int? _downloadId;
  String? _multiDownloadId;
  StreamSubscription<DownloadStatus>? _progressSub;
  DownloadStatus? _status;
  Timer? _pollTimer;
  int _lastBytes = 0;
  int _speedBps = 0;
  DateTime _lastTick = DateTime.now();

  String? _error;
  bool _downloaded = false;
  String _localPath = '';

  @override
  void initState() {
    super.initState();
    // 检测更新阶段已确认本地包可用，直接进「安装」态，不再重复校验。
    final ready = widget.readyPath;
    if (ready != null && ready.isNotEmpty) {
      _downloaded = true;
      _localPath = ready;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _progressSub?.cancel();
    super.dispose();
  }

  String get _fileName => 'DeepseekKRY-${widget.info.version}.apk';

  Future<void> _probe() async {
    setState(() {
      _probing = true;
      _error = null;
    });
    try {
      final results =
          await updateService.speedTest(sampleUrl: widget.info.apkUrl);
      if (!mounted) return;
      setState(() => _probes = results.take(5).toList());
      final best = results.where((r) => r.ok).toList();
      if (best.isNotEmpty) {
        appPrefs.bestProxy = best.first.proxy.id;
        await appPrefs.save();
        appLog.info('Update', '测速最快线路：${best.first.proxy.name}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '测速失败：$e');
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _startDownload() async {
    final proxy = updateService.resolveProxy(_proxyId);
    final url = proxy.wrap(widget.info.apkUrl);

    setState(() {
      _error = null;
      _status = null;
      _downloaded = false;
      _speedBps = 0;
      _lastBytes = 0;
      _lastTick = DateTime.now();
    });

    // 本地包是否可用已在「检测更新」阶段判断过；这里只负责下载。
    // 可用性判断前移的好处：弹窗打开即是准确的「下载 / 安装」态，
    // 不会因为坏包在页面里临时校验失败而反复横跳。
    setState(() => _downloading = true);

    // 订阅原生 5 线程下载的进度推送。
    _progressSub?.cancel();
    _progressSub = NativeBridge.downloadProgress.listen(_onProgress);

    final id = await NativeBridge.startMultiDownload(
      url: url,
      path: _fileName,
      size: widget.info.apkSize,
      sha256: widget.info.apkSha256,
    );
    if (!mounted) return;
    if (id == null) {
      // 多线程下载不可用（老 ROM 等）时退回系统 DownloadManager。
      _progressSub?.cancel();
      _progressSub = null;
      appLog.warn('Update', '多线程下载不可用，回退系统下载');
      final fallbackId = await NativeBridge.startDownload(
        url: url,
        fileName: _fileName,
        title: 'Deepseek KRY ${widget.info.version}',
      );
      if (!mounted) return;
      if (fallbackId == null) {
        setState(() {
          _downloading = false;
          _error = '无法启动下载，换个线路再试';
        });
        return;
      }
      _downloadId = fallbackId;
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 700),
        (_) => _poll(fallbackId),
      );
      return;
    }
    _multiDownloadId = id;
    setState(() {
      _status = DownloadStatus(
        state: 'running',
        downloadedBytes: 0,
        totalBytes: widget.info.apkSize,
        localPath: '',
        reason: id,
        progressPercent: 0,
      );
    });
  }

  /// 处理原生 5 线程下载进度。
  void _onProgress(DownloadStatus status) {
    if (!mounted || !_downloading) return;
    // 只认本次任务的进度，忽略其它任务残留推送。
    if (_multiDownloadId != null && status.reason.isNotEmpty &&
        status.reason != _multiDownloadId) {
      return;
    }

    final now = DateTime.now();
    final seconds = now.difference(_lastTick).inMilliseconds / 1000;
    if (seconds > 0 && status.downloadedBytes >= _lastBytes) {
      _speedBps = ((status.downloadedBytes - _lastBytes) / seconds).round();
    }
    _lastBytes = status.downloadedBytes;
    _lastTick = now;

    if (status.isDone) {
      _progressSub?.cancel();
      setState(() {
        _downloading = false;
        _downloaded = true;
        _status = status;
        _localPath = status.localPath;
      });
      appLog.info('Update', '5 线程下载完成', status.localPath);
      return;
    }
    if (status.state == 'failed') {
      _progressSub?.cancel();
      setState(() {
        _downloading = false;
        _error = '下载失败，换个线路再试';
      });
      return;
    }
    setState(() => _status = status);
  }

  Future<void> _poll(int id) async {
    final status = await NativeBridge.downloadStatus(id);
    if (!mounted) return;
    if (status == null) return;

    final now = DateTime.now();
    final seconds = now.difference(_lastTick).inMilliseconds / 1000;
    if (seconds > 0 && status.downloadedBytes >= _lastBytes) {
      final delta = status.downloadedBytes - _lastBytes;
      _speedBps = (delta / seconds).round();
    }
    _lastBytes = status.downloadedBytes;
    _lastTick = now;

    setState(() => _status = status);

    if (status.isDone) {
      _pollTimer?.cancel();
      var path = status.localPath;
      if (!path.endsWith('.apk')) {
        path = '${path.isEmpty ? '' : '$path/'}$_fileName';
      }
      setState(() {
        _downloading = false;
        _downloaded = true;
        _localPath = path;
      });
      appLog.info('Update', '下载完成', path);
    } else if (status.isFailed) {
      _pollTimer?.cancel();
      setState(() {
        _downloading = false;
        _error = status.reason.isEmpty ? '下载失败，换个线路再试' : status.reason;
      });
    }
  }

  Future<void> _install() async {
    // 安装前最后一道完整性校验：大小 + APK 魔数 + sha256。
    // 加速代理偶尔返回错误内容，必须在唤起安装器前拦下来。
    final verified = await NativeBridge.verifyApk(
      _localPath,
      expectedSize: widget.info.apkSize,
      sha256: widget.info.apkSha256,
    );
    if (!mounted) return;
    if (!verified.ok) {
      setState(() {
        _downloaded = false;
        _localPath = '';
        _error = '安装包校验失败（${verified.reason}），请换一条线路重新下载';
      });
      return;
    }

    final ok = await NativeBridge.installApk(_localPath);
    if (!mounted) return;
    if (!ok) {
      setState(() => _error = '没能唤起安装：可能没给安装权限，也可能安装包路径异常。'
          '已尝试打开授权页，允许后回来再点一次');
      return;
    }
    // 已唤起安装器：清掉安装包，避免长期占用存储。
    // 注意：安装是异步的，这里删的是我们复制给安装器的临时文件，
    // 系统安装流程已拿到授权句柄，不影响安装。
    final path = _localPath;
    _progressSub?.cancel();
    if (path.isNotEmpty) {
      await NativeBridge.deleteApk(path);
      appLog.info('Update', '已清理安装包', path);
    }
    if (!mounted) return;
    setState(() {
      _downloaded = false;
      _localPath = '';
    });
    _showMessage('安装已开始，安装包已清理');
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _cancel() async {
    _pollTimer?.cancel();
    await _progressSub?.cancel();
    _progressSub = null;
    final multiId = _multiDownloadId;
    final id = _downloadId;
    if (multiId != null) {
      await NativeBridge.cancelMultiDownload(multiId);
    } else if (id != null) {
      await NativeBridge.cancelDownload(id);
    }
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _status = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
      title: Row(
        children: [
          Icon(Icons.system_update, color: scheme.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text('发现新版本 ${info.version}')),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '当前 ${Provenance.appVersion}'
                '${info.sizeLabel.isEmpty ? '' : ' · ${info.sizeLabel}'}',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Container(
                constraints: const BoxConstraints(maxHeight: 150),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    info.notes.trim().isEmpty ? '这个版本没有写更新说明。' : info.notes,
                    style: const TextStyle(fontSize: 12, height: 1.55),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                      child: Text('下载线路', style: TextStyle(fontSize: 12.5))),
                  TextButton.icon(
                    onPressed: _probing ? null : _probe,
                    icon: _probing
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.speed, size: 16),
                    label: Text(_probing ? '测速中…' : '自动测速'),
                  ),
                ],
              ),
              Md3Select<String>(
                label: '下载线路',
                value: _proxyId,
                items: [
                  const Md3SelectItem(value: 'auto', label: '自动（用上次最快的）'),
                  for (final proxy in kDownloadProxies)
                    Md3SelectItem(
                      value: proxy.id,
                      label: proxy.isDirect ? proxy.name : '${proxy.name} 加速',
                    ),
                  const Md3SelectItem(value: 'custom', label: '自定义线路'),
                ],
                onChanged: (value) {
                  setState(() => _proxyId = value);
                  appPrefs.downloadProxy = value;
                  appPrefs.save();
                },
              ),
              if (_probes.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final probe in _probes) _probeRow(probe, scheme),
              ],
              if (_downloading || _status != null) ...[
                const SizedBox(height: 14),
                _downloadPanel(scheme),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: scheme.error),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
      actions: [
        if (_downloading)
          TextButton(onPressed: _cancel, child: const Text('取消下载'))
        else
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
        if (!_downloading)
          FilledButton.icon(
            onPressed: _downloaded ? _install : _startDownload,
            icon: Icon(_downloaded ? Icons.install_mobile : Icons.download),
            label: Text(_downloaded ? '安装' : '下载更新'),
          ),
      ],
    );
  }

  Widget _probeRow(ProxyProbe probe, ColorScheme scheme) {
    final color = probe.ok ? AppColors.chartPrimary : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            probe.ok ? Icons.check_circle_outline : Icons.cancel_outlined,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              probe.proxy.name,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
          Text(
            probe.speedLabel,
            style: TextStyle(fontSize: 11, color: color),
          ),
        ],
      ),
    );
  }

  Widget _downloadPanel(ColorScheme scheme) {
    final status = _status;
    final fraction = status == null ? 0.0 : status.fraction;
    final downloaded = status?.downloadedBytes ?? 0;
    final total = status?.totalBytes ?? widget.info.apkSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WaveProgressBar(
          fraction: fraction,
          color: scheme.primary,
          background: scheme.surfaceContainerHighest,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              '${(fraction * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text(
              '${_size(downloaded)} / ${_size(total)}'
              '${_speedBps > 0 ? ' · ${_size(_speedBps)}/s' : ''}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        if (_downloaded)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 13, color: scheme.primary),
                const SizedBox(width: 4),
                const Text('下载完成，点「安装」继续', style: TextStyle(fontSize: 11.5)),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '下载在后台进行，通知栏可以看到进度，退出这个弹窗也不会中断。',
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  String _size(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}

/// 波浪进度条。
///
/// 一条横向的进度，填充部分顶部有两条反向流动的正弦波，
/// 既能看到真实百分比，也不会像普通进度条那样呆板。
class WaveProgressBar extends StatefulWidget {
  final double fraction;
  final Color color;
  final Color background;
  final double height;

  const WaveProgressBar({
    super.key,
    required this.fraction,
    required this.color,
    required this.background,
    this.height = 34,
  });

  @override
  State<WaveProgressBar> createState() => _WaveProgressBarState();
}

class _WaveProgressBarState extends State<WaveProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _WavePainter(
              fraction: widget.fraction.clamp(0.0, 1.0),
              phase: _controller.value,
              color: widget.color,
              background: widget.background,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final double fraction;
  final double phase;
  final Color color;
  final Color background;

  const _WavePainter({
    required this.fraction,
    required this.phase,
    required this.color,
    required this.background,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final bgPaint = Paint()..color = background;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      bgPaint,
    );
    if (fraction <= 0) return;

    final fillWidth = size.width * fraction;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, fillWidth, size.height),
      radius,
    ));

    final fill = Paint()
      ..shader = LinearGradient(
        colors: [color.withValues(alpha: 0.78), color],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromLTWH(0, 0, fillWidth, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, fillWidth, size.height), fill);

    // 两条波：一条往前走，一条慢半拍、透明度更低，叠出水流感。
    _drawWave(canvas, size, fillWidth, 6.0, 0.0,
        Colors.white.withValues(alpha: 0.20));
    _drawWave(canvas, size, fillWidth, 5.0, math.pi,
        Colors.white.withValues(alpha: 0.12));

    canvas.restore();
  }

  void _drawWave(
    Canvas canvas,
    Size size,
    double width,
    double amplitude,
    double phaseOffset,
    Color waveColor,
  ) {
    if (width <= 0) return;
    final wavelength = math.max(width, 80.0);
    final path = Path()..moveTo(0, size.height * 0.48);
    for (double x = 0; x <= width; x += 2) {
      final y = size.height * 0.48 +
          math.sin((x / wavelength) * math.pi * 2 +
                  phase * math.pi * 2 +
                  phaseOffset) *
              amplitude;
      path.lineTo(x, y);
    }
    path
      ..lineTo(width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = waveColor);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.phase != phase ||
      old.fraction != fraction ||
      old.color != color ||
      old.background != background;
}
