package com.nullpeer.app

import android.annotation.SuppressLint
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class BackgroundChannel(private val context: Context, private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                try {
                    BackgroundService.start(context)
                    result.success(true)
                } catch (error: Exception) {
                    result.success(false)
                }
            }
            "stop" -> {
                BackgroundService.stop(context)
                result.success(true)
            }
            "running" -> result.success(BackgroundService.running)
            "batteryExempt" -> {
                val power = context.getSystemService(PowerManager::class.java)
                result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || power?.isIgnoringBatteryOptimizations(context.packageName) == true)
            }
            "requestBatteryExemption" -> {
                result.success(requestExemption())
            }
            "fullScreenAllowed" -> {
                val manager = context.getSystemService(NotificationManager::class.java)
                result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE || manager?.canUseFullScreenIntent() == true)
            }
            "requestFullScreen" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:${context.packageName}"))
                    val host = activity()
                    try {
                        if (host != null) host.startActivity(intent) else context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (error: Exception) {
                        result.success(false)
                    }
                } else {
                    result.success(true)
                }
            }
            "openNotificationChannel" -> {
                try {
                    val intent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                        putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        putExtra(Settings.EXTRA_CHANNEL_ID, "nullpeer_background")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    val host = activity()
                    if (host != null) host.startActivity(intent) else context.startActivity(intent)
                    result.success(true)
                } catch (error: Exception) {
                    try {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        val host = activity()
                        if (host != null) host.startActivity(intent) else context.startActivity(intent)
                        result.success(true)
                    } catch (error2: Exception) {
                        result.success(false)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    @SuppressLint("BatteryLife")
    private fun requestExemption(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val host = activity()
        fun open(intent: Intent) = if (host != null) host.startActivity(intent) else context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        return try {
            open(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${context.packageName}")))
            true
        } catch (error: Exception) {
            try {
                open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (fallback: Exception) {
                false
            }
        }
    }
}
