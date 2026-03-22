package com.example.mi_atril

import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "mi_atril/incoming_share"
    private var channel: MethodChannel? = null
    private var pendingSharedFile: Map<String, String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        pendingSharedFile = pendingSharedFile ?: extractSharedFile(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
            when (call.method) {
                "getInitialSharedFile" -> {
                    result.success(pendingSharedFile)
                    pendingSharedFile = null
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        val payload = extractSharedFile(intent) ?: return
        if (channel == null) {
            pendingSharedFile = payload
            return
        }
        channel?.invokeMethod("sharedFileReceived", payload)
    }

    private fun extractSharedFile(intent: Intent?): Map<String, String>? {
        if (intent == null) return null

        val uri = when (intent.action) {
            Intent.ACTION_SEND -> getSharedStreamUri(intent)
            Intent.ACTION_VIEW -> intent.data
            else -> null
        } ?: return null

        val cachedFile = copyUriToCache(uri) ?: return null
        return mapOf(
            "path" to cachedFile.absolutePath,
            "name" to cachedFile.name,
        )
    }

    private fun getSharedStreamUri(intent: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun copyUriToCache(uri: Uri): File? {
        return try {
            val inputStream = contentResolver.openInputStream(uri) ?: return null
            val fileName = resolveFileName(uri)
            val targetDir = File(cacheDir, "shared_scores").apply {
                if (!exists()) {
                    mkdirs()
                }
            }
            val targetFile = File(targetDir, "${System.currentTimeMillis()}_$fileName")

            inputStream.use { input ->
                targetFile.outputStream().use { output ->
                    input.copyTo(output)
                }
            }
            targetFile
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveFileName(uri: Uri): String {
        queryDisplayName(uri)?.let { return sanitizeFileName(it) }

        val lastPath = uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
        if (lastPath != null) return sanitizeFileName(lastPath)

        return "partitura_importada"
    }

    private fun queryDisplayName(uri: Uri): String? {
        val cursor: Cursor = contentResolver.query(uri, null, null, null, null) ?: return null
        cursor.use {
            val nameIndex = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (nameIndex >= 0 && it.moveToFirst()) {
                return it.getString(nameIndex)
            }
        }
        return null
    }

    private fun sanitizeFileName(value: String): String {
        return value.replace(Regex("[^a-zA-Z0-9._-]"), "_")
    }
}
