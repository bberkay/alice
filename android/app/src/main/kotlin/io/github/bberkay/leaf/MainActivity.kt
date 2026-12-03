package io.github.bberkay.leaf

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

// Takes the books other apps hand over ("Open with"): each is copied to
// Leaf's own cache, off the main thread, and its path passed to the Dart side
// (lib/app/incoming.dart), which adds it to the library.
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    // The book the app was started for, until the Dart side asks for it.
    private var waiting: Uri? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        waiting = bookIn(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "leaf/incoming").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "take") {
                    result.notImplemented()
                } else {
                    val uri = waiting
                    waiting = null
                    if (uri == null) result.success(null) else copy(uri) { path -> result.success(path) }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val uri = bookIn(intent) ?: return
        copy(uri) { path -> if (path != null) channel?.invokeMethod("incoming", path) }
    }

    private fun bookIn(intent: Intent?): Uri? = if (intent?.action == Intent.ACTION_VIEW) intent.data else null

    private fun copy(uri: Uri, done: (String?) -> Unit) {
        thread {
            val path = try {
                val folder = File(cacheDir, "incoming").apply { mkdirs() }
                val target = File(folder, nameOf(uri))
                contentResolver.openInputStream(uri)?.use { input ->
                    target.outputStream().use { output -> input.copyTo(output) }
                    target.absolutePath
                }
            } catch (e: Exception) {
                null
            }
            runOnUiThread { done(path) }
        }
    }

    // The file's own name, which is what a PDF is called in the library.
    private fun nameOf(uri: Uri): String {
        var name: String? = null
        if (uri.scheme == "content") {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst() && !cursor.isNull(0)) name = cursor.getString(0)
            }
        }
        return (name ?: uri.lastPathSegment ?: "book").replace('/', '_')
    }
}
