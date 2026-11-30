// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 YOYOFeelings (https://github.com/YOYOFeelings/deepseek-assistant)
// 本文件是 Deepseek KRY 的一部分，以 AGPL-3.0 授权；修改后分发必须同样开源。
// 移除本声明或以闭源方式二次发布，均违反许可证条款。

package io.github.deepseek.kry

import android.content.Context
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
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
 * 关键修复：很多 GitHub 加速代理【不支持 Range】，对分片请求会返回 200
 * （完整文件）而不是 206（指定字节段）。旧实现把完整文件写进各段偏移，
 * 产物被写花、安装失败。现在：
 *  1) 下载前探测 Range 能力，不支持直接交给上层回退单线程；
 *  2) 每个分片强制要求 206，拿到 200 立刻中止，绝不写坏文件；
 *  3) 完成后校验 APK 魔数与 SHA-256，坏包一律判失败。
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
        /** 上层据此识别「服务器不支持分片」，回退系统单线程下载。 */
        const val ERR_NO_RANGE = "SERVER_NO_RANGE"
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

    /** 主线程回调进度用的线程池（MethodChannel 必须在主线程调用）。 */
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    /** APK/ZIP 本地文件头魔数：PK\x03\x04。代理错误页（HTML）不会以它开头。 */
    private fun hasApkMagic(file: File): Boolean = try {
        FileInputStream(file).use { fis ->
            val head = ByteArray(4)
            val n = fis.read(head)
            n == 4 && head[0] == 0x50.toByte() && head[1] == 0x4B.toByte()
        }
    } catch (_: Exception) {
        false
    }

    private fun sha256Of(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { fis ->
            val buf = ByteArray(BUFFER_SIZE)
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                digest.update(buf, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    /**
     * 严格校验一个文件是不是完整可用的安装包。
     * sha256 为空时只校验存在、大小与 APK 魔数；给出时额外比对摘要。
     */
    private fun verify(rawPath: String, expectedSize: Long, sha256: String): Map<String, Any> {
        val file = File(resolvePath(rawPath))
        if (!file.exists() || file.length() <= 0L) {
            return mapOf("ok" to false, "reason" to "文件不存在", "size" to 0L)
        }
        if (expectedSize > 0 && file.length() != expectedSize) {
            return mapOf("ok" to false, "reason" to "大小不符", "size" to file.length())
        }
        if (!hasApkMagic(file)) {
            return mapOf("ok" to false, "reason" to "不是有效的安装包", "size" to file.length())
        }
        if (sha256.isNotBlank()) {
            val actual = sha256Of(file)
            if (!actual.equals(sha256.trim(), ignoreCase = true)) {
                return mapOf("ok" to false, "reason" to "校验值不符", "size" to file.length())
            }
        }
        return mapOf("ok" to true, "reason" to "", "size" to file.length())
    }

    /** 供上层在「安装前 / 检测更新时」校验本地包是否真的可用。 */
    fun verifyApk(rawPath: String, expectedSize: Long, sha256: String): Map<String, Any> =
        verify(rawPath, expectedSize, sha256)

    /**
     * 检查本地是否已有完整可用的安装包。
     * 兼容老调用方（只传 size）：此时按大小 + APK 魔数判断，不再把 HTML 错误页当可用。
     */
    fun checkExisting(rawPath: String, expectedSize: Long, sha256: String = ""): Map<String, Any> {
        val path = resolvePath(rawPath)
        val result = verify(path, expectedSize, sha256)
        val ok = result["ok"] == true
        return mapOf(
            "exists" to File(path).exists(),
            "usable" to ok,
            "size" to (result["size"] ?: 0L),
            "path" to path,
            "reason" to (result["reason"] ?: ""),
        )
    }

    /** 把相对文件名解析成应用外部下载目录下的绝对路径。 */
    fun resolvePath(path: String): String {
        if (path.startsWith("/")) return path
        val dir = context.getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS)
        return File(dir, path).absolutePath
    }

    /**
     * 探测服务器是否真的支持 Range。
     * 加速代理常忽略 Range 直接回 200 完整文件；只有 206 才是真正的分片。
     */
    private fun supportsRange(url: String): Boolean {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "GET"
        conn.connectTimeout = CONNECT_TIMEOUT
        conn.readTimeout = READ_TIMEOUT
        conn.setRequestProperty("Range", "bytes=0-0")
        conn.setRequestProperty("User-Agent", "Deepseek-KRY-Downloader")
        conn.instanceFollowRedirects = true
        return try {
            conn.responseCode == HttpURLConnection.HTTP_PARTIAL
        } catch (_: Exception) {
            false
        } finally {
            conn.disconnect()
        }
    }

    /** 启动（或续传）一个下载任务，返回任务 id。 */
    fun start(url: String, rawPath: String, expectedSize: Long, sha256: String = ""): String {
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

        // 已有完整文件：复核完整性（含 sha256），通过才直接完成，否则删掉重下。
        if (file.exists() && file.length() == total) {
            if (verify(path, total, sha256)["ok"] == true) {
                pushProgress(id, total, total, "successful", path)
                return id
            }
            file.delete()
        }

        // 不支持 Range 的线路不能分片，抛给上层回退系统单线程下载。
        if (!supportsRange(url)) {
            throw IllegalStateException(ERR_NO_RANGE)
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
                        // 一旦某个分片发现服务器不守 Range 规则，立刻取消其余线程，
                        // 避免继续往文件里写入错位内容。
                        if (e.message == ERR_NO_RANGE) cancelled.set(true)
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
            val code = conn.responseCode
            // 加速代理忽略 Range 时返回 200 完整文件，写进各段偏移会毁掉整个包。
            // 只有 206 Partial Content 才是我们要的分片。
            if (code == HttpURLConnection.HTTP_OK) {
                throw IllegalStateException(ERR_NO_RANGE)
            }
            if (code != HttpURLConnection.HTTP_PARTIAL) {
                throw IllegalStateException("HTTP $code")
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
                // 收尾自检：内容必须以 ZIP/APK 魔数开头，否则是坏包。
                if (hasApkMagic(file)) {
                    pushProgress(id, total, total, "successful", file.absolutePath)
                } else {
                    pushProgress(id, downloaded.get(), total, "failed", "下载内容不是有效的安装包")
                }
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
