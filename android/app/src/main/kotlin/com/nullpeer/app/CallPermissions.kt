package com.nullpeer.app

import android.app.AppOpsManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

object CallPermissions {
    private const val MIUI_LOCK_SCREEN = 10020

    private fun xiaomi(): Boolean {
        val maker = Build.MANUFACTURER.lowercase()
        return maker.contains("xiaomi") || maker.contains("redmi") || maker.contains("poco")
    }

    fun status(context: Context): Map<String, Boolean?> {
        val power = context.getSystemService(PowerManager::class.java)
        val battery = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || power?.isIgnoringBatteryOptimizations(context.packageName) != false
        val fullscreen = Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            context.getSystemService(NotificationManager::class.java)?.canUseFullScreenIntent() != false
        val result = mutableMapOf<String, Boolean?>("battery" to battery, "fullscreen" to fullscreen)
        if (xiaomi()) result["lockScreen"] = miuiLockScreen(context)
        return result
    }

    private fun miuiLockScreen(context: Context): Boolean? = try {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val check = AppOpsManager::class.java.getMethod(
            "checkOpNoThrow",
            Int::class.javaPrimitiveType,
            Int::class.javaPrimitiveType,
            String::class.java,
        )
        check.invoke(ops, MIUI_LOCK_SCREEN, context.applicationInfo.uid, context.packageName) as Int == AppOpsManager.MODE_ALLOWED
    } catch (error: Exception) {
        null
    }

    fun open(context: Context, which: String): Boolean {
        val pkg = context.packageName
        val attempts = mutableListOf<Intent>()
        when (which) {
            "battery" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                attempts.add(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$pkg")))
            }
            "fullscreen" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                attempts.add(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$pkg")))
            }
            "lockScreen" -> attempts.add(
                Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                    setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")
                    putExtra("extra_pkgname", pkg)
                },
            )
        }
        attempts.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg")))
        for (intent in attempts) {
            try {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (error: Exception) {
                continue
            }
        }
        return false
    }
}
