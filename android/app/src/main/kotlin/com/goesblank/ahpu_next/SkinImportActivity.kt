package com.goesblank.ahpu_next

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import java.io.File
import java.io.FileOutputStream

/**
 * 外部 `.ahputheme` 皮肤包一键直装跳板页面（供 QQ / 微信 / 系统文件管理器调用）。
 *
 * 同时兼容 `ACTION_VIEW` 与 `ACTION_SEND`（`intent.data` / `EXTRA_STREAM` / `clipData`），
 * 预检 ZIP 魔数并流式安全复制（≤ 25 MB）至应用私有缓存目录后移交给 `MainActivity`，
 * 失败时给出清晰中文 Toast 反馈，避免静默闪退。
 */
class SkinImportActivity : Activity() {
    companion object {
        const val EXTRA_INCOMING_SKIN_PATH = "com.goesblank.ahpu_next.EXTRA_INCOMING_SKIN_PATH"
        private const val MAX_SKIN_BYTES = 25L * 1024L * 1024L
        private const val CACHE_PREFIX = "incoming_skin_"
    }

    private sealed class CopyOutcome {
        data class Success(val file: File) : CopyOutcome()
        data class Failure(val message: String) : CopyOutcome()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri: Uri? = extractIncomingUri(intent)
        if (uri == null) {
            Toast.makeText(this, "未检测到可导入的皮肤包文件", Toast.LENGTH_SHORT).show()
            finish()
            return
        }

        when (val res = copyUriToCache(uri)) {
            is CopyOutcome.Success -> {
                val launch = Intent(this, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP,
                    )
                    putExtra(EXTRA_INCOMING_SKIN_PATH, res.file.absolutePath)
                }
                startActivity(launch)
            }
            is CopyOutcome.Failure -> {
                Toast.makeText(this, res.message, Toast.LENGTH_LONG).show()
            }
        }
        finish()
    }

    private fun extractIncomingUri(intent: Intent?): Uri? {
        if (intent == null) return null
        intent.data?.let { return it }
        if (Intent.ACTION_SEND == intent.action) {
            val streamUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (streamUri != null) return streamUri
        }
        val clip = intent.clipData
        if (clip != null && clip.itemCount > 0) {
            clip.getItemAt(0)?.uri?.let { return it }
        }
        return null
    }

    private fun pruneOldIncomingFiles() {
        runCatching {
            val existing = cacheDir.listFiles { f ->
                f.isFile && f.name.startsWith(CACHE_PREFIX) && f.name.endsWith(".ahputheme")
            } ?: return
            if (existing.size > 3) {
                existing.sortedByDescending { it.lastModified() }
                    .drop(3)
                    .forEach { runCatching { it.delete() } }
            }
        }
    }

    private fun copyUriToCache(uri: Uri): CopyOutcome {
        return try {
            pruneOldIncomingFiles()
            val outFile = File(cacheDir, "$CACHE_PREFIX${System.currentTimeMillis()}.ahputheme")
            val input = contentResolver.openInputStream(uri)
                ?: return CopyOutcome.Failure("无法读取该文件，请先保存到本地后再导入")

            input.use { stream ->
                val head = ByteArray(4)
                var headRead = 0
                while (headRead < 4) {
                    val r = stream.read(head, headRead, 4 - headRead)
                    if (r <= 0) break
                    headRead += r
                }
                val isZip = headRead == 4 &&
                    head[0] == 0x50.toByte() &&
                    head[1] == 0x4B.toByte() &&
                    head[2] == 0x03.toByte() &&
                    head[3] == 0x04.toByte()
                if (!isZip) {
                    return CopyOutcome.Failure("所选文件不是有效的 .ahputheme 皮肤包")
                }

                FileOutputStream(outFile).use { output ->
                    output.write(head, 0, headRead)
                    val buf = ByteArray(16 * 1024)
                    var total = headRead.toLong()
                    while (true) {
                        val read = stream.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_SKIN_BYTES) {
                            output.close()
                            outFile.delete()
                            return CopyOutcome.Failure("皮肤包体积超过 25 MB 安全上限")
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                }
            }
            CopyOutcome.Success(outFile)
        } catch (e: SecurityException) {
            CopyOutcome.Failure("来源应用未授予读取权限，请在软件内直接导入")
        } catch (e: Exception) {
            CopyOutcome.Failure("读取皮肤包失败：${e.message ?: "未知错误"}")
        }
    }
}
