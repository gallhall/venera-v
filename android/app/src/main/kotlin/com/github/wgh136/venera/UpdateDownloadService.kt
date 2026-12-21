package com.github.wgh136.venera

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/** Keeps the Flutter transfer alive when switching apps. No network work is
 * repeated here. The normal media queue owns a separate notification. */
class UpdateDownloadService : Service() {
    companion object {
        private const val ID = 7341
        private const val CHANNEL = "app_updates"
        private var current: UpdateDownloadService? = null
        private var pending: Map<*, *>? = null

        fun update(context: Context, data: Map<*, *>?) {
            pending = data
            if (data == null) {
                current?.stopSelf()
                current = null
            } else {
                val active = current
                if (active != null) {
                    active.show(data)
                } else {
                    ContextCompat.startForegroundService(context, Intent(context, UpdateDownloadService::class.java))
                }
            }
        }
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        current = this
        val data = pending
        if (data == null) stopSelf() else show(data)
        return START_NOT_STICKY
    }

    private fun show(data: Map<*, *>) {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL, getString(R.string.download_channel), NotificationManager.IMPORTANCE_LOW
            ))
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val percent = data["percent"] as? Int ?: -1
        val notification = NotificationCompat.Builder(this, CHANNEL)
            .setContentTitle(data["title"] as? String)
            .setContentText(data["detail"] as? String)
            .setSmallIcon(R.drawable.ic_notification_download)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setProgress(100, percent.coerceIn(0, 100), percent < 0)
            .setContentIntent(PendingIntent.getActivity(this, ID, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            .build()
        try {
            startForeground(ID, notification)
        } catch (_: RuntimeException) {
            stopSelf()
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        pending = null
        stopSelf()
    }

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }
}
