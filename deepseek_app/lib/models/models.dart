// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

// 数据模型。API 返回的 Map 在这里转成强类型，页面不再直接操作动态字典。
// 同时提供 toJson/fromJson，供本地缓存持久化使用。

double _asDouble(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);
int _asInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
bool _asBool(dynamic v) => v == true || v == 'true' || v == 1;

class Balance {
  final double total;
  final double granted;
  final double toppedUp;
  final double consumed;
  final String currency;

  const Balance({
    required this.total,
    required this.granted,
    required this.toppedUp,
    required this.consumed,
    this.currency = 'CNY',
  });

  Map<String, dynamic> toJson() => {
        'total': total,
        'granted': granted,
        'toppedUp': toppedUp,
        'consumed': consumed,
        'currency': currency,
      };

  factory Balance.fromJson(Map<String, dynamic> j) => Balance(
        total: _asDouble(j['total']),
        granted: _asDouble(j['granted']),
        toppedUp: _asDouble(j['toppedUp']),
        consumed: _asDouble(j['consumed']),
        currency: (j['currency'] as String?) ?? 'CNY',
      );
}

class UserProfile {
  final String nickname;
  final String phoneMasked;
  final String emailMasked;
  final String areaCode;
  final bool verified;

  /// 实名认证详情，未实名时为空。
  final String realNameMasked;
  final String idCardMasked;

  /// 头像地址，可能为空。
  final String avatarUrl;

  const UserProfile({
    required this.nickname,
    required this.phoneMasked,
    this.emailMasked = '',
    this.areaCode = '',
    required this.verified,
    this.realNameMasked = '',
    this.idCardMasked = '',
    this.avatarUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'nickname': nickname,
        'phoneMasked': phoneMasked,
        'emailMasked': emailMasked,
        'areaCode': areaCode,
        'verified': verified,
        'realNameMasked': realNameMasked,
        'idCardMasked': idCardMasked,
        'avatarUrl': avatarUrl,
      };

  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        nickname: (j['nickname'] as String?) ?? '',
        phoneMasked: (j['phoneMasked'] as String?) ?? '',
        emailMasked: (j['emailMasked'] as String?) ?? '',
        areaCode: (j['areaCode'] as String?) ?? '',
        verified: _asBool(j['verified']),
        realNameMasked: (j['realNameMasked'] as String?) ?? '',
        idCardMasked: (j['idCardMasked'] as String?) ?? '',
        avatarUrl: (j['avatarUrl'] as String?) ?? '',
      );
}

class ApiKeyInfo {
  /// 删除时作为 redacted_key 回传。
  final String sensitiveId;
  final String name;
  final String masked;
  final String createdAt;

  /// 删除接口的 created_at 参数需要原始毫秒时间戳（会除以 1000 回传）。
  final int createdAtMs;

  /// 删除/更新接口需要回传 tracking_id。
  final String trackingId;

  const ApiKeyInfo({
    required this.sensitiveId,
    required this.name,
    required this.masked,
    required this.createdAt,
    this.createdAtMs = 0,
    this.trackingId = '',
  });

  Map<String, dynamic> toJson() => {
        'sensitiveId': sensitiveId,
        'name': name,
        'masked': masked,
        'createdAt': createdAt,
        'createdAtMs': createdAtMs,
        'trackingId': trackingId,
      };

