// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

import 'package:flutter/foundation.dart';

/// 数据变更广播。
///
/// 充值成功后余额、账单、概览都要跟着刷新，但几个页面被 PageView 保活，
/// 彼此不持有引用。用一个版本号做信号，监听方自增即重新拉数据。
final ValueNotifier<int> dataRefreshNotifier = ValueNotifier<int>(0);

/// 通知所有监听方：账号数据变了，该重新拉了。
void notifyDataChanged() => dataRefreshNotifier.value++;
