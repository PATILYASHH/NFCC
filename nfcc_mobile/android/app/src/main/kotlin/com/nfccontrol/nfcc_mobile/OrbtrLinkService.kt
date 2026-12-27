package com.nfccontrol.nfcc_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Keeps ORBTR linked to your paired computers while the app is closed, like KDE Connect:
 * a quiet notification says so, and Flutter keeps running in [OrbtrEngine].
 *
 * Started only when a computer is paired and "Stay connected in the background" is on
 * (on by default). Starts again after a restart or an update.
 */
class OrbtrLinkService : Service() {
    companion object {
        private const val TAG = "ORBTR_Service"
        private const val CHANNEL_ID = "orbtr_link"
        private const val NOTIFICATION_ID = 1816
        private const val ACTION_STOP = "com.nfccontrol.action.STOP_LINK"
        private const val PREFS = "orbtr_background"
        private const val KEY_WANTED = "wanted"
        private const val KEY_ON = "on"

        @Volatile
        var running = false
            private set

        fun wanted(c: Context): Boolean = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_WANTED, true)

        fun setWanted(c: Context, on: Boolean) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_WANTED, on).apply()
            if (!on) stop(c)
        }

        /** True if it runs (or already ran). Android may refuse while ORBTR is in the background. */
        fun start(c: Context): Boolean {
            if (!wanted(c)) return false
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_ON, true).apply()
            if (running) return true
            return try {
                val i = Intent(c, OrbtrLinkService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) c.startForegroundService(i) else c.startService(i)
                true
            } catch (e: Exception) {
                Log.w(TAG, "start refused: ${e.message}")
                false
            }
        }

        fun stop(c: Context) {
            c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_ON, false).apply()
            if (!running) return
            runCatching { c.startService(Intent(c, OrbtrLinkService::class.java).setAction(ACTION_STOP)) }
        }

        /** After a restart or an update: back on if it was on. */
        fun resume(c: Context) {
            val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (p.getBoolean(KEY_ON, false) && p.getBoolean(KEY_WANTED, true)) start(c)
        }
    }

    override fun onCreate() {
        super.onCreate()
        try {
            val n = notification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION_ID, n)
            }
        } catch (e: Exception) {
            Log.w(TAG, "foreground refused: ${e.message}")
            stopSelf()
            return
        }
        running = true
        // The engine survives the screen; this keeps the process, and Dart in it, alive.
        OrbtrEngine.run(OrbtrEngine.get(this))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm?.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Connected devices", NotificationManager.IMPORTANCE_MIN).apply {
                    description = "Shown while ORBTR stays linked to your computers"
                    setShowBadge(false)
                }
            )
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        return b.setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("ORBTR is connected")
            .setContentText("Tags, PLANR and the clipboard can reach your paired devices")
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this, android.R.drawable.ic_menu_send), "Send clipboard", ClipboardShare.openIntent(this)).build())
            .setOngoing(true)
            .setShowWhen(false)
            .build()
    }
}

/** Puts the background link back after the phone restarts or ORBTR is updated. */
class OrbtrBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> OrbtrLinkService.resume(context)
        }
    }
}
