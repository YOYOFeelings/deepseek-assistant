// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'constants.dart';

/// 登录凭证存储。Android 落到 Keystore 加密的 SharedPreferences，
/// 避免 root 设备直接读到明文 token。
class TokenStore {
  TokenStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  Future<String?> read() => _storage.read(key: AppConstants.storageKeyToken);

  Future<void> save(String token) =>
      _storage.write(key: AppConstants.storageKeyToken, value: token);

  Future<void> clear() => _storage.delete(key: AppConstants.storageKeyToken);
}
