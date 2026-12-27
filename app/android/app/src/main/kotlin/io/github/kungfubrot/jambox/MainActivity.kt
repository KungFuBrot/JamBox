package io.github.kungfubrot.jambox

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** Sound, files and everything else for which the app needs the phone itself. */
class MainActivity : FlutterActivity() {
    private companion object {
        const val SAVE = 7
        const val LARGEST = 300L shl 20
        const val LONGEST = 20 * 60 // seconds
    }

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var sound: SoundOut? = null
    private var files: MethodChannel? = null

    /** A file another app has handed over, until lib/files/device_phone.dart asks for it. */
    private var shared: Map<String, String>? = null
    private var ready = false
    private var saving: Pair<ByteArray, MethodChannel.Result>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not again when Android only restores the app.
        if (savedInstanceState == null) receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val channel = MethodChannel(messenger, "jambox/sound")
        val out = SoundOut(applicationContext) { main.post { channel.invokeMethod("lost", null) } }
        sound = out
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(out.start())
                "stop" -> result.success(out.stop())
                "write" -> result.success(out.write(call.arguments as ByteArray))
                "where" -> result.success(out.where())
                "prepare" -> result.success(out.prepare(call.argument<Int>("id")!!, call.argument<Int>("channels")!!, call.argument<ByteArray>("data")!!))
                "fire" -> result.success(out.fire(call.argument<Int>("id")!!, call.argument<Double>("volume")!!.toFloat()))
                "awake" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        files = MethodChannel(messenger, "jambox/files").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "decode" -> decode(call, result)
                    "save" -> save(call, result)
                    "take" -> {
                        ready = true
                        result.success(shared)
                        shared = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        sound?.release()
        sound = null
        files = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }

    private fun decode(call: MethodCall, result: MethodChannel.Result) {
        val source = call.argument<String>("source")!!
        val target = File(cacheDir, "decoded.pcm")
        worker.execute {
            try {
                val about = AudioFile.decode(source, target, LONGEST)
                main.post { result.success(about + ("path" to target.path)) }
            } catch (e: Exception) {
                main.post { result.error("decode", e.message, null) }
            }
        }
    }

    /** Asks where to save a file. */
    private fun save(call: MethodCall, result: MethodChannel.Result) {
        saving?.second?.success(false)
        saving = call.argument<ByteArray>("data")!! to result
        val ask = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(call.argument<String>("type"))
            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(ask, SAVE)
        } catch (_: ActivityNotFoundException) {
            saving = null
            result.success(false)
        }
    }

    @Deprecated("Still the way for a plain Activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(requestCode, resultCode, data)
        }
        val (bytes, result) = saving ?: return
        saving = null
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) return result.success(false)
        worker.execute {
            val done = try {
                contentResolver.openOutputStream(target)?.use { it.write(bytes) } != null
            } catch (_: IOException) {
                false
            }
            main.post { result.success(done) }
        }
    }

    /** "Share" or "Open with" in another app. The file is copied, as the permission to read it ends soon. */
    private fun receive(intent: Intent?) {
        val uri = when (intent?.action) {
            Intent.ACTION_SEND -> if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
            Intent.ACTION_VIEW -> intent.data
            else -> null
        } ?: return
        // Only what other apps hand over, never files of this one.
        if (uri.scheme != "content" || uri.authority?.startsWith(packageName) == true) return
        worker.execute {
            try {
                val target = File(cacheDir, "shared").also { it.delete() }
                val input = contentResolver.openInputStream(uri) ?: return@execute
                val whole = input.use { from ->
                    target.outputStream().use { to ->
                        val buffer = ByteArray(1 shl 16)
                        var sum = 0L
                        while (sum <= LARGEST) {
                            val count = from.read(buffer)
                            if (count < 0) return@use true
                            to.write(buffer, 0, count)
                            sum += count
                        }
                        false
                    }
                }
                if (!whole) return@execute
                val file = mapOf("path" to target.path, "name" to nameOf(uri))
                main.post {
                    if (ready) files?.invokeMethod("shared", file) else shared = file
                }
            } catch (_: Exception) {
                // Gone or not readable: then there is nothing to open.
            }
        }
    }

    private fun nameOf(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) return it.getString(0)
        }
        return uri.lastPathSegment ?: "Song"
    }
}
