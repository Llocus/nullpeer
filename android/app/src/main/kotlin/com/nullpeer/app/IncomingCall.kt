package com.nullpeer.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.graphics.drawable.IconCompat

object IncomingCall {
    const val ACTION_ANSWER = "com.nullpeer.app.ANSWER_CALL"
    const val ACTION_DECLINE = "com.nullpeer.app.DECLINE_CALL"
    const val EXTRA_KEY = "call_key"
    private const val CHANNEL_ID = "nullpeer_calls"
    private const val NOTIFICATION_ID = 7101
    private const val TIMEOUT = 60_000L

    private var wake: PowerManager.WakeLock? = null
    var current: String? = null
        private set

    private fun flags() = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

    private fun channel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val sound = Uri.parse("android.resource://${context.packageName}/raw/call_ringtone")
        val channel = NotificationChannel(CHANNEL_ID, context.getString(R.string.call_channel_name), NotificationManager.IMPORTANCE_HIGH).apply {
            description = context.getString(R.string.call_channel_description)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 1000, 1000)
            setSound(
                sound,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
        }
        manager.createNotificationChannel(channel)
    }

    @Suppress("DEPRECATION")
    private fun wakeScreen(context: Context) {
        val power = context.getSystemService(PowerManager::class.java) ?: return
        wake?.let { if (it.isHeld) it.release() }
        wake = power.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "nullpeer:incoming_call",
        ).apply { acquire(TIMEOUT) }
    }

    fun show(context: Context, key: String, name: String, subtitle: String, video: Boolean, photo: ByteArray?) {
        channel(context)
        current = key
        currentName = name
        val person = Person.Builder()
            .setName(name)
            .setImportant(true)
            .apply { photo?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }?.let { setIcon(IconCompat.createWithBitmap(it)) } }
            .build()
        val answer = PendingIntent.getActivity(
            context,
            1,
            Intent(context, MainActivity::class.java)
                .setAction(ACTION_ANSWER)
                .putExtra(EXTRA_KEY, key)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            flags(),
        )
        val open = PendingIntent.getActivity(
            context,
            3,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            flags(),
        )
        val decline = PendingIntent.getBroadcast(
            context,
            2,
            Intent(context, CallActionReceiver::class.java).setAction(ACTION_DECLINE).putExtra(EXTRA_KEY, key),
            flags(),
        )
        val fullScreen = PendingIntent.getActivity(context, 4, CallLockActivity.intent(context, key, name, subtitle, video, photo), flags())
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(name)
            .setContentText(subtitle)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(person, decline, answer))
            .addPerson(person)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(open)
            .setFullScreenIntent(fullScreen, true)
            .setOngoing(true)
            .setTimeoutAfter(TIMEOUT)
            .build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        val manager = context.getSystemService(NotificationManager::class.java)
        manager?.notify(NOTIFICATION_ID, notification)
        val fullScreenAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE || manager?.canUseFullScreenIntent() == true
        if (!fullScreenAllowed) wakeScreen(context)
    }

    fun cancel(context: Context) {
        current = null
        context.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        CallLockActivity.close()
        wake?.let { if (it.isHeld) it.release() }
        wake = null
    }

    private var currentName = ""

    fun act(context: Context, action: String, key: String) {
        if (key.isEmpty() || key != current) return
        val name = currentName
        cancel(context)
        if (action == "accept") OngoingCallService.start(context, name)
        EngineHost.callAction(action, key)
    }
}

class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != IncomingCall.ACTION_DECLINE) return
        IncomingCall.act(context, "decline", intent.getStringExtra(IncomingCall.EXTRA_KEY) ?: "")
    }
}
