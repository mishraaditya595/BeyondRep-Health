package `in`.beyondrep.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import `in`.beyondrep.app.widgets.SnapshotFileLock
import `in`.beyondrep.app.widgets.WidgetRefresher
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Home screen widget bridge (`beyondrep/widgets`, ADR-0024).
 *
 * `publish` writes the snapshot JSON string to `noBackupFilesDir/widgets/snapshot.json`, through a
 * temp file in the same directory and a rename, off the main thread; `clear` deletes both. No
 * method returns file content, and nothing is logged. `takeLaunchLink` returns and forgets the
 * `beyondrep://open/...` link that started the activity; later links are pushed to Dart as `link`.
 * The link goes to Dart as the raw string received, because Dart's allowlist matches raw text.
 */
class WidgetBridge(
    context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private companion object {
        const val CHANNEL = "beyondrep/widgets"
        const val SCHEME = "beyondrep"
        const val HOST = "open"
    }

    private val context = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val io: ExecutorService = Executors.newSingleThreadExecutor()
    private var launchLink: String? = null

    fun register() = channel.setMethodCallHandler(this)

    fun dispose() {
        channel.setMethodCallHandler(null)
        io.shutdown()
    }

    /** Remembers the link of the intent that started the activity. */
    fun offerLaunch(intent: Intent?) {
        launchLink = linkOf(intent)
    }

    /** Forwards the link of an intent delivered to the running activity. */
    fun offerRunning(intent: Intent?) {
        val link = linkOf(intent) ?: return
        channel.invokeMethod("link", link)
    }

    private fun linkOf(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val raw = intent.dataString ?: return null
        val uri = Uri.parse(raw)
        return if (uri.scheme == SCHEME && uri.host == HOST) raw else null
    }

    private val directory: File get() = File(context.noBackupFilesDir, "widgets")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "publish" -> {
                val json = call.arguments as? String
                if (json == null) {
                    result.error("failed", null, null)
                    return
                }
                runOffMain(result) {
                    synchronized(SnapshotFileLock) {
                        val dir = directory
                        dir.mkdirs()
                        val temp = File(dir, "snapshot.json.tmp")
                        FileOutputStream(temp).use { out ->
                            out.write(json.toByteArray(Charsets.UTF_8))
                            out.fd.sync()
                        }
                        if (!temp.renameTo(File(dir, "snapshot.json"))) {
                            temp.delete()
                            throw java.io.IOException()
                        }
                    }
                }
            }
            "clear" -> runOffMain(result) {
                synchronized(SnapshotFileLock) {
                    val dir = directory
                    for (name in listOf("snapshot.json.tmp", "snapshot.json")) {
                        val file = File(dir, name)
                        if (file.exists() && !file.delete()) throw java.io.IOException()
                    }
                }
            }
            "takeLaunchLink" -> {
                val link = launchLink
                launchLink = null
                result.success(link)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Runs [work] on the background thread; replies success or a code-only error on the main thread.
     * After a successful write or delete, every widget is refreshed (#83 PR 2).
     */
    private fun runOffMain(result: MethodChannel.Result, work: () -> Unit) {
        try {
            io.execute {
                val ok = try {
                    work()
                    true
                } catch (_: Exception) {
                    false
                }
                if (ok) {
                    // Re-render widgets from the new file; never changes the method result.
                    try {
                        WidgetRefresher.refresh(context)
                    } catch (_: Exception) {
                    }
                }
                main.post {
                    try {
                        if (ok) result.success(null) else result.error("failed", null, null)
                    } catch (_: IllegalStateException) {
                        // Flutter messenger was detached during teardown.
                    }
                }
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            result.error("failed", null, null)
        }
    }
}
