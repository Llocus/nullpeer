package com.nullpeer.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class UpdaterChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "abi" -> result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "")
            "patchDirectory" -> result.success(PatchLoader.directory(context).absolutePath)
            "markHealthy" -> {
                PatchLoader.markHealthy(context)
                result.success(null)
            }
            "clearPatches" -> {
                PatchLoader.clear(context)
                result.success(null)
            }
            "canInstallPackages" -> result.success(
                Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls(),
            )
            "openInstallPermission" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                }
                result.success(null)
            }
            "canInstallSilently" -> result.success(AppInstaller.canInstallSilently(context))
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("INVALID_PATH", null, null)
                } else {
                    val main = Handler(Looper.getMainLooper())
                    Thread {
                        try {
                            AppInstaller.install(context, File(path))
                            main.post { result.success(null) }
                        } catch (error: Exception) {
                            main.post { result.error("INSTALL_FAILED", error.message, null) }
                        }
                    }.start()
                }
            }
            "restart" -> {
                result.success(null)
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                context.startActivity(launch)
                Runtime.getRuntime().exit(0)
            }
            else -> result.notImplemented()
        }
    }
}
