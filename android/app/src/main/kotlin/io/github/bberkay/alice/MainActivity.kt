package io.github.bberkay.alice

import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

// Takes the books other apps hand over ("Open with"): each is copied to
// Alice's own cache, off the main thread, and its path passed to the Dart side
// (lib/app/incoming.dart), which adds it to the library.
//
// Also takes the setup code for syncing, which arrives as a "alice:" link that
// a camera app has read off the other device's screen, and says whether the
// connection in use may cost by the megabyte.
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    // The book the app was started for, until the Dart side asks for it.
    private var waiting: Uri? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        waiting = handedOver(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "alice/incoming").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        val uri = waiting
                        waiting = null
                        if (uri == null) result.success(null) else pass(uri) { what -> result.success(what) }
                    }
                    "metered" -> result.success(metered())
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val uri = handedOver(intent) ?: return
        pass(uri) { what -> if (what != null) channel?.invokeMethod("incoming", what) }
    }

    private fun handedOver(intent: Intent?): Uri? = if (intent?.action == Intent.ACTION_VIEW) intent.data else null

    // A setup code is passed on as it is, and not kept where it came in. A
    // book is copied first.
    private fun pass(uri: Uri, done: (String?) -> Unit) {
        if (uri.scheme == "alice") {
            setIntent(Intent(this, MainActivity::class.java))
            done(uri.toString())
        } else {
            copy(uri, done)
        }
    }

    // Where it cannot be told, the connection is taken to be one that costs.
    private fun metered(): Boolean = try {
        (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered
    } catch (e: Exception) {
        true
    }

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
