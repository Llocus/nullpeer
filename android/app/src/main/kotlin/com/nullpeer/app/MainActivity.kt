package com.nullpeer.app

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = EngineHost.obtain(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        EngineHost.attach(this)
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null || !ShareReceiver.handle(this, intent)) forwardTap(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        if (ShareReceiver.handle(this, intent)) return
        forwardTap(intent)
    }

    private fun forwardTap(intent: Intent?) {
        if (intent?.action == IncomingCall.ACTION_ANSWER) {
            IncomingCall.act(this, "accept", intent.getStringExtra(IncomingCall.EXTRA_KEY) ?: "")
            return
        }
        if (intent?.action != "SELECT_NOTIFICATION") return
        val payload = intent.getStringExtra("payload") ?: return
        EngineHost.notificationTapped(payload)
    }

    @Deprecated("Activity results still arrive here for startActivityForResult")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (FolderAccess.onResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onResume() {
        super.onResume()
        EngineHost.attach(this)
    }

    override fun onDestroy() {
        if (isFinishing && !isChangingConfigurations) {
            EngineHost.notifyAppClosed()
        }
        EngineHost.detach(this)
        super.onDestroy()
    }
}
