package com.nullpeer.app

import android.app.Activity
import android.content.Context
import android.view.WindowManager
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

object EngineHost {
    const val ENGINE_ID = "nullpeer_engine"

    private var current: WeakReference<Activity>? = null
    private var security: DeviceSecurity? = null
    private var secureScreen = false
    private var notifications: MethodChannel? = null
    private var calls: MethodChannel? = null
    private var background: MethodChannel? = null

    fun obtain(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ENGINE_ID)?.let { return it }
        val application = context.applicationContext
        val arguments = listOfNotNull(PatchLoader.activeLibrary(application)?.let { "--aot-shared-library-name=$it" })
        val loader = FlutterInjector.instance().flutterLoader()
        if (!loader.initialized()) {
            loader.startInitialization(application)
            loader.ensureInitializationComplete(application, arguments.toTypedArray())
        }
        val engine = FlutterEngine(application, arguments.toTypedArray())
        register(engine, application)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        cache.put(ENGINE_ID, engine)
        return engine
    }

    fun callAction(action: String, key: String) {
        calls?.invokeMethod("action", mapOf("action" to action, "key" to key))
    }

    fun notificationTapped(payload: String) {
        notifications?.invokeMethod("tap", payload)
    }

    fun notifyAppClosed() {
        background?.invokeMethod("appClosed", null)
    }

    fun attach(activity: Activity) {
        current = WeakReference(activity)
        security = DeviceSecurity(activity)
        applySecure(activity)
    }

    fun detach(activity: Activity) {
        if (current?.get() !== activity) return
        current = null
        security = null
    }

    private fun applySecure(activity: Activity) {
        if (secureScreen) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun register(engine: FlutterEngine, application: Context) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "nullpeer/security").setMethodCallHandler { call, result ->
            if (call.method == "secureScreen") {
                secureScreen = call.argument<Boolean>("enabled") == true
                current?.get()?.let { applySecure(it) }
                result.success(null)
                return@setMethodCallHandler
            }
            val handler = security
            if (handler != null) {
                handler.onMethodCall(call, result)
            } else {
                when (call.method) {
                    "biometricsAvailable" -> result.success(false)
                    "authenticate" -> result.success("unavailable")
                    else -> result.notImplemented()
                }
            }
        }
        notifications = MethodChannel(messenger, "nullpeer/notifications")
        calls = MethodChannel(messenger, "nullpeer/calls").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" -> {
                        IncomingCall.show(
                            application,
                            call.argument<String>("key") ?: "",
                            call.argument<String>("name") ?: "",
                            call.argument<String>("subtitle") ?: "",
                            call.argument<Boolean>("video") ?: false,
                            call.argument<ByteArray>("photo"),
                        )
                        result.success(true)
                    }
                    "cancel" -> {
                        IncomingCall.cancel(application)
                        result.success(null)
                    }
                    "ongoing" -> {
                        OngoingCallService.start(application, call.argument<String>("name") ?: "")
                        result.success(null)
                    }
                    "ended" -> {
                        OngoingCallService.stop(application)
                        result.success(null)
                    }
                    "startScreenCapture" -> {
                        ScreenCaptureService.start(application)
                        result.success(true)
                    }
                    "stopScreenCapture" -> {
                        ScreenCaptureService.stop(application)
                        result.success(true)
                    }
                    "permissionStatus" -> result.success(CallPermissions.status(application))
                    "openPermission" -> result.success(CallPermissions.open(application, call.argument<String>("which") ?: ""))
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(messenger, "nullpeer/updater").setMethodCallHandler(UpdaterChannel(application))
        MethodChannel(messenger, "nullpeer/network").setMethodCallHandler(NetworkChannel(application))
        MethodChannel(messenger, "nullpeer/media").setMethodCallHandler(VideoProbe(application))
        MethodChannel(messenger, "nullpeer/gallery").setMethodCallHandler(GallerySaver(application) { current?.get() })
        FolderAccess.attach(application) { current?.get() }
        MethodChannel(messenger, "nullpeer/folders").setMethodCallHandler(FolderAccess)
        ShareReceiver.attach(MethodChannel(messenger, "nullpeer/share"))
        background = MethodChannel(messenger, "nullpeer/background").apply {
            setMethodCallHandler(BackgroundChannel(application) { current?.get() })
        }
    }
}
