package com.agrosmart.agrosmart_preview

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

// Only encrypted, size-limited envelopes cross this boundary. No paths,
// credentials, decrypted data, broad storage permissions or persisted URI grants.
internal class PortableDocuments(private val activity: Activity) {
    private val maxBytes = 2 * 1024 * 1024 + 52
    private val magic = byteArrayOf(65, 71, 82, 79, 80, 66, 1, 0)
    private val saveRequest = 9401
    private val openRequest = 9402
    private var pending: MethodChannel.Result? = null
    private var payload: ByteArray? = null
    private var reading = false

    private fun valid(bytes: ByteArray): Boolean = bytes.size in 53..maxBytes &&
        magic.indices.all { bytes[it] == magic[it] }

    fun handle(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        if (call.method != "save" && call.method != "pick") { result.notImplemented(); return }
        if (pending != null || reading) { result.error("busy", "Document operation pending", null); return }
        val save = call.method == "save"
        val bytes = call.arguments as? ByteArray
        if ((save && (bytes == null || !valid(bytes))) || (!save && call.arguments != null)) {
            result.error("invalid", "Invalid archive request", null); return
        }
        pending = result
        payload = if (save) bytes else null
        try {
            val intent = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (save) "application/octet-stream" else "*/*"
                putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                if (save) {
                    addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    putExtra(Intent.EXTRA_TITLE, "AgroSmart-${System.currentTimeMillis()}.agpb")
                }
            }
            activity.startActivityForResult(intent, if (save) saveRequest else openRequest)
        } catch (_: Exception) { finish(null, "picker_failed") }
    }

    private fun read(uri: Uri): ByteArray {
        val stream = activity.contentResolver.openInputStream(uri) ?: error("unavailable")
        return stream.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(32768)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (n == 0 || out.size() + n > maxBytes) error("invalid size")
                out.write(buffer, 0, n)
            }
            out.toByteArray().also { if (!valid(it)) error("invalid archive") }
        }
    }

    fun onResult(request: Int, code: Int, intent: Intent?): Boolean {
        if (request != saveRequest && request != openRequest) return false
        if (pending == null || reading) return true
        val uri = intent?.data
        if (code != Activity.RESULT_OK || uri == null) { finish(null, null); return true }
        if (uri.scheme != "content") { finish(null, "invalid_provider"); return true }
        val data = payload
        reading = true
        Thread {
            try {
                val value: Any = if (request == saveRequest) {
                    val bytes = data ?: error("missing payload")
                    val stream = activity.contentResolver.openOutputStream(uri, "w") ?: error("unavailable")
                    stream.use { it.write(bytes); it.flush() }
                    // Read back the complete file. A failed write/readback is not success.
                    if (!read(uri).contentEquals(bytes)) error("verification failed")
                    true
                } else read(uri)
                activity.runOnUiThread { finish(value, null) }
            } catch (_: Exception) { activity.runOnUiThread { finish(null, "document_failed") } }
        }.start()
        return true
    }

    private fun finish(value: Any?, error: String?) {
        val result = pending
        pending = null; payload = null; reading = false
        if (error == null) result?.success(value) else result?.error(error, "Archive document operation failed", null)
    }
    fun dispose() { finish(null, "activity_closed") }
}
