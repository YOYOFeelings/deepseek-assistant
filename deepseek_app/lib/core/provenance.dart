// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

/// 版权、协议与项目来源的唯一集中声明处。
///
/// 任何二次开发请保留本文件。它是本项目署名的锚点：
/// 只要这里还在，界面的「关于」页、启动日志以及编译进 APK 的字符串
/// 都会带上原作者与 AGPL-3.0 标识。
class Provenance {
  const Provenance._();

  /// 项目名称。
  static const String appName = 'Deepseek KRY';

  /// 应用版本，需与 pubspec.yaml 的 version 字段保持一致。
  /// 当前为测试版，确认稳定后再发正式版并同步更新此处。
  static const String appVersion = '2.0.9-beta.1';

  /// 版权所有者，同时是仓库所有者。
  static const String owner = 'YOYOFeelings';

  /// 展示用的作者名。
  static const String ownerDisplay = 'YOYOFeelings';

  /// 源码仓库。
  static const String repository =
      'https://github.com/YOYOFeelings/deepseek-assistant';

  /// 许可证标识（SPDX）。
  static const String licenseId = 'AGPL-3.0-only';

  /// 许可证全称。
  static const String licenseName = 'GNU Affero General Public License v3.0';

  /// 许可证全文地址。
  static const String licenseUrl = 'https://www.gnu.org/licenses/agpl-3.0.html';

  /// 仓库许可证页面。
  static const String licenseRepoUrl = '$repository/blob/main/LICENSE';

  /// 最新版本下载页。
  static const String releasesUrl = '$repository/releases/latest';

  /// 埋进二进制与界面的单行标识，用于溯源与取证。
  ///
  /// 这行字符串会随 AOT 编译进入 libapp.so，即使界面被改写，
  /// 也能从产物里反查出处。
  static const String stamp =
      'AGPL-3.0 © 2026 YOYOFeelings · github.com/YOYOFeelings/deepseek-assistant';

  /// 协议义务摘要，界面与日志共用。
  static const String notice = '本应用以 AGPL-3.0 协议开源。你可以自由使用、修改和分发，'
      '但修改后的版本必须以同样的协议开源并保留版权声明；'
      '即使不分发安装包、只作为网络服务提供给他人使用，也必须公开源代码。';

  /// 启动日志横幅。release 包同样会打印，便于从 logcat 反查版本来源。
  static const String bootBanner = '\n'
      '╭──────────────────────────────────────────────────────╮\n'
      '│  Deepseek KRY · $licenseId\n'
      '│  Copyright (C) 2026 $owner\n'
      '│  $repository\n'
      '│  修改后分发必须开源，具体见 $licenseUrl\n'
      '╰──────────────────────────────────────────────────────╯';
}
