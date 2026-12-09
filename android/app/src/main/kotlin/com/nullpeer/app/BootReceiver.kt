package com.nullpeer.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!BackgroundService.enabled(context)) return
        try {
            BackgroundService.start(context)
        } catch (error: Exception) {
            Log.w("NullPeerBackground", "boot start refused: ${error.message}")
        }
    }
}
