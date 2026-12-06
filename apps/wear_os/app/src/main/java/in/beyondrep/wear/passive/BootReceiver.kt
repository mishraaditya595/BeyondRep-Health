package `in`.beyondrep.wear.passive

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import `in`.beyondrep.wear.complication.MidnightWorker

/** After a reboot: registers passive data again and schedules the midnight refresh, both through WorkManager. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        PassiveRegistrationWorker.enqueue(context)
        MidnightWorker.schedule(context, replace = true)
    }
}