  factory ApiKeyInfo.fromJson(Map<String, dynamic> j) => ApiKeyInfo(
        sensitiveId: (j['sensitiveId'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        masked: (j['masked'] as String?) ?? '',
        createdAt: (j['createdAt'] as String?) ?? '',
        createdAtMs: _asInt(j['createdAtMs']),
        trackingId: (j['trackingId'] as String?) ?? '',
      );
}

class CreatedApiKey {
  final String sensitiveId;
  final String name;
  final String fullKey;

  const CreatedApiKey({
    required this.sensitiveId,
    required this.name,
    required this.fullKey,
  });
}

class PaymentOrder {
  final String orderId;
  final String payUrl;
  final String amount;
  final String method;

  const PaymentOrder({
    required this.orderId,
    required this.payUrl,
    required this.amount,
    required this.method,
  });
}

// 一条充值或赠送记录。两类账单在页面上合并展示，用 kind 区分。
class BillingRecord {
  final String id;
  final bool isGift;
  final double amount;
  final String currency;
  final String channel;
  final String status;
  final String createdAt;
  final String effectiveAt;
  final String? note;

  const BillingRecord({
    required this.id,
    required this.isGift,
    required this.amount,
    required this.currency,
    required this.channel,
    required this.status,
    required this.createdAt,
    required this.effectiveAt,
    this.note,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'isGift': isGift,
        'amount': amount,
        'currency': currency,
        'channel': channel,
        'status': status,
        'createdAt': createdAt,
        'effectiveAt': effectiveAt,
        if (note != null) 'note': note,
      };

  factory BillingRecord.fromJson(Map<String, dynamic> j) => BillingRecord(
        id: (j['id'] as String?) ?? '',
        isGift: _asBool(j['isGift']),
        amount: _asDouble(j['amount']),
        currency: (j['currency'] as String?) ?? 'CNY',
        channel: (j['channel'] as String?) ?? '',
        status: (j['status'] as String?) ?? '',
        createdAt: (j['createdAt'] as String?) ?? '',
        effectiveAt: (j['effectiveAt'] as String?) ?? '',
        note: j['note'] as String?,
      );
}

// 某个 API Key 在某个时间桶的用量。date 到天，hour 是 0–23 的小时。
class KeyUsagePoint {
  final String date;
  final int hour;
  final int tokens;
  final int requests;
  final double cost;

  /// 产生这条数据的模型。flash 和 pro 分开统计靠它。
  final String model;

  const KeyUsagePoint({
    required this.date,
    required this.hour,
    this.tokens = 0,
    this.requests = 0,
    this.cost = 0,
    this.model = '',
  });

  Map<String, dynamic> toJson() => {
        'date': date,
        'hour': hour,
        'tokens': tokens,
        'requests': requests,
        'cost': cost,
        if (model.isNotEmpty) 'model': model,
      };

  factory KeyUsagePoint.fromJson(Map<String, dynamic> j) => KeyUsagePoint(
        date: (j['date'] as String?) ?? '',
        hour: _asInt(j['hour']),
        tokens: _asInt(j['tokens']),
        requests: _asInt(j['requests']),
        cost: _asDouble(j['cost']),
        model: (j['model'] as String?) ?? '',
      );
}

/// 单个模型的用量汇总，用于把 flash / pro 分开显示。
class ModelUsage {
  final String model;
  final int tokens;
  final int requests;
  final double cost;

  const ModelUsage({
    required this.model,
    required this.tokens,
    required this.requests,
    required this.cost,
  });

  /// 语音类模型归类。
  ///
  /// 网页端的模型名花样很多（speech / whisper / audio / voice …），
  /// 只认 asr / tts 两个词会把语音用量漏掉，表现为「网页有、App 显示没有」。
  /// 这里尽量放宽关键词，同时保证 ASR 与 TTS 互不串类。
  bool get isAsr => _matches([
        'asr', 'speech-to-text', 'speech2text', 'stt',
        'whisper', 'transcribe', 'recognition', '识别',
      ]);

  bool get isTts => _matches([
        'tts', 'text-to-speech', 'text2speech', 'audio-speech',
        'speech synthesis', 'synthesis', 'voice', '朗读', '合成',
      ]);

  /// 只要归到任一类语音就算语音模型。
  bool get isVoice => isAsr || isTts || _matches(['speech', 'audio']);

  bool _matches(List<String> keys) {
    final lower = model.toLowerCase();
    return keys.any(lower.contains);
  }

  String get displayName => model.isEmpty ? '未标注模型' : model;
}

// 按 API Key 聚合的用量明细。一个 Key 下可能用过多个模型，
// 所以模型是列表而不是单值，否则只会显示其中一个（比如只有 flash，没有 pro）。
class KeyUsageGroup {
  final String keyName;
  final String trackingId;
  final List<String> models;
  final List<KeyUsagePoint> points;

  const KeyUsageGroup({
    required this.keyName,
    required this.trackingId,
    required this.models,
    required this.points,
  });

  Map<String, dynamic> toJson() => {
        'keyName': keyName,
        'trackingId': trackingId,
        'models': models,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory KeyUsageGroup.fromJson(Map<String, dynamic> j) {
    // 旧版缓存只存了单个 model，读出来时补成列表，避免升级后模型信息丢失。
    final rawModels = j['models'];
    final models = rawModels is List
        ? rawModels.map((m) => '$m').where((m) => m.isNotEmpty).toList()
        : <String>[
            if ((j['model'] as String?)?.isNotEmpty ?? false)
              j['model'] as String,
          ];
    return KeyUsageGroup(
      keyName: (j['keyName'] as String?) ?? '',
      trackingId: (j['trackingId'] as String?) ?? '',
      models: models,
      points: (j['points'] as List?)
              ?.whereType<Map>()
              .map((p) => KeyUsagePoint.fromJson(Map<String, dynamic>.from(p)))
              .toList() ??
          [],
    );
  }

  int get totalTokens => points.fold(0, (sum, point) => sum + point.tokens);
  int get totalRequests => points.fold(0, (sum, point) => sum + point.requests);
  double get totalCost => points.fold(0.0, (sum, point) => sum + point.cost);

  /// 展示用模型名，多个模型用「 / 」连接。
  String get modelLabel => models.isEmpty ? '' : models.join(' / ');

  /// 按模型拆开的汇总，费用从高到低。flash 与 pro 各自一行。
  List<ModelUsage> get modelTotals {
    final byModel = <String, ModelUsage>{};
    for (final point in points) {
      final key = point.model;
      final current = byModel[key];
      byModel[key] = ModelUsage(
        model: key,
        tokens: (current?.tokens ?? 0) + point.tokens,
        requests: (current?.requests ?? 0) + point.requests,
        cost: (current?.cost ?? 0) + point.cost,
      );
    }
    final list = byModel.values
        .where((m) => m.tokens > 0 || m.requests > 0 || m.cost > 0)
        .toList();
    list.sort((a, b) => b.cost.compareTo(a.cost));
    return list;
  }

  /// 实际出现过的模型名（来自数据本身，比接口的 models 字段可靠）。
  List<String> get observedModels => modelTotals
      .map((m) => m.model)
      .where((m) => m.isNotEmpty)
      .toList(growable: false);
}

/// 时间范围的快捷项，对应官方用量页的筛选。
enum UsagePreset {
  today('今天'),
  last7('近 7 天'),
  last30('近 30 天'),
  thisMonth('本月'),
  lastMonth('上月'),
  custom('自定义');

  const UsagePreset(this.label);

  final String label;
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _shortDate(DateTime value) =>
    '${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';

/// 用量统计的时间范围。
///
/// 区间统一为左闭右开 [start, end)，且按本地时区的自然日切分，
/// 这样「今天」永远是 00:00 到次日 00:00，不会因为时区偏移少算几个小时。
/// 自定义范围保留用户选的起止日期，结束日当天也算在内。
class UsageRange {
  final UsagePreset preset;
  final DateTime? customStart;
  final DateTime? customEnd;

  const UsageRange(this.preset, {this.customStart, this.customEnd});

  const UsageRange.today() : this(UsagePreset.today);

  factory UsageRange.custom(DateTime start, DateTime end) {
    final a = _dateOnly(start);
    final b = _dateOnly(end);
    // 日期填反了就交换，而不是把范围压成一天——用户多半是选错了顺序。
    final from = a.isAfter(b) ? b : a;
    final to = a.isAfter(b) ? a : b;
    return UsageRange(UsagePreset.custom, customStart: from, customEnd: to);
  }

  bool get isCustom => preset == UsagePreset.custom;

  /// 下拉里显示的文字。自定义时直接显示起止日期，一眼能看出选的是哪一段。
  String get label {
    if (isCustom && customStart != null && customEnd != null) {
      return '${_shortDate(customStart!)} - ${_shortDate(customEnd!)}';
    }
    return preset.label;
  }

  /// 只有单日范围适合按小时铺 24 个槽，其余按天聚合。
  bool get isHourly {
    final (start, end) = resolve();
    return end.difference(start).inHours <= 24;
  }

  (DateTime, DateTime) resolve([DateTime? now]) {
    final current = now ?? DateTime.now();
    final today = _dateOnly(current);
    final tomorrow = today.add(const Duration(days: 1));
    switch (preset) {
      case UsagePreset.today:
        return (today, tomorrow);
      case UsagePreset.last7:
        return (today.subtract(const Duration(days: 6)), tomorrow);
      case UsagePreset.last30:
        return (today.subtract(const Duration(days: 29)), tomorrow);
      case UsagePreset.thisMonth:
        return (DateTime(current.year, current.month, 1), tomorrow);
      case UsagePreset.lastMonth:
        return (
          DateTime(current.year, current.month - 1, 1),
          DateTime(current.year, current.month, 1),
        );
      case UsagePreset.custom:
        final start = customStart ?? today;
        final end = customEnd ?? start;
        return (_dateOnly(start), _dateOnly(end).add(const Duration(days: 1)));
    }
  }

  Map<String, dynamic> toJson() => {
        'preset': preset.name,
        if (customStart != null) 'start': customStart!.toIso8601String(),
        if (customEnd != null) 'end': customEnd!.toIso8601String(),
      };

  factory UsageRange.fromJson(Map<String, dynamic> j) {
    final preset = UsagePreset.values.firstWhere(
      (p) => p.name == j['preset'],
      orElse: () => UsagePreset.last7,
    );
    final start = DateTime.tryParse('${j['start'] ?? ''}');
    final end = DateTime.tryParse('${j['end'] ?? ''}');
    if (preset == UsagePreset.custom && start != null && end != null) {
      return UsageRange.custom(start, end);
    }
    return UsageRange(preset);
  }
}

// 当前账号的一条登录记录。token_id 用于注销该设备，is_current 标出本机。
class LoginDevice {
  final String tokenId;
  final String name;
  final String os;
  final String createdAt;
  final bool isCurrent;
  final String label;

  const LoginDevice({
    required this.tokenId,
    required this.name,
    required this.os,
    required this.createdAt,
    this.isCurrent = false,
    this.label = '',
  });

  Map<String, dynamic> toJson() => {
        'tokenId': tokenId,
        'name': name,
        'os': os,
        'createdAt': createdAt,
        'isCurrent': isCurrent,
        'label': label,
      };

  factory LoginDevice.fromJson(Map<String, dynamic> j) => LoginDevice(
        tokenId: (j['tokenId'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        os: (j['os'] as String?) ?? '',
        createdAt: (j['createdAt'] as String?) ?? '',
        isCurrent: _asBool(j['isCurrent']),
        label: (j['label'] as String?) ?? '',
      );

  /// 接口的 os 字段并不总是可读文本：实测有数字枚举、全大写常量，
  /// 也有带版本号的完整名称。这里统一转成一句人话，实在认不出就原样显示。
  String get osLabel {
    final raw = os.trim();
    if (raw.isEmpty) return _guessOsFromName();
    final lower = raw.toLowerCase();

    // 已经是 "Android 14" 这种可读文本，直接用。
    if (RegExp(r'[A-Za-z]').hasMatch(raw) &&
        !_enumWords.contains(lower) &&
        lower != 'web' &&
        lower != 'browser') {
      return raw;
    }
    if (lower.contains('android')) return 'Android';
    if (lower.contains('ios') || lower.contains('iphone')) return 'iOS';
    if (lower.contains('ipad')) return 'iPadOS';
    if (lower.contains('windows') || lower == 'win') return 'Windows';
    if (lower.contains('mac')) return 'macOS';
    if (lower.contains('linux')) return 'Linux';
    if (lower.contains('web') || lower.contains('browser')) return '网页端';
    if (lower.contains('harmony')) return 'HarmonyOS';

    switch (raw) {
      case '1':
        return 'Android';
      case '2':
        return 'iOS';
      case '3':
        return '网页端';
      case '4':
        return 'Windows';
      case '5':
        return 'macOS';
      case '6':
        return 'Linux';
    }
    return _guessOsFromName();
  }

  static const _enumWords = {
    'android',
    'ios',
    'ipados',
    'windows',
    'win',
    'macos',
    'mac',
    'linux',
    'web',
    'browser',
    'harmonyos',
    'unknown',
    'other',
    'mobile',
  };

  String _guessOsFromName() {
    final text = '$name $label'.toLowerCase();
    if (text.contains('iphone') || text.contains('ipad')) return 'iOS';
    if (text.contains('android') ||
        text.contains('xiaomi') ||
        text.contains('huawei') ||
        text.contains('oppo') ||
        text.contains('vivo') ||
        text.contains('redmi') ||
        text.contains('honor') ||
        text.contains('pixel')) {
      return 'Android';
    }
    if (text.contains('mac')) return 'macOS';
    if (text.contains('windows') || text.contains('win')) return 'Windows';
    if (text.contains('linux')) return 'Linux';
    if (text.contains('chrome') ||
        text.contains('safari') ||
        text.contains('edge') ||
        text.contains('firefox')) {
      return '网页端';
    }
    return '未知设备';
  }

  /// 列表主标题：设备名优先，没有就退回系统名。
  String get title {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return osLabel == '未知设备' ? '未知设备' : '$osLabel 设备';
  }
}

// 一次用量查询的结果：按 Key 聚合的明细，加上本次覆盖到的模型列表。
// 模型列表来自接口的 models 字段，用来兜底补齐某个 Key 只回了一半模型的情况。
class UsageSnapshot {
  final List<KeyUsageGroup> groups;
  final List<String> models;

  const UsageSnapshot({this.groups = const [], this.models = const []});

  static const UsageSnapshot empty = UsageSnapshot();
}
