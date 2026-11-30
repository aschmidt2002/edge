package wtf.openstrap.openstrap_edge

import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Edge+: Deep Focus (lib/focus). Two things Dart cannot do on its own:
 *
 * - Do Not Disturb. Needs notification-policy access, which only the user
 *   grants (Settings > Do Not Disturb access); [OPEN_ACCESS] opens that page.
 *   Focus sets "alarms only", not "total silence": total silence also mutes
 *   media, which would stop the focus music. The filter the user had before is
 *   kept and put back on stop.
 * - App pinning (startLockTask). Without device-owner rights Android asks the
 *   user once and then holds the phone in this app until the session ends or
 *   the user unpins with the system gesture, which is the friction asked for.
 *
 * The end time is stored, and DND is lifted at that time by a main-looper
 * timer here, not only by Dart: a session must never leave the phone silent.
 * ponytail: if the process dies mid-session nothing runs at the end time; DND
 * is then lifted the next time the process starts ([register]). An
 * AutomaticZenRule with an end condition would cover that, at many times
 * the code.
 */
object FocusBridge {
    private const val CHANNEL = "edgeplus/focus"
    private const val PREFS = "edgeplus_focus"
    private const val KEY_UNTIL = "until"
    private const val KEY_FILTER = "filter_before"

    private val main = Handler(Looper.getMainLooper())
    private var endRunnable: Runnable? = null

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val until = prefs.getLong(KEY_UNTIL, 0L)
        if (until > 0L) {
            val left = until - System.currentTimeMillis()
            if (left <= 0L) restore(app) else armEnd(app, left)
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(
                        mapOf(
                            "dndAccess" to nm(app).isNotificationPolicyAccessGranted,
                            "until" to prefs.getLong(KEY_UNTIL, 0L),
                        )
                    )
                    "openDndAccess" -> result.success(
                        try {
                            app.startActivity(
                                Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            true
                        } catch (e: Exception) {
                            false
                        }
                    )
                    "start" -> {
                        val end = (call.argument<Number>("until") ?: 0).toLong()
                        val pin = call.argument<Boolean>("pin") != false
                        result.success(start(app, end, pin))
                    }
                    "stop" -> {
                        restore(app)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun nm(app: Context) =
        app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun start(app: Context, until: Long, pin: Boolean): Map<String, Boolean> {
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val nm = nm(app)
        var dnd = false
        if (nm.isNotificationPolicyAccessGranted) {
            // A second start (resumed session) must not overwrite the filter
            // the user had before the first one with our own.
            if (!prefs.contains(KEY_FILTER)) {
                prefs.edit().putInt(KEY_FILTER, nm.currentInterruptionFilter).apply()
            }
            try {
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
                dnd = true
            } catch (e: SecurityException) {
            }
        }
        prefs.edit().putLong(KEY_UNTIL, until).apply()
        armEnd(app, until - System.currentTimeMillis())
        var pinned = false
        if (pin) {
            val a = CompanionBridge.currentActivity
            if (a != null) {
                a.runOnUiThread {
                    try {
                        a.startLockTask()
                    } catch (e: Exception) {
                    }
                }
                pinned = true
            }
        }
        return mapOf("dnd" to dnd, "pinned" to pinned)
    }

    private fun armEnd(app: Context, inMs: Long) {
        endRunnable?.let { main.removeCallbacks(it) }
        val r = Runnable { restore(app) }
        endRunnable = r
        main.postDelayed(r, inMs.coerceAtLeast(0L))
    }

    private fun restore(app: Context) {
        endRunnable?.let { main.removeCallbacks(it) }
        endRunnable = null
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val nm = nm(app)
        if (prefs.contains(KEY_FILTER) && nm.isNotificationPolicyAccessGranted) {
            try {
                nm.setInterruptionFilter(
                    prefs.getInt(KEY_FILTER, NotificationManager.INTERRUPTION_FILTER_ALL)
                )
            } catch (e: SecurityException) {
            }
        }
        prefs.edit().remove(KEY_FILTER).remove(KEY_UNTIL).apply()
        val a = CompanionBridge.currentActivity ?: return
        a.runOnUiThread {
            val am = a.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            if (am.lockTaskModeState != ActivityManager.LOCK_TASK_MODE_NONE) {
                try {
                    a.stopLockTask()
                } catch (e: Exception) {
                }
            }
        }
    }
}
