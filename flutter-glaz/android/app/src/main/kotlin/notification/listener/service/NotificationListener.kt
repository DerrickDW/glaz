package notification.listener.service

import android.app.Activity
import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import dev.monkeyglaz.app.GlazEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * In-process notification listener for forwarding phone notifications to
 * Halo / Frame over BLE.
 *
 * Keeps the original package/class name (`notification.listener.service.NotificationListener`)
 * so existing Android Notification Access grants remain valid across updates.
 * Delivers notifications directly to [GlazEngine] on the main looper while
 * holding a short [PowerManager.PARTIAL_WAKE_LOCK], avoiding Android's
 * background broadcast deferral and Binder bitmap limits in deep Doze.
 */
class NotificationListener : NotificationListenerService() {
    companion object {
        private const val TAG = "GlazNotify"
        private const val CHANNEL = "glaz/notifications"
        private const val REQUEST_CODE = 1199
        private const val WAKE_MS = 3_000L

        private val main = Handler(Looper.getMainLooper())

        @Volatile
        private var channel: MethodChannel? = null
        private var pendingResult: MethodChannel.Result? = null
        private var appContext: Context? = null

        fun attach(app: Context, messenger: BinaryMessenger) {
            appContext = app.applicationContext
            val c = MethodChannel(messenger, CHANNEL)
            c.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isGranted" -> result.success(isGranted(app))
                    "requestPermission" -> {
                        if (isGranted(app)) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        val act = GlazEngine.activity
                        if (act != null) {
                            pendingResult?.success(false)
                            pendingResult = result
                            try {
                                @Suppress("DEPRECATION")
                                act.startActivityForResult(intent, REQUEST_CODE)
                            } catch (e: Exception) {
                                Log.w(TAG, "cannot open notification settings: $e")
                                pendingResult = null
                                result.success(false)
                            }
                        } else {
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            try {
                                app.startActivity(intent)
                            } catch (e: Exception) {
                                Log.w(TAG, "cannot open notification settings: $e")
                            }
                            result.success(isGranted(app))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
            channel = c
        }

        fun detach() {
            pendingResult?.success(false)
            pendingResult = null
            channel?.setMethodCallHandler(null)
            channel = null
        }

        fun onActivityResult(requestCode: Int): Boolean {
            if (requestCode != REQUEST_CODE) return false
            val res = pendingResult ?: return true
            pendingResult = null
            val ctx = appContext
            res.success(ctx != null && isGranted(ctx))
            return true
        }

        fun isGranted(context: Context): Boolean {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val pkg = context.packageName
            return flat.split(':').any { entry ->
                val cn = ComponentName.unflattenFromString(entry)
                cn != null && cn.packageName == pkg
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onListenerConnected() {
        super.onListenerConnected()
        Log.i(TAG, "connected")
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        Log.w(TAG, "disconnected; requesting rebind")
        try {
            requestRebind(ComponentName(this, NotificationListener::class.java))
        } catch (e: Exception) {
            Log.w(TAG, "requestRebind failed: $e")
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName) return
        val n = sbn.notification ?: return
        if ((n.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = n.extras ?: return
        val title = firstNonBlank(
            extras.getCharSequence(Notification.EXTRA_TITLE),
            extras.getCharSequence(Notification.EXTRA_TITLE_BIG),
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
        ).take(200)
        val text = firstNonBlank(
            extras.getCharSequence(Notification.EXTRA_TEXT),
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
            lastLine(extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)),
            extras.getCharSequence(Notification.EXTRA_SUB_TEXT),
        ).take(600)
        if (title.isEmpty() && text.isEmpty()) return

        if (channel == null) return

        // Keep the CPU awake briefly so Dart + BluetoothGatt complete the
        // BLE write even when the phone is folded in deep Doze.
        acquireBriefWakeLock()
        val payload = mapOf(
            "pkg" to pkg,
            "title" to title,
            "text" to text,
        )
        main.post {
            channel?.invokeMethod("posted", payload)
        }
    }

    private fun acquireBriefWakeLock() {
        try {
            val wl = wakeLock ?: (getSystemService(Context.POWER_SERVICE) as? PowerManager)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "monkey-glaz:notify")
                ?.apply { setReferenceCounted(false) }
                ?.also { wakeLock = it }
            wl?.acquire(WAKE_MS)
        } catch (e: Exception) {
            Log.w(TAG, "wakelock failed: $e")
        }
    }

    private fun firstNonBlank(vararg values: CharSequence?): String {
        for (v in values) {
            val s = v?.toString()?.trim()
            if (!s.isNullOrEmpty()) return s
        }
        return ""
    }

    private fun lastLine(lines: Array<CharSequence>?): CharSequence? {
        if (lines == null) return null
        for (i in lines.indices.reversed()) {
            if (lines[i].isNotBlank()) return lines[i]
        }
        return null
    }
}
