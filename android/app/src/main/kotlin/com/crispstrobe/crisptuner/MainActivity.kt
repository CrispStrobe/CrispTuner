package com.crispstrobe.crisptuner

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val reader = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null
    private var pending: Map<String, Any>? = null
    private var pendingError = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.crispstrobe.crisptuner/score_documents"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                pending?.let(events::success)
                if (pendingError) events.error("score_read_failed", null, null)
                pending = null
                pendingError = false
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receive(intent)
    }

    override fun onDestroy() {
        reader.shutdownNow()
        super.onDestroy()
    }

    private fun receive(intent: Intent) {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
            }
            else -> null
        }
        if (uri == null || uri.scheme != "content") return
        reader.execute {
            val document = runCatching { read(uri) }.getOrNull()
            runOnUiThread {
                if (isDestroyed) return@runOnUiThread
                val listener = sink
                if (listener == null) {
                    pending = document
                    pendingError = document == null
                } else if (document == null) {
                    listener.error("score_read_failed", null, null)
                } else {
                    listener.success(document)
                }
            }
        }
    }

    private fun read(uri: Uri): Map<String, Any> {
        val name = contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        } ?: throw IOException("Missing score filename")
        val bytes = contentResolver.openInputStream(uri)?.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            val limit = 1024 * 1024
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                if (count > limit - output.size()) throw IOException("Score is too large")
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        } ?: throw IOException("Missing score data")
        return mapOf("name" to name, "bytes" to bytes)
    }
}
