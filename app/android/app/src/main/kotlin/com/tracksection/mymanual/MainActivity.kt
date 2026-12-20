package com.tracksection.mymanual

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val OPEN = "open"
        const val OPEN_DOWNLOADS = "downloads"
        const val OPEN_CHAT = "chat"
    }

    private var keepAlive: MethodChannel? = null
    private var aplWidget: MethodChannel? = null

    /** The APL widget tap that started the app; Dart asks once it runs. */
    private var aplOnStart: Map<String, Any?>? = null

    /** What an APL widget tap asks for: its widget, the APL (none: pick
     *  one), and whether to start finding or at which cell. */
    private fun aplRequest(intent: Intent?): Map<String, Any?>? {
        if (intent == null || !intent.hasExtra(AplWidget.EXTRA_WIDGET)) return null
        return mapOf(
            "widget" to intent.getIntExtra(AplWidget.EXTRA_WIDGET, 0),
            "apl" to intent.getStringExtra(AplWidget.EXTRA_APL),
            "find" to intent.getBooleanExtra(AplWidget.EXTRA_FIND, false),
            "cell" to intent.getStringExtra(AplWidget.EXTRA_CELL),
        )
    }

    /** What the keep-alive notification that started the app opens
     *  (downloads or Nyel AI); Dart asks once it runs. */
    private var openOnStart: String? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(OPEN)?.let { keepAlive?.invokeMethod("open", it) }
        aplRequest(intent)?.let { aplWidget?.invokeMethod("open", it) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        openOnStart = intent?.getStringExtra(OPEN)
        aplOnStart = aplRequest(intent)
        aplWidget = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mymanual/aplwidget")
        aplWidget!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> result.success(AplWidget.supported(this))
                "pin" -> result.success(AplWidget.pin(this, call.argument<String>("apl")!!))
                "publish" -> {
                    AplWidget.publish(this, call.argument<String>("apl")!!, call.argument<String>("data")!!, call.argument<ByteArray>("thumb"))
                    result.success(null)
                }
                "bound" -> result.success(AplWidget.bound(this))
                "bind" -> {
                    AplWidget.bind(this, call.argument<Int>("widget")!!, call.argument<String>("apl")!!)
                    result.success(null)
                }
                "retire" -> {
                    AplWidget.retire(this, call.argument<List<String>>("apl") ?: emptyList())
                    result.success(null)
                }
                // Back from a sheet opened by the widget: to the home screen.
                "toBack" -> result.success(moveTaskToBack(true))
                "takeOpen" -> {
                    result.success(aplOnStart)
                    aplOnStart = null
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mymanual/diagnostics").setMethodCallHandler { call, result ->
            when (call.method) {
                "exits" -> result.success(exits())
                "memory" -> result.success(memory())
                // Shown to admins next to the employee using this phone.
                "device" -> result.success(
                    "${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL}",
                )
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mymanual/downloads").setMethodCallHandler { call, result ->
            val name = call.argument<String>("name") ?: ""
            when (call.method) {
                "supported" -> result.success(PublicDownloads.supported)
                // MediaStore can take seconds on a full Download folder; off
                // the main thread so the screen keeps taking touches (ANR).
                "exists" -> inBackground(result) { PublicDownloads.exists(this, name) }
                "save" -> PublicDownloads.save(this, call.argument<String>("path")!!, name) { error ->
                    if (error == null) result.success(null) else result.error("save", error, null)
                }
                "open" -> inBackground(result) { PublicDownloads.open(this, name) }
                "free" -> result.success(android.os.StatFs(android.os.Environment.getExternalStorageDirectory().path).availableBytes)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mymanual/haptics").setMethodCallHandler { call, result ->
            when (call.method) {
                "error" -> {
                    buzzError()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        keepAlive = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mymanual/keepalive")
        keepAlive!!.setMethodCallHandler { call, result ->
            // Stop goes through the service too: it arrives after start, so the
            // service always reaches startForeground before it ends.
            val intent = Intent(this, KeepAliveService::class.java)
            when (call.method) {
                "start", "stop" -> {
                    intent.putExtra("text", call.argument<String>("text"))
                    intent.putExtra(OPEN, call.argument<String>("open"))
                    intent.putExtra("stop", call.method == "stop")
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
                    } catch (e: IllegalStateException) {
                        // Android refused a start from the background: a
                        // stop still ends the running service.
                        if (call.method == "stop") stopService(intent) else throw e
                    }
                    result.success(null)
                }
                // Another reason holds the running service: only its text
                // changes (a service start may be refused in the background).
                "text" -> {
                    KeepAliveService.update(this, call.argument<String>("text") ?: "", call.argument<String>("open"))
                    result.success(null)
                }
                "takeOpen" -> {
                    result.success(openOnStart)
                    openOnStart = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Two short buzzes for a wrong PIN. The vibrator itself, because
     *  Flutter's haptic feedback stays silent when the phone's touch
     *  vibration setting is off. */
    @Suppress("DEPRECATION")
    /** Runs [work] on a worker thread and answers [result] on the main one. */
    private fun <T> inBackground(result: MethodChannel.Result, work: () -> T) {
        val main = Handler(Looper.getMainLooper())
        Thread {
            val value = try {
                work()
            } catch (e: Exception) {
                main.post { result.error("failed", e.message, null) }
                return@Thread
            }
            main.post { result.success(value) }
        }.start()
    }

    private fun buzzError() {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (!vibrator.hasVibrator()) return
        val timings = longArrayOf(0, 70, 80, 90)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(timings, intArrayOf(0, 255, 0, 255), -1))
        } else {
            vibrator.vibrate(timings, -1)
        }
    }

    /** Why the app stopped the last few times (Android 11 and newer), so a
     *  force close can be told apart: out of memory, a crash, or not responding. */
    private fun exits(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        return am.getHistoricalProcessExitReasons(packageName, 0, 8).map {
            mapOf(
                "time" to it.timestamp,
                "reason" to reasonName(it.reason),
                "description" to it.description,
                "pssKb" to it.pss,
                "rssKb" to it.rss,
                "importance" to it.importance,
            )
        }
    }

    private fun memory(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val info = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        return mapOf(
            "totalMb" to info.totalMem / 1048576,
            "availMb" to info.availMem / 1048576,
            "lowMemory" to info.lowMemory,
            "memoryClassMb" to am.memoryClass,
        )
    }

    private fun reasonName(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_ANR -> "ANR"
        ApplicationExitInfo.REASON_CRASH -> "CRASH"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW_MEMORY"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE_USAGE"
        ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED"
        ApplicationExitInfo.REASON_EXIT_SELF -> "EXIT_SELF"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "USER_REQUESTED"
        ApplicationExitInfo.REASON_USER_STOPPED -> "USER_STOPPED"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "PERMISSION_CHANGE"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "DEPENDENCY_DIED"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INITIALIZATION_FAILURE"
        ApplicationExitInfo.REASON_OTHER -> "OTHER"
        else -> "UNKNOWN($reason)"
    }
}
