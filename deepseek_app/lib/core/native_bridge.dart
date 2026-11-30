// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';

import 'package:flutter/services.dart';

import 'app_log.dart';

/// 下载任务状态，字段与 Android DownloadManager 对齐。
class DownloadStatus {
  /// pending / running / paused / successful / failed
  final String state;
  final int downloadedBytes;
  final int totalBytes;
  final String localPath;
  final String reason;
  final int progressPercent;

  const DownloadStatus({
    required this.state,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.localPath,
    required this.reason,
    required this.progressPercent,
  });

  bool get isDone => state == 'successful';
  bool get isFailed => state == 'failed';
  bool get isRunning =>
      state == 'running' || state == 'pending' || state == 'paused';

  double get fraction {
    if (totalBytes > 0) {
      return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
    }
    return (progressPercent / 100).clamp(0.0, 1.0);
  }
}

/// 原生能力桥接：后台下载、安装、设备信息。
///
/// 下载交给系统 DownloadManager：App 切到后台甚至被划掉，下载仍然继续，
/// 通知栏自带进度，不需要自己维护前台服务。
class NativeBridge {
  const NativeBridge._();

  static const MethodChannel channel =
      MethodChannel('io.github.deepseek.kry/native');

  /// 5 线程分片下载的进度流。原生侧主动 invokeMethod("downloadProgress")，
  /// 这里转成流，更新弹窗订阅即可，不必再定时轮询。
  static final StreamController<DownloadStatus> _progressController =
      StreamController<DownloadStatus>.broadcast();

  static Stream<DownloadStatus> get downloadProgress =>
      _progressController.stream;

