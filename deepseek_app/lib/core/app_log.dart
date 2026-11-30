// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 日志分类：普通运行日志与网络请求日志分开记录、分开展示。
enum LogCategory { normal, request }

/// 一条日志。
class LogEntry {
  final DateTime time;
  final String level;
  final String tag;
  final String message;
  final String? detail;

  const LogEntry({
    required this.time,
    required this.level,
    required this.tag,
    required this.message,
    this.detail,
  });

  String get timeLabel {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  Map<String, dynamic> toJson() => {
        't': time.millisecondsSinceEpoch,
        'l': level,
        'g': tag,
        'm': message,
        if (detail != null && detail!.isNotEmpty) 'd': detail,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        time:
            DateTime.fromMillisecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
        level: (j['l'] as String?) ?? 'INFO',
        tag: (j['g'] as String?) ?? '',
        message: (j['m'] as String?) ?? '',
        detail: j['d'] as String?,
      );

  String toLine() {
    final head = '$timeLabel [$level] '
        '${tag.isEmpty ? '' : '($tag) '}$message';
    if (detail == null || detail!.isEmpty) return head;
    return '$head\n    $detail';
  }
}

/// 应用内日志。
///
/// 目的很具体：接口返回空、返回非 JSON、被风控拦截这类问题时，
/// 用户能直接把日志发出来，不用连电脑抓 logcat。
///
/// 内存环形缓冲 + 节流落盘，最多 3000 条。网络请求单独成一类，
/// 和普通日志分文件存储、分开关展示，排查时不会互相淹没。
class AppLog {
  AppLog._();

  static final AppLog instance = AppLog._();

  /// 环形缓冲上限。用户要求从 300 提到 3000。
  static const int _maxEntries = 3000;
  static const String _storageKey = 'app_log_v1';
  static const String _requestStorageKey = 'app_request_log_v1';

  final List<LogEntry> _entries = [];
  final List<LogEntry> _requestEntries = [];
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final ValueNotifier<int> requestRevision = ValueNotifier<int>(0);
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Timer? _flushTimer;
  bool _loaded = false;

  List<LogEntry> get entries => List<LogEntry>.unmodifiable(_entries);
  List<LogEntry> get requestEntries =>
      List<LogEntry>.unmodifiable(_requestEntries);

  int get errorCount => _entries.where((e) => e.level == 'ERROR').length;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    await _loadInto(_entries, _storageKey, revision);
    await _loadInto(_requestEntries, _requestStorageKey, requestRevision);
  }

  Future<void> _loadInto(
    List<LogEntry> target,
    String key,
    ValueNotifier<int> notifier,
  ) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      target
        ..clear()
        ..addAll(decoded
            .whereType<Map>()
            .map((m) => LogEntry.fromJson(Map<String, dynamic>.from(m))));
      notifier.value++;
    } catch (_) {
      // 日志自身出错不再写日志，避免递归。
    }
  }

  void info(String tag, Object message, [Object? detail]) =>
      add('INFO', tag, message, detail);

  void warn(String tag, Object message, [Object? detail]) =>
      add('WARN', tag, message, detail);

  void error(String tag, Object message, [Object? detail]) =>
      add('ERROR', tag, message, detail);

  /// 网络请求日志：单独成一类、单独存储。
  void request(String level, String tag, Object message, [Object? detail]) =>
      _add(level, tag, message, detail, LogCategory.request);

  void add(String level, String tag, Object message, [Object? detail]) =>
      _add(level, tag, message, detail, LogCategory.normal);

  void _add(
    String level,
    String tag,
    Object message,
    Object? detail,
    LogCategory category,
  ) {
    final text = _stringify(message);
    final extra = detail == null ? null : _stringify(detail);
    final target =
        category == LogCategory.request ? _requestEntries : _entries;
    target.add(LogEntry(
      time: DateTime.now(),
      level: level,
      tag: tag,
      message: _clip(text, 1200),
      detail: extra == null ? null : _clip(extra, 3000),
    ));
    while (target.length > _maxEntries) {
      target.removeAt(0);
    }
    if (category == LogCategory.request) {
      requestRevision.value++;
    } else {
      revision.value++;
    }
    _scheduleFlush();
    if (kDebugMode) {
      debugPrint('[$level] $tag $text');
    }
  }

  String _stringify(Object? value) {
    if (value is Error) return '$value\n${value.stackTrace ?? ''}'.trim();
    return '$value';
  }

  String _clip(String value, int max) =>
      value.length <= max ? value : '${value.substring(0, max)}…';

  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(seconds: 2), flush);
  }

  Future<void> flush() async {
    await _flushInto(_entries, _storageKey);
    await _flushInto(_requestEntries, _requestStorageKey);
  }

  Future<void> _flushInto(List<LogEntry> source, String key) async {
    try {
      final payload = jsonEncode(
        source.map((e) => e.toJson()).toList(growable: false),
      );
      await _storage.write(key: key, value: payload);
    } catch (_) {
      // 存不下就算了，内存里的还在。
    }
  }

  Future<void> clear() async {
    _entries.clear();
    _requestEntries.clear();
    revision.value++;
    requestRevision.value++;
    try {
      await _storage.delete(key: _storageKey);
      await _storage.delete(key: _requestStorageKey);
    } catch (_) {}
  }

  /// 只清空普通日志（请求日志保留）。
  Future<void> clearNormal() async {
    _entries.clear();
    revision.value++;
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {}
  }

  /// 导出为可直接粘贴的纯文本。
  String export() => _exportList(_entries);

  /// 导出请求日志。
  String exportRequests() => _exportList(_requestEntries);

  String _exportList(List<LogEntry> source) {
    if (source.isEmpty) return '暂无日志';
    return source.map((e) => e.toLine()).join('\n');
  }

  /// 安装全局兜底：Flutter 框架异常与未捕获的异步异常都进日志，
  /// 页面不再因为一个空字段直接闪退。
  static void installGlobalHandlers() {
    final log = AppLog.instance;
    FlutterError.onError = (details) {
      log.error(
          'Flutter', details.exceptionAsString(), details.stack?.toString());
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      log.error('Uncaught', error, stack);
      return true;
    };
  }
}

/// 简写入口，避免每个文件都写 AppLog.instance。
AppLog get appLog => AppLog.instance;
