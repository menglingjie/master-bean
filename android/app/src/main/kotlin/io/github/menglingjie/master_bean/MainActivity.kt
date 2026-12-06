package io.github.menglingjie.master_bean

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Android 账本文件的 SAF 读写通道。
 *
 * 使用 ACTION_OPEN_DOCUMENT / ACTION_CREATE_DOCUMENT 直接拿到 content://
 * 文档并申请可持久化读写授权，保存时覆盖写回原文档。不能依赖 file_picker
 * 返回的 path：那是应用缓存里的副本，写它不会改动用户选中的文件。
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "io.github.menglingjie.master_bean/ledger_file"
        private const val OPEN_REQUEST = 7301
        private const val SAVE_REQUEST = 7302
        private const val MIME_ANY = "*/*"
        private const val MIME_TEXT = "text/plain"
        private const val DEFAULT_FILE_NAME = "main.bean"
    }

    private data class PendingRequest(
        val action: String,
        val result: MethodChannel.Result,
        val fileName: String? = null,
        val bytes: ByteArray? = null,
    )

    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var pending: PendingRequest? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        ).setMethodCallHandler { call, result -> handleCall(call, result) }
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> startOpen(result)
            "read" -> readExistingDocument(
                call.argument<String>("uri"),
                result,
            )
            "saveAs" -> startSaveAs(call, result)
            "write" -> writeDocument(
                call.argument<String>("uri"),
                call.argument<ByteArray>("bytes"),
                result,
            )
            else -> result.notImplemented()
        }
    }

    private fun startOpen(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "已有文件选择正在进行", null)
            return
        }
        val intent = documentIntent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = MIME_ANY
        }
        pending = PendingRequest("open", result)
        launch(intent, OPEN_REQUEST, result)
    }

    private fun startSaveAs(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "已有文件选择正在进行", null)
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null) {
            result.error("bad_args", "缺少要保存的内容", null)
            return
        }
        val fileName = call.argument<String>("fileName") ?: DEFAULT_FILE_NAME
        val intent = documentIntent(Intent.ACTION_CREATE_DOCUMENT).apply {
            type = MIME_TEXT
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        pending = PendingRequest("saveAs", result, fileName, bytes)
        launch(intent, SAVE_REQUEST, result)
    }

    private fun documentIntent(action: String): Intent {
        return Intent(action).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
        }
    }

    private fun launch(
        intent: Intent,
        requestCode: Int,
        result: MethodChannel.Result,
    ) {
        try {
            startActivityForResult(intent, requestCode)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("explorer_not_found", "未找到可处理文件选择的应用", e.message)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != OPEN_REQUEST && requestCode != SAVE_REQUEST) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val request = pending
        pending = null
        if (request == null) return

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            request.result.success(null)
            return
        }
        persistAccess(uri)

        when (request.action) {
            "open" -> readDocument(uri, request)
            else -> writeNewDocument(uri, request)
        }
    }

    private fun readDocument(uri: Uri, request: PendingRequest) {
        readExistingDocument(uri.toString(), request.result)
    }

    private fun readExistingDocument(
        uriString: String?,
        result: MethodChannel.Result,
    ) {
        if (uriString == null) {
            result.error("bad_args", "缺少 URI", null)
            return
        }
        val uri = Uri.parse(uriString)
        ioExecutor.execute {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IOException("无法读取所选文件")
                val name = displayName(uri) ?: uri.lastPathSegment ?: DEFAULT_FILE_NAME
                runOnUiThread {
                    result.success(
                        mapOf(
                            "uri" to uri.toString(),
                            "name" to name,
                            "bytes" to bytes,
                        ),
                    )
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("read_failed", e.message ?: "读取文件失败", null)
                }
            }
        }
    }

    private fun writeNewDocument(uri: Uri, request: PendingRequest) {
        val result = request.result
        val bytes = request.bytes ?: ByteArray(0)
        ioExecutor.execute {
            try {
                writeBytes(uri, bytes)
                val name = displayName(uri)
                    ?: request.fileName
                    ?: DEFAULT_FILE_NAME
                runOnUiThread {
                    result.success(
                        mapOf(
                            "uri" to uri.toString(),
                            "name" to name,
                        ),
                    )
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("write_failed", e.message ?: "写入文件失败", null)
                }
            }
        }
    }

    private fun writeDocument(
        uriString: String?,
        bytes: ByteArray?,
        result: MethodChannel.Result,
    ) {
        if (uriString == null || bytes == null) {
            result.error("bad_args", "缺少 URI 或内容", null)
            return
        }
        val uri = Uri.parse(uriString)
        ioExecutor.execute {
            try {
                writeBytes(uri, bytes)
                runOnUiThread { result.success(null) }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("write_failed", e.message ?: "写入文件失败", null)
                }
            }
        }
    }

    /** 覆盖原文档：先尝试截断写入，个别提供方不支持 "wt" 时再退回 "w"。 */
    private fun writeBytes(uri: Uri, bytes: ByteArray) {
        openOutputStream(uri).use { stream ->
            stream.write(bytes)
            stream.flush()
        }
    }

    private fun openOutputStream(uri: Uri): OutputStream {
        var lastError: Exception? = null
        for (mode in listOf("wt", "w")) {
            try {
                contentResolver.openOutputStream(uri, mode)?.let { return it }
            } catch (e: Exception) {
                lastError = e
            }
        }
        throw IOException("无法写入所选文件", lastError)
    }

    private fun persistAccess(uri: Uri) {
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
            // 部分提供方只给本次会话的临时授权；本次读写仍然有效。
        }
    }

    private fun displayName(uri: Uri): String? {
        return try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }
}
