// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

package io.github.deepseek.kry

import android.Manifest
import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebViewDatabase
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 原生能力入口：网页会话清理、后台下载、APK 安装、设备信息。
 *
 * 下载刻意交给系统 DownloadManager：
 * 它自带前台服务和通知栏进度，App 退到后台甚至被划掉也会继续下，
 * 比自己维护一个前台 Service 更稳，也更省电。
 */
class MainActivity : FlutterActivity() {

    /** 5 线程分片下载器，懒初始化（需要 MethodChannel 才能推进度）。 */
    private var multiDownloader: MultiThreadDownloader? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val nativeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_CHANNEL)
        multiDownloader = MultiThreadDownloader(applicationContext, nativeChannel)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SESSION_CHANNEL)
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

        nativeChannel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        // ---- 5 线程分片下载 ----
                        "startMultiDownload" -> {
                            val url = call.argument<String>("url").orEmpty()
                            val path = call.argument<String>("path").orEmpty()
                            val size = (call.argument<Number>("size"))?.toLong() ?: 0L
                            val sha256 = call.argument<String>("sha256").orEmpty()
                            if (url.isEmpty() || path.isEmpty()) {
                                result.error("bad_args", "下载地址或路径为空", null)
                                return@setMethodCallHandler
                            }
                            val id = multiDownloader!!.start(url, path, size, sha256)
                            result.success(id)
                        }

                        "checkExistingApk" -> {
                            val path = call.argument<String>("path").orEmpty()
                            val size = (call.argument<Number>("size"))?.toLong() ?: 0L
                            val sha256 = call.argument<String>("sha256").orEmpty()
                            result.success(multiDownloader!!.checkExisting(path, size, sha256))
                        }

                        "verifyApk" -> {
                            val path = call.argument<String>("path").orEmpty()
                            val size = (call.argument<Number>("size"))?.toLong() ?: 0L
                            val sha256 = call.argument<String>("sha256").orEmpty()
                            result.success(multiDownloader!!.verifyApk(path, size, sha256))
                        }

                        "cancelMultiDownload" -> {
                            val id = call.argument<String>("id").orEmpty()
                            multiDownloader!!.cancel(id)
                            result.success(true)
                        }

                        "deleteApk" -> {
                            val path = call.argument<String>("path").orEmpty()
                            result.success(multiDownloader!!.delete(path))
                        }

                        "download" -> {
                            val url = call.argument<String>("url").orEmpty()
                            val fileName = call.argument<String>("fileName").orEmpty()
                            val title = call.argument<String>("title").orEmpty()
                            if (url.isEmpty()) {
                                result.error("bad_args", "下载地址为空", null)
                                return@setMethodCallHandler
                            }
                            ensureNotificationPermission()
                            result.success(startDownload(url, fileName, title))
                        }

                        "downloadStatus" -> {
                            val id = (call.argument<Number>("id"))?.toLong() ?: 0L
                            result.success(queryDownload(id))
                        }

                        "cancelDownload" -> {
                            val id = (call.argument<Number>("id"))?.toLong() ?: 0L
                            val manager =
                                getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            manager.remove(id)
                            result.success(true)
                        }

                        "installApk" -> {
                            val path = call.argument<String>("path").orEmpty()
                            result.success(installApk(path))
                        }

                        "hasInstallPermission" -> result.success(canInstall())

                        "openInstallPermissionSettings" -> {
                            openInstallSettings()
                            result.success(true)
                        }

                        "deviceInfo" -> result.success(
                            mapOf(
                                "model" to "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
                                "os" to "Android ${Build.VERSION.RELEASE}"
                            )
                        )

                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
    }

    // ---------- 下载 ----------

    private fun startDownload(url: String, fileName: String, title: String): Long {
        val name = if (fileName.isEmpty()) "DeepseekKRY.apk" else fileName
        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle(if (title.isEmpty()) "Deepseek KRY 更新" else title)
            .setDescription("正在下载安装包")
            .setMimeType("application/vnd.android.package-archive")
            // 下载中与完成后都在通知栏可见，用户可以随时切回来看进度。
            .setNotificationVisibility(
                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
            )
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(false)
            .setDestinationInExternalFilesDir(
                applicationContext,
                Environment.DIRECTORY_DOWNLOADS,
                name
            )

        // 重复下载同一个文件名时，覆盖旧文件而不是生成 xxx-1.apk。
        request.setVisibleInDownloadsUi(true)

        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        return manager.enqueue(request)
    }

    private fun queryDownload(id: Long): Map<String, Any> {
        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val cursor = manager.query(DownloadManager.Query().setFilterById(id))
        cursor.use {
            if (!it.moveToFirst()) {
                return mapOf(
                    "state" to "failed",
                    "downloaded" to 0,
                    "total" to 0,
                    "percent" to 0,
                    "path" to "",
                    "reason" to "找不到下载任务"
                )
            }
            val status = it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val downloaded =
                it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total =
                it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val localUri =
                it.getString(it.getColumnIndexOrThrow(DownloadManager.COLUMN_LOCAL_URI)).orEmpty()
            val reasonCode = it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))

            val state = when (status) {
                DownloadManager.STATUS_SUCCESSFUL -> "successful"
                DownloadManager.STATUS_FAILED -> "failed"
                DownloadManager.STATUS_PAUSED -> "paused"
                DownloadManager.STATUS_RUNNING -> "running"
                else -> "pending"
            }
            val percent = if (total > 0) ((downloaded * 100) / total).toInt() else 0
            val path = if (localUri.startsWith("file://")) {
                Uri.parse(localUri).path.orEmpty()
            } else {
                // 个别 ROM 不给 local_uri，退回下载目录，由 Dart 侧拼文件名。
                getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.absolutePath.orEmpty()
            }

            return mapOf(
                "state" to state,
                "downloaded" to downloaded,
                "total" to total,
                "percent" to percent,
                "path" to path,
                "reason" to describeReason(reasonCode, status)
            )
        }
    }

    private fun describeReason(code: Int, status: Int): String {
        if (status != DownloadManager.STATUS_FAILED) return ""
        return when (code) {
            DownloadManager.ERROR_INSUFFICIENT_SPACE -> "存储空间不足"
            DownloadManager.ERROR_FILE_ALREADY_EXISTS -> "文件已存在"
            DownloadManager.ERROR_FILE_ERROR -> "写入文件失败"
            DownloadManager.ERROR_HTTP_DATA_ERROR -> "网络数据异常"
            DownloadManager.ERROR_TOO_MANY_REDIRECTS -> "重定向过多，换个下载线路试试"
            DownloadManager.ERROR_UNHANDLED_HTTP_CODE -> "服务器返回异常状态码"
            DownloadManager.ERROR_CANNOT_RESUME -> "无法续传"
            DownloadManager.ERROR_UNKNOWN -> "下载失败，换个线路试试"
            else -> "HTTP $code"
        }
    }

    // ---------- 安装 ----------

    private fun canInstall(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return packageManager.canRequestPackageInstalls()
    }

    private fun openInstallSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:$packageName")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
    }

    private fun installApk(path: String): Boolean {
        if (path.isEmpty()) return false
        val file = File(path)
        if (!file.exists() || file.length() <= 0) return false
        if (!canInstall()) {
            openInstallSettings()
            return false
        }
        return try {
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    // ---------- 通知权限 ----------

    private fun ensureNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_REQUEST_CODE
        )
    }

    private companion object {
        const val SESSION_CHANNEL = "io.github.deepseek.kry/session"
        const val NATIVE_CHANNEL = "io.github.deepseek.kry/native"
        const val NOTIFICATION_REQUEST_CODE = 1001
    }
}
