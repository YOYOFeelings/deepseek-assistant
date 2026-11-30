// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

package io.github.deepseek.kry

import android.content.Context
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.min

/**
 * 5 线程分片下载器。
 *
 * 系统 DownloadManager 是单线程的，国内下载 50MB+ 的 APK 经常很慢。
 * 这里把文件按字节范围切成 5 段并发下载，写进同一个 RandomAccessFile 的
 * 不同偏移，最后合成完整文件。断点信息写在同目录的 .part 元数据里，
 * 进程被杀、划掉后台再进来也能接着下，不重复下载。
 *
 * 进度通过 MethodChannel 主动推给 Flutter（downloadProgress 事件）。
 */
class MultiThreadDownloader(
    private val context: Context,
    private val channel: MethodChannel,
) {
    companion object {
        const val THREAD_COUNT = 5
        private const val CONNECT_TIMEOUT = 15_000
        private const val READ_TIMEOUT = 30_000
        private const val BUFFER_SIZE = 64 * 1024
    }

    data class Task(
        val id: String,
        val url: String,
        val path: String,
        val total: Long,
        val downloaded: AtomicLong,
        val cancelled: AtomicBoolean,
        val threads: List<Thread>,
    )

    private val tasks = mutableMapOf<String, Task>()
    private val executor = Executors.newFixedThreadPool(THREAD_COUNT)
    @Volatile
    private var progressSink: MethodChannel.Result? = null

    /** 主线程回调进度用的线程池（MethodChannel 必须在主线程调用）。 */
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    fun setProgressSink(result: MethodChannel.Result) {
        progressSink = result
    }

    /** 检查本地是否已有完整且大小匹配的安装包。 */
    fun checkExisting(rawPath: String, expectedSize: Long): Map<String, Any> {
        val file = File(resolvePath(rawPath))
        val exists = file.exists() && file.length() > 0
        val sizeOk = exists && (expectedSize <= 0 || file.length() == expectedSize)
        return mapOf(
            "exists" to exists,
            "usable" to sizeOk,
            "size" to (if (exists) file.length() else 0L),
            "path" to file.absolutePath,
        )
    }

    /** 把相对文件名解析成应用外部下载目录下的绝对路径。 */
    fun resolvePath(path: String): String {
        if (path.startsWith("/")) return path
        val dir = context.getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS)
        return File(dir, path).absolutePath
    }

    /** 启动（或续传）一个下载任务，返回任务 id。 */
    fun start(url: String, rawPath: String, expectedSize: Long): String {
        val path = resolvePath(rawPath)
        val id = "${url.hashCode()}-${path.hashCode()}"
        // 同一任务已在跑就不重复开。
        tasks[id]?.let { existing ->
            if (existing.threads.any { it.isAlive }) return id
        }

        val file = File(path)
        file.parentFile?.mkdirs()

        val total = if (expectedSize > 0) expectedSize else fetchContentLength(url)
        if (total <= 0) throw IllegalStateException("无法获取文件大小，取消多线程下载")

        // 已有完整文件：直接标记完成，不重下。
        if (file.exists() && file.length() == total) {
            pushProgress(id, total, total, "successful", path)
            return id
        }

        val partMeta = File("$path.part")
        var alreadyDone = 0L
        if (file.exists() && partMeta.exists()) {
            alreadyDone = min(file.length(), total)
        } else {
            // 从头开始：清空旧文件与元数据。
            if (file.exists()) file.delete()
            RandomAccessFile(file, "rwd").use { it.setLength(total) }
            partMeta.writeText("0")
        }

        val cancelled = AtomicBoolean(false)
        val downloaded = AtomicLong(alreadyDone)
        val chunk = total / THREAD_COUNT
        val threads = mutableListOf<Thread>()

        for (i in 0 until THREAD_COUNT) {
            val start = i * chunk
            val end = if (i == THREAD_COUNT - 1) total - 1 else (start + chunk - 1)
            // 断点续传：这一段若已下过，从偏移处接着下。
            val segmentDone = if (i == 0 && alreadyDone > 0 && alreadyDone <= end + 1) alreadyDone else start
            if (segmentDone > end) continue

            val thread = Thread {
                try {
                    downloadSegment(url, file, segmentDone, end, downloaded, total, id, cancelled)
                } catch (e: Exception) {
                    if (!cancelled.get()) {
                        pushProgress(id, downloaded.get(), total, "failed", e.message ?: "下载失败")
                    }
                }
            }
            thread.isDaemon = true
            threads.add(thread)
            executor.execute(thread)
        }

        val task = Task(id, url, path, total, downloaded, cancelled, threads)
        tasks[id] = task
        pushProgress(id, downloaded.get(), total, "running", path)
        return id
    }

    private fun downloadSegment(
        url: String,
        file: File,
        start: Long,
        end: Long,
        downloaded: AtomicLong,
        total: Long,
        id: String,
        cancelled: AtomicBoolean,
    ) {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = CONNECT_TIMEOUT
        conn.readTimeout = READ_TIMEOUT
        conn.setRequestProperty("Range", "bytes=$start-$end")
        conn.setRequestProperty("User-Agent", "Deepseek-KRY-Downloader")
        conn.instanceFollowRedirects = true
        try {
            if (conn.responseCode !in 200..299) {
                throw IllegalStateException("HTTP ${conn.responseCode}")
            }
            RandomAccessFile(file, "rwd").use { raf ->
                raf.seek(start)
                conn.inputStream.use { input ->
                    val buf = ByteArray(BUFFER_SIZE)
                    var lastPush = 0L
                    while (!cancelled.get()) {
                        val read = input.read(buf)
                        if (read == -1) break
                        raf.write(buf, 0, read)
                        val now = downloaded.addAndGet(read.toLong())
                        // 每 200ms 推一次进度，别刷屏。
                        val stamp = System.currentTimeMillis()
                        if (stamp - lastPush > 200) {
                            pushProgress(id, now, total, "running", file.absolutePath)
                            lastPush = stamp
                        }
                    }
                }
            }
        } finally {
            conn.disconnect()
        }

        // 所有线程都结束后判定完成。
        val task = tasks[id]
        if (task != null && task.threads.all { !it.isAlive } && !cancelled.get()) {
            if (downloaded.get() >= total) {
                File("$file.part").delete()
                pushProgress(id, total, total, "successful", file.absolutePath)
            }
        }
    }

    private fun fetchContentLength(url: String): Long {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "HEAD"
        conn.connectTimeout = CONNECT_TIMEOUT
        conn.readTimeout = READ_TIMEOUT
        conn.setRequestProperty("User-Agent", "Deepseek-KRY-Downloader")
        conn.instanceFollowRedirects = true
        return try {
            if (conn.responseCode in 200..299) conn.contentLength.toLong() else -1L
        } finally {
            conn.disconnect()
        }
    }

    fun cancel(id: String) {
        tasks[id]?.cancelled?.set(true)
    }

    /** 删除安装包（安装后清理用）。 */
    fun delete(rawPath: String): Boolean {
        val file = File(resolvePath(rawPath))
        val meta = File("${file.absolutePath}.part")
        var ok = true
        if (file.exists()) ok = file.delete()
        if (meta.exists()) meta.delete()
        return ok
    }

    private fun pushProgress(
        id: String,
        downloaded: Long,
        total: Long,
        state: String,
        extra: String,
    ) {
        mainHandler.post {
            try {
                channel.invokeMethod(
                    "downloadProgress",
                    mapOf(
                        "id" to id,
                        "downloaded" to downloaded,
                        "total" to total,
                        "state" to state,
                        "path" to extra,
                        "percent" to (if (total > 0) (downloaded * 100 / total).toInt() else 0),
                    ),
                )
            } catch (_: Exception) {
                // Flutter 端已卸载，忽略。
            }
        }
    }

    fun shutdown() {
        tasks.values.forEach { it.cancelled.set(true) }
        executor.shutdownNow()
    }
}