  /// 在 App 启动时调用一次，注册原生→Dart 的进度回调。
  static void installProgressListener() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'downloadProgress') {
        final map = call.arguments as Map<dynamic, dynamic>?;
        if (map == null) return;
        _progressController.add(DownloadStatus(
          state: '${map['state'] ?? 'running'}',
          downloadedBytes: (map['downloaded'] as num?)?.toInt() ?? 0,
          totalBytes: (map['total'] as num?)?.toInt() ?? 0,
          localPath: '${map['path'] ?? ''}',
          reason: '${map['id'] ?? ''}', // 复用 reason 字段带任务 id
          progressPercent: (map['percent'] as num?)?.toInt() ?? 0,
        ));
      }
    });
  }

  static Future<int?> startDownload({
    required String url,
    required String fileName,
    required String title,
  }) async {
    try {
      final id = await channel.invokeMethod<int>('download', {
        'url': url,
        'fileName': fileName,
        'title': title,
      });
      appLog.info('Download', '已提交下载任务 #$id', url);
      return id;
    } catch (e, s) {
      appLog.error('Download', '提交下载任务失败', '$e\n$s');
      return null;
    }
  }

  static Future<DownloadStatus?> downloadStatus(int id) async {
    try {
      final map = await channel.invokeMapMethod<String, dynamic>(
        'downloadStatus',
        {'id': id},
      );
      if (map == null) return null;
      return DownloadStatus(
        state: '${map['state'] ?? 'pending'}',
        downloadedBytes: (map['downloaded'] as num?)?.toInt() ?? 0,
        totalBytes: (map['total'] as num?)?.toInt() ?? 0,
        localPath: '${map['path'] ?? ''}',
        reason: '${map['reason'] ?? ''}',
        progressPercent: (map['percent'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      appLog.warn('Download', '查询下载进度失败', e);
      return null;
    }
  }

  static Future<void> cancelDownload(int id) async {
    try {
      await channel.invokeMethod<void>('cancelDownload', {'id': id});
    } catch (e) {
      appLog.warn('Download', '取消下载失败', e);
    }
  }

  /// 唤起系统安装器。返回 false 表示没有安装权限或文件不存在。
  static Future<bool> installApk(String path) async {
    try {
      final ok = await channel.invokeMethod<bool>('installApk', {'path': path});
      appLog.info('Download', '唤起安装器：${ok == true ? '成功' : '被拒绝'}', path);
      return ok == true;
    } catch (e, s) {
      appLog.error('Download', '唤起安装器失败', '$e\n$s');
      return false;
    }
  }

  static Future<bool> hasInstallPermission() async {
    try {
      return await channel.invokeMethod<bool>('hasInstallPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallPermissionSettings() async {
    try {
      await channel.invokeMethod<void>('openInstallPermissionSettings');
    } catch (e) {
      appLog.warn('Download', '打开安装权限设置失败', e);
    }
  }

  /// 检查本地是否已有可用的安装包。
  ///
  /// 不再只看文件大小：原生侧会校验 APK 魔数，并在给出 sha256 时比对摘要，
  /// 避免把加速代理返回的坏包 / HTML 错误页当成可用包。
  static Future<({bool exists, bool usable, int size, String path, String reason})>
      checkExistingApk(
    String path, {
    int expectedSize = 0,
    String sha256 = '',
  }) async {
    try {
      final map = await channel.invokeMapMethod<String, dynamic>(
        'checkExistingApk',
        {'path': path, 'size': expectedSize, 'sha256': sha256},
      );
      return (
        exists: map?['exists'] == true,
        usable: map?['usable'] == true,
        size: (map?['size'] as num?)?.toInt() ?? 0,
        path: '${map?['path'] ?? ''}',
        reason: '${map?['reason'] ?? ''}',
      );
    } catch (_) {
      return (
        exists: false,
        usable: false,
        size: 0,
        path: '',
        reason: ''
      );
    }
  }

  /// 安装前对本地安装包做完整性校验（大小 + APK 魔数 + 可选 sha256）。
  /// 返回 ok=false 时不要用这个包安装。
  static Future<({bool ok, String reason})> verifyApk(
    String path, {
    int expectedSize = 0,
    String sha256 = '',
  }) async {
    try {
      final map = await channel.invokeMapMethod<String, dynamic>(
        'verifyApk',
        {'path': path, 'size': expectedSize, 'sha256': sha256},
      );
      return (
        ok: map?['ok'] == true,
        reason: '${map?['reason'] ?? ''}',
      );
    } catch (_) {
      return (ok: false, reason: '无法校验安装包');
    }
  }

  /// 启动 5 线程分片下载（支持断点续传），返回任务 id。
  ///
  /// [sha256] 非空时原生侧会在复用/完成时使用摘要校验，坏包直接判失败。
  static Future<String?> startMultiDownload({
    required String url,
    required String path,
    int size = 0,
    String sha256 = '',
  }) async {
    try {
      final id = await channel.invokeMethod<String>('startMultiDownload', {
        'url': url,
        'path': path,
        'size': size,
        'sha256': sha256,
      });
      appLog.info('Download', '已提交 5 线程下载任务 $id', url);
      return id;
    } catch (e, s) {
      appLog.error('Download', '5 线程下载启动失败', '$e\n$s');
      return null;
    }
  }

  static Future<void> cancelMultiDownload(String id) async {
    try {
      await channel.invokeMethod<void>('cancelMultiDownload', {'id': id});
    } catch (e) {
      appLog.warn('Download', '取消多线程下载失败', e);
    }
  }

  /// 删除安装包（安装后清理，避免长期占内存）。
  static Future<bool> deleteApk(String path) async {
    try {
      final ok = await channel.invokeMethod<bool>('deleteApk', {'path': path});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// 设备型号与系统版本，登录接口的 os 字段需要它。
  static Future<({String model, String os})> deviceInfo() async {
    try {
      final map = await channel.invokeMapMethod<String, dynamic>('deviceInfo');
      return (
        model: '${map?['model'] ?? 'Android'}',
        os: '${map?['os'] ?? 'Android'}',
      );
    } catch (_) {
      return (model: 'Android', os: 'Android');
    }
  }
}
