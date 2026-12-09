package `in`.beyondrep.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/// Posts the rest timer notification when an exact alarm fires, even when the
/// activity is gone. Kind and title travel in the alarm's extras; no workout
/// values are ever included.
class RestAlertReceiver : BroadcastReceiver() {
    companion object {
        const val WARNING_CHANNEL_ID = "rest_timer_warning"
        const val END_CHANNEL_ID = "rest_timer_end"
        const val EXTRA_KIND = "kind"
        const val EXTRA_TITLE = "title"
        const val WARNING_ID = 7421
        const val END_ID = 7422
        private val warningPattern = longArrayOf(0, 300)
        private val endPattern = longArrayOf(0, 700)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                context, Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED) {
            return
        }
        val title = intent.getStringExtra(EXTRA_TITLE) ?: return
        val isWarning = intent.getStringExtra(EXTRA_KIND) == "warning"
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
            as NotificationManager
        val channelId = if (isWarning) WARNING_CHANNEL_ID else END_CHANNEL_ID
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // One channel per kind: the channel owns the vibration on Android 8+.
            val channel = NotificationChannel(
                channelId,
                if (isWarning) "Rest ending soon" else "Rest over",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                enableVibration(true)
                vibrationPattern = if (isWarning) warningPattern else endPattern
            }
            manager.createNotificationChannel(channel)
        }
        val open = PendingIntent.getActivity(
            context,
            if (isWarning) WARNING_ID else END_ID,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_stat_rest)
            .setContentTitle(title)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setContentIntent(open)
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            builder.setVibrate(if (isWarning) warningPattern else endPattern)
        }
        manager.notify(if (isWarning) WARNING_ID else END_ID, builder.build())
    }
}
