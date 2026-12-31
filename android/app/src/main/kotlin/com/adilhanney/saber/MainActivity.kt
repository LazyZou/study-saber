package com.adilhanney.saber

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.Intent.FLAG_ACTIVITY_NEW_TASK
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException

class MainActivity: FlutterActivity() {
    private companion object {
        const val STUDY_FILE_CHANNEL = "saber/study/file_picker"
        const val STUDY_DOCX_CHANNEL = "saber/study/docx_converter"
        const val STUDY_FILE_REQUEST_CODE = 0x5354
        const val DEFAULT_MAX_BYTES = 32L * 1024 * 1024
        const val TAG = "SaberStudyFile"
    }

    private class StudyFileTooLarge(val size: Long) : Exception()

    private var pendingStudyFileResult: MethodChannel.Result? = null
    private var pendingStudyFileMaxBytes: Long = DEFAULT_MAX_BYTES

    override fun onCreate(savedInstanceState: Bundle?) {
        if (intent.getIntExtra("org.chromium.chrome.extra.TASK_ID", -1) == this.taskId) {
            this.finish()
            intent.addFlags(FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        }
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)

        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.isAppearanceLightNavigationBars = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STUDY_FILE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickJson") {
                    val maxBytes = call.argument<Number>("maxBytes")?.toLong() ?: DEFAULT_MAX_BYTES
                    pickStudyJson(result, maxBytes)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STUDY_DOCX_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "convertToPdf") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("invalid_args", "缺少 DOCX 文件内容。", null)
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val pdf = LibreOfficeDocxConverter.convertToPdf(applicationContext, bytes)
                        runOnUiThread { result.success(pdf) }
                    } catch (e: Throwable) {
                        Log.w(TAG, "DOCX to PDF conversion failed", e)
                        runOnUiThread {
                            result.error(
                                "convert_failed",
                                e.message ?: "DOCX 转 PDF 失败。",
                                null
                            )
                        }
                    }
                }.start()
            }
    }

    private fun pickStudyJson(result: MethodChannel.Result, maxBytes: Long) {
        if (pendingStudyFileResult != null) {
            result.error(
                "already_active",
                "文件选择器正在使用中，请先完成或关闭当前选择窗口。",
                null
            )
            return
        }
        pendingStudyFileResult = result
        pendingStudyFileMaxBytes = maxBytes
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                // Use */* so JSON files whose provider reports text/plain,
                // application/octet-stream, or a vendor MIME type are still
                // selectable. The importer validates the actual content.
                type = "*/*"
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivityForResult(intent, STUDY_FILE_REQUEST_CODE)
        } catch (e: ActivityNotFoundException) {
            pendingStudyFileResult = null
            result.error("explorer_not_found", "未找到可用的系统文件选择器。", null)
        } catch (e: Exception) {
            pendingStudyFileResult = null
            result.error("picker_failed", e.message ?: "无法打开系统文件选择器。", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != STUDY_FILE_REQUEST_CODE) return
        val result = pendingStudyFileResult ?: return
        val maxBytes = pendingStudyFileMaxBytes
        pendingStudyFileResult = null
        pendingStudyFileMaxBytes = DEFAULT_MAX_BYTES
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            result.error("no_uri", "没有取得所选文件的信息。", null)
            return
        }
        Thread {
            try {
                val name = resolveStudyFileName(uri) ?: "study-import.json"
                val reportedSize = resolveStudyFileSize(uri)
                if (reportedSize != null && reportedSize > maxBytes) {
                    runOnUiThread { result.error("too_large", reportedSize.toString(), null) }
                    return@Thread
                }
                val bytes = readStudyFileBytes(uri, maxBytes)
                runOnUiThread {
                    result.success(mapOf("name" to name, "bytes" to bytes))
                }
            } catch (e: StudyFileTooLarge) {
                runOnUiThread { result.error("too_large", e.size.toString(), null) }
            } catch (e: SecurityException) {
                Log.w(TAG, "No permission to read picked document", e)
                runOnUiThread {
                    result.error("permission_denied", "系统没有授予读取此文件的权限。", null)
                }
            } catch (e: IOException) {
                Log.w(TAG, "Could not read picked document", e)
                runOnUiThread {
                    result.error("read_failed", e.message ?: "无法读取所选文件。", null)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Unexpected error reading picked document", e)
                runOnUiThread {
                    result.error("read_failed", e.message ?: "无法读取所选文件。", null)
                }
            }
        }.start()
    }

    private fun resolveStudyFileName(uri: Uri): String? {
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0 && !cursor.isNull(index)) {
                        val name = cursor.getString(index)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Could not query display name", e)
        }
        return uri.lastPathSegment
            ?.substringAfterLast('/')
            ?.substringAfterLast(':')
            ?.takeIf { it.isNotBlank() }
    }

    private fun resolveStudyFileSize(uri: Uri): Long? {
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.SIZE),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (index >= 0 && !cursor.isNull(index)) return cursor.getLong(index)
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Could not query file size", e)
        }
        return null
    }

    private fun readStudyFileBytes(uri: Uri, maxBytes: Long): ByteArray {
        val input = contentResolver.openInputStream(uri)
            ?: throw IOException("系统文件提供方没有返回可读取的数据流。")
        input.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                total += count
                if (total > maxBytes) throw StudyFileTooLarge(total)
                output.write(buffer, 0, count)
            }
            return output.toByteArray()
        }
    }

    override fun onDestroy() {
        pendingStudyFileResult?.error("picker_failed", "页面已关闭，文件选择被取消。", null)
        pendingStudyFileResult = null
        super.onDestroy()
    }
}
