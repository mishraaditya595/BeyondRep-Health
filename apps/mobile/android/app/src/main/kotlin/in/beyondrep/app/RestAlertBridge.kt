package `in`.beyondrep.app

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Exact alarms that post vibrating notifications so a locked phone buzzes 10 s
/// before rest ends and at the end (`lib/features/train/rest_alerts`). The
/// Dart controller cancels them when the app returns to the foreground.
class RestAlertBridge(
    private val context: Context,
    messenger: BinaryMessenger,
    private val requestPermission: (MethodChannel.Result) -> Unit,
) {
    companion object {
        const val CHANNEL = "beyondrep/rest_alerts"
        private const val WARNING_TITLE = "Rest ends in 10 s"
        private const val END_TITLE = "Rest over, next set"
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val alarms get() = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    fun register() {
        channel.setMethodCallHandler(::handle)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "schedule" -> {
                schedule(call.arguments as? List<*> ?: emptyList<Any>())
                result.success(null)
            }
            "cancelAll" -> {
                cancelAll()
                result.success(null)
            }
            "requestPermission" -> requestPermission(result)
            "exactAlarmsAllowed" -> result.success(canScheduleExact())
            "openExactAlarmSettings" -> {
                openExactAlarmSettings()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun canScheduleExact() =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()

    private fun pendingIntent(kind: String, flags: Int): PendingIntent? {
        val isWarning = kind == "warning"
        val intent = Intent(context, RestAlertReceiver::class.java)
            .putExtra(RestAlertReceiver.EXTRA_KIND, kind)
            .putExtra(RestAlertReceiver.EXTRA_TITLE, if (isWarning) WARNING_TITLE else END_TITLE)
        return PendingIntent.getBroadcast(
            context,
            if (isWarning) RestAlertReceiver.WARNING_ID else RestAlertReceiver.END_ID,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun cancelAll() {
        for (kind in listOf("warning", "end")) {
            pendingIntent(kind, PendingIntent.FLAG_UPDATE_CURRENT)?.let {
                alarms.cancel(it)
                it.cancel()
            }
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(RestAlertReceiver.WARNING_ID)
        manager.cancel(RestAlertReceiver.END_ID)
    }

    private fun schedule(alerts: List<*>) {
        cancelAll()
        val exact = canScheduleExact()
        for (alert in alerts) {
            val map = alert as? Map<*, *> ?: continue
            val kind = map["kind"] as? String ?: continue
            val atMs = (map["at_ms"] as? Number)?.toLong() ?: continue
            if (kind != "warning" && kind != "end") continue
            val pending = pendingIntent(kind, PendingIntent.FLAG_UPDATE_CURRENT) ?: continue
            try {
                if (exact) {
                    alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
                } else {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
                }
            } catch (_: SecurityException) {
                // Permission revoked between the check and the call; skip the buzz.
            }
        }
    }

    private fun openExactAlarmSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        try {
            context.startActivity(
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                    .setData(Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: ActivityNotFoundException) {
            // No settings screen on this device.
        }
    }
}
