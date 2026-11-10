package com.example.oho

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.InputStream
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private var privacyEnabled = false
    private var privacyBackgrounded = false
    private var privacyFocused = false
    private var privacyNeedsCover = false
    private var privacyCover: View? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        privacyEnabled = getSharedPreferences("oho.app_privacy", MODE_PRIVATE)
            .getBoolean("enabled", false)
        super.onCreate(savedInstanceState)
        updatePrivacy()
    }

    private fun updatePrivacy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!privacyEnabled)
        } else if (privacyEnabled && (privacyBackgrounded || !privacyFocused || privacyNeedsCover)) {
            // Older Android has no recents-only flag. Protect snapshots while
            // unfocused, but continue to allow ordinary foreground screenshots.
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        if (privacyEnabled && privacyNeedsCover) {
            if (privacyCover == null) {
                val cover = View(this).apply {
                    setBackgroundColor(android.graphics.Color.BLACK)
                    isClickable = true
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
                }
                (window.decorView as ViewGroup).addView(cover, ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
                privacyCover = cover
            }
        } else {
            privacyCover?.let { (it.parent as? ViewGroup)?.removeView(it) }
            privacyCover = null
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        privacyFocused = hasFocus
        if (!hasFocus && privacyEnabled) privacyNeedsCover = true
        updatePrivacy()
    }

    override fun onPause() {
        privacyBackgrounded = true
        if (privacyEnabled) privacyNeedsCover = true
        updatePrivacy()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        privacyBackgrounded = false
        updatePrivacy()
    }

    private val executor = Executors.newSingleThreadExecutor()
    private var pendingPicker: MethodChannel.Result? = null
    private var pendingExport: MethodChannel.Result? = null
    private var exportDirectory: Uri? = null
    private val entries = mutableMapOf<String, Boolean>()
    private val streams = mutableMapOf<Int, InputStream>()
    private var nextToken = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oho/app_privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEnabled" -> result.success(privacyEnabled)
                    "setEnabled" -> {
                        val enabled = call.arguments as? Boolean
                        if (enabled == null) {
                            result.error("privacy", "Invalid privacy setting", null)
                        } else if (!getSharedPreferences("oho.app_privacy", MODE_PRIVATE)
                                .edit().putBoolean("enabled", enabled).commit()) {
                            result.error("privacy", "Unable to save privacy setting", null)
                        } else {
                            privacyEnabled = enabled
                            privacyNeedsCover = enabled && (privacyBackgrounded || !privacyFocused)
                            updatePrivacy()
                            result.success(null)
                        }
                    }
                    "reveal" -> {
                        // Flutter signals only after its safe frame is painted.
                        if (!privacyBackgrounded && privacyFocused) {
                            privacyNeedsCover = false
                            updatePrivacy()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oho/export_files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> {
                        if (pendingExport != null || pendingPicker != null || exportDirectory != null) {
                            result.error("busy", "文件选择器已打开", null)
                        } else {
                            pendingExport = result
                            try {
                                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                                }, 7342)
                            } catch (error: Exception) {
                                pendingExport = null
                                result.error("export", error.message, null)
                            }
                        }
                    }
                    "save" -> {
                        val directory = call.argument<String>("directory")
                        val path = call.argument<String>("path")
                        val tree = exportDirectory
                        if (tree == null || tree.toString() != directory || path == null) {
                            result.error("export", "无效的导出目录或文件", null)
                        } else {
                            executor.execute {
                                try {
                                    saveExport(tree, path)
                                    runOnUiThread { result.success(null) }
                                } catch (error: Exception) {
                                    runOnUiThread { result.error("export", error.message, null) }
                                }
                            }
                        }
                    }
                    "release" -> {
                        if (exportDirectory?.toString() == call.arguments) exportDirectory = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oho/import_directory")
            .setMethodCallHandler { call, result ->
                if (call.method == "pick") {
                    if (pendingPicker != null || pendingExport != null) {
                        result.error("busy", "目录选择器已打开", null)
                    } else {
                        pendingPicker = result
                        try {
                            startActivityForResult(
                                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                                }, 7341
                            )
                        } catch (error: Exception) {
                            pendingPicker = null
                            result.error("directory", error.message, null)
                        }
                    }
                    return@setMethodCallHandler
                }
                executor.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "list" -> listChildren(call.arguments as String)
                            "open" -> {
                                val path = call.arguments as String
                                check(entries[path] == false) { "未授权的图片或压缩包" }
                                val stream = contentResolver.openInputStream(Uri.parse(path))
                                    ?: error("无法读取文件")
                                val token = nextToken++
                                streams[token] = stream
                                token
                            }
                            "read" -> {
                                val stream = streams[(call.arguments as Number).toInt()]
                                    ?: error("文件已关闭")
                                val buffer = ByteArray(256 * 1024)
                                val count = stream.read(buffer)
                                if (count < 0) ByteArray(0) else buffer.copyOf(count)
                            }
                            "close" -> {
                                streams.remove((call.arguments as Number).toInt())?.close()
                                null
                            }
                            "release" -> {
                                releaseEntries()
                                null
                            }
                            else -> throw IllegalArgumentException("未知的目录操作")
                        }
                        runOnUiThread { result.success(value) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("directory", error.message, null) }
                    }
                }
            }
    }

    @Deprecated("Used by the document tree picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 7342) {
            val pending = pendingExport ?: return
            pendingExport = null
            val tree = data?.data
            if (resultCode != Activity.RESULT_OK || tree == null) {
                pending.success(null)
                return
            }
            exportDirectory = tree
            pending.success(tree.toString())
            return
        }
        if (requestCode != 7341) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingPicker ?: return
        pendingPicker = null
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return
        }
        executor.execute {
            try {
                releaseEntries()
                val document = DocumentsContract.buildDocumentUriUsingTree(
                    tree, DocumentsContract.getTreeDocumentId(tree)
                )
                val projection = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val name = contentResolver.query(document, projection, null, null, null)?.use {
                    check(it.moveToFirst()) { "无法读取所选目录" }
                    it.getString(0)
                } ?: error("无法读取所选目录")
                entries[document.toString()] = true
                runOnUiThread {
                    result.success(mapOf("path" to document.toString(), "name" to name, "directory" to true))
                }
            } catch (error: Exception) {
                runOnUiThread { result.error("directory", error.message, null) }
            }
        }
    }

    private fun saveExport(tree: Uri, path: String) {
        val source = java.io.File(path)
        check(source.isFile && source.canonicalPath.startsWith(cacheDir.canonicalPath + java.io.File.separator)) { "无效的导出文件" }
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val target = DocumentsContract.createDocument(contentResolver, parent, "application/zip", source.name)
            ?: error("无法创建导出文件")
        try {
            source.inputStream().use { input ->
                val output = contentResolver.openOutputStream(target) ?: error("无法写入导出文件")
                output.use { input.copyTo(it, 256 * 1024) }
            }
        } catch (error: Exception) {
            try {
                DocumentsContract.deleteDocument(contentResolver, target)
            } catch (cleanup: Exception) {
                error.addSuppressed(cleanup)
            }
            throw error
        }
    }

    private fun listChildren(path: String): List<Map<String, Any>> {
        check(entries[path] == true) { "未授权的目录" }
        val parent = Uri.parse(path)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            parent, DocumentsContract.getDocumentId(parent)
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE
        )
        val output = mutableListOf<Map<String, Any>>()
        val cursor = contentResolver.query(children, projection, null, null, null)
            ?: error("无法枚举目录")
        cursor.use {
            while (it.moveToNext()) {
                val uri = DocumentsContract.buildDocumentUriUsingTree(parent, it.getString(0)).toString()
                val directory = it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                entries[uri] = directory
                output.add(mapOf("path" to uri, "name" to it.getString(1), "directory" to directory))
            }
        }
        return output
    }

    private fun releaseEntries() {
        try {
            for (stream in streams.values) stream.close()
        } finally {
            streams.clear()
            entries.clear()
        }
    }

    override fun onDestroy() {
        pendingPicker?.error("directory", "目录选择已中断", null)
        pendingPicker = null
        pendingExport?.error("export", "导出选择已中断", null)
        pendingExport = null
        exportDirectory = null
        executor.execute { releaseEntries() }
        executor.shutdown()
        super.onDestroy()
    }
}
