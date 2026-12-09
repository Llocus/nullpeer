package com.nullpeer.app

import android.content.Context
import android.net.ConnectivityManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class NetworkChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "metered" -> {
                val manager = context.getSystemService(ConnectivityManager::class.java)
                result.success(manager?.isActiveNetworkMetered ?: false)
            }
            else -> result.notImplemented()
        }
    }
}
