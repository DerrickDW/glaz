package dev.monkeyglaz.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's battery, for Halo's clock of a press (phone_battery.dart):
 * on "glaz/battery", "level" answers the percent now, and "level" goes to
 * Dart with the new one each time the percent changes. Android sends
 * ACTION_BATTERY_CHANGED far more often than that (voltage, temperature),
 * so only a new percent is told.
 */
class PhoneBattery(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "glaz/battery")
    private var last: Int? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            val now = percent(intent) ?: return
            if (now == last) return
            last = now
            channel.invokeMethod("level", now)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "level" -> result.success(last ?: percent(sticky()))
                else -> result.notImplemented()
            }
        }
        last = percent(context.registerReceiver(receiver, FILTER))
    }

    fun close() {
        context.unregisterReceiver(receiver)
        channel.setMethodCallHandler(null)
    }

    private fun sticky(): Intent? = context.registerReceiver(null, FILTER)

    private fun percent(intent: Intent?): Int? {
        intent ?: return null
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) return null
        return (level * 100 + scale / 2) / scale
    }

    private companion object {
        val FILTER = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
    }
}
