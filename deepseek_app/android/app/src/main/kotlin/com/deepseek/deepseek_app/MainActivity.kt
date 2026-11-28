// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 DeepSeek 助手的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

package com.deepseek.deepseek_app

import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebViewDatabase
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 除 Flutter 入口外，这里只做一件事：退出登录时把内嵌 WebView 的会话彻底清干净。
 *
 * 只清 Flutter 侧的 token 是不够的：官方网页把登录态写在 localStorage 与 Cookie 里，
 * 残留下来会导致「退出后一进登录页就又自动登录」。因此需要同时清掉
 * Cookie、WebStorage（localStorage / IndexedDB）以及表单数据。
 */
class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "clearWebSession" -> {
                        try {
                            val cookies = CookieManager.getInstance()
                            cookies.removeAllCookies(null)
                            cookies.flush()

                            // 清 localStorage / sessionStorage / IndexedDB，官方 userToken 就在这里。
                            WebStorage.getInstance().deleteAllData()

                            // 清自动填充与已保存的表单数据。
                            WebViewDatabase.getInstance(applicationContext).clearFormData()

                            result.success(true)
                        } catch (e: Exception) {
                            result.error("clear_web_session_failed", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private companion object {
        const val CHANNEL = "com.deepseek.deepseek_app/session"
    }
}
