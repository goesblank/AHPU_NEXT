package com.goesblank.ahpu_next

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import java.io.File
import java.io.FileOutputStream

/**
 * 外部 `.ahputheme` 皮肤包一键直装跳板页面（供 QQ / 微信 / 系统文件管理器调用）。
 *
 * 将外部临时 `content://` 或 `file://` 流安全复制（≤ 25 MB）至应用私有缓存目录后，
 * 通过内部显式 Intent 移交给 `MainActivity` 并立即关闭，避免暴露主活动导出面。
 */
class SkinImportActivity : Activity() {
    companion object {
        const val EXTRA_INCOMING_SKIN_PATH = "com.goesblank.ahpu_next.EXTRA_INCOMING_SKIN_PATH"
        private const val MAX_SKIN_BYTES = 25L * 1024L * 1024L
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri: Uri? = intent?.data
        if (uri != null) {
            val cached = copyUriToCache(uri)
            if (cached != null) {
                val launch = Intent(this, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP,
                    )
                    putExtra(EXTRA_INCOMING_SKIN_PATH, cached.absolutePath)
                }
                startActivity(launch)
            }
        }
        finish()
    }

    private fun copyUriToCache(uri: Uri): File? {
        return runCatching {
            val outFile = File(cacheDir, "incoming_skin.ahputheme")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_SKIN_BYTES) {
                            outFile.delete()
                            return null
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                    if (total <= 0L) {
                        outFile.delete()
                        return null
                    }
                }
            } ?: return null
            outFile
        }.getOrNull()
    }
}
