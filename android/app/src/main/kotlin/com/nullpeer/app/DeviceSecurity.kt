package com.nullpeer.app

import android.app.Activity
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class DeviceSecurity(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var pending: CancellationSignal? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "biometricsAvailable" -> result.success(biometricsAvailable())
            "authenticate" -> authenticate(
                call.argument<String>("title") ?: "",
                call.argument<String>("subtitle") ?: "",
                call.argument<String>("cancel") ?: "",
                result,
            )
            "secureScreen" -> {
                if (call.argument<Boolean>("enabled") == true) {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun biometricsAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        val features = activity.packageManager
        var hardware = features.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            hardware = hardware || features.hasSystemFeature(PackageManager.FEATURE_FACE) || features.hasSystemFeature(PackageManager.FEATURE_IRIS)
        }
        if (!hardware) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val manager = activity.getSystemService(BiometricManager::class.java) ?: return false
        val status = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            manager.canAuthenticate()
        }
        return status == BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun authenticate(title: String, subtitle: String, cancel: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success("unavailable")
            return
        }
        pending?.cancel()
        val signal = CancellationSignal()
        pending = signal
        var answered = false
        fun answer(value: String) {
            if (answered) return
            answered = true
            if (pending === signal) pending = null
            result.success(value)
        }
        val executor = activity.mainExecutor
        try {
            val builder = BiometricPrompt.Builder(activity)
                .setTitle(title)
                .setSubtitle(subtitle)
                .setNegativeButton(cancel, executor) { _, _ -> answer("canceled") }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            }
            builder.build().authenticate(
                signal,
                executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(authentication: BiometricPrompt.AuthenticationResult?) {
                        answer("ok")
                    }

                    override fun onAuthenticationError(code: Int, message: CharSequence?) {
                        answer(
                            when (code) {
                                BiometricPrompt.BIOMETRIC_ERROR_CANCELED, BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED -> "canceled"
                                BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE, BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS, BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT -> "unavailable"
                                else -> "failed"
                            },
                        )
                    }
                },
            )
        } catch (error: Exception) {
            answer("unavailable")
        }
    }
}
