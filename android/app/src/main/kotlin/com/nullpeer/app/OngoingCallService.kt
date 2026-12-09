package com.nullpeer.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat

class OngoingCallService : Service() {
    companion object {
        private const val CHANNEL_ID = "nullpeer_ongoing_call"
        private const val NOTIFICATION_ID = 7102
        private const val ACTION_STOP = "com.nullpeer.app.STOP_ONGOING_CALL"

        fun start(context: Context, name: String) {
            val intent = Intent(context, OngoingCallService::class.java).putExtra("name", name)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
            } catch (error: Exception) {
                Log.w("NullPeerCall", "ongoing call service refused: ${error.message}")
            }
        }

        fun stop(context: Context) {
            try {
                context.startService(Intent(context, OngoingCallService::class.java).setAction(ACTION_STOP))
            } catch (error: Exception) {
                context.stopService(Intent(context, OngoingCallService::class.java))
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            if (manager?.getNotificationChannel(CHANNEL_ID) == null) {
                manager?.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, getString(R.string.call_ongoing_channel), NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) },
                )
            }
        }
        val open = PendingIntent.getActivity(
            this,
            5,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(intent?.getStringExtra("name") ?: "NullPeer")
            .setContentText(getString(R.string.call_ongoing))
            .setOngoing(true)
            .setSilent(true)
            .setUsesChronometer(true)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setContentIntent(open)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (error: Exception) {
            Log.w("NullPeerCall", "ongoing call foreground refused: ${error.message}")
            stopSelf()
        }
        return START_NOT_STICKY
    }
}
