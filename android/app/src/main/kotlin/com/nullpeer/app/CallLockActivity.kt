package com.nullpeer.app

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

class CallLockActivity : Activity() {
    companion object {
        private var shown: WeakReference<CallLockActivity>? = null

        fun intent(context: Context, key: String, name: String, subtitle: String, video: Boolean, photo: ByteArray?): Intent =
            Intent(context, CallLockActivity::class.java)
                .putExtra(IncomingCall.EXTRA_KEY, key)
                .putExtra("name", name)
                .putExtra("subtitle", subtitle)
                .putExtra("video", video)
                .putExtra("photo", photo)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)

        fun close() {
            shown?.get()?.finish()
            shown = null
        }
    }

    private fun dp(value: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value.toFloat(), resources.displayMetrics).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val key = intent.getStringExtra(IncomingCall.EXTRA_KEY) ?: ""
        if (key.isEmpty() || key != IncomingCall.current) {
            finish()
            return
        }
        shown = WeakReference(this)
        setContentView(layout(key))
    }

    override fun onDestroy() {
        if (shown?.get() === this) shown = null
        super.onDestroy()
    }

    private fun circleButton(color: Int, icon: Int, label: String, onClick: () -> Unit): LinearLayout {
        val button = ImageView(this).apply {
            setImageResource(icon)
            setColorFilter(Color.WHITE)
            setPadding(dp(20), dp(20), dp(20), dp(20))
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(color)
            }
            contentDescription = label
            setOnClickListener { onClick() }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            addView(button, LinearLayout.LayoutParams(dp(76), dp(76)))
            addView(
                TextView(this@CallLockActivity).apply {
                    text = label
                    setTextColor(Color.WHITE)
                    textSize = 14f
                    gravity = Gravity.CENTER
                    setPadding(0, dp(10), 0, 0)
                },
            )
        }
    }

    private fun layout(key: String): View {
        val name = intent.getStringExtra("name") ?: ""
        val photo = intent.getByteArrayExtra("photo")?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(Color.parseColor("#0D1117"))
            setPadding(dp(24), dp(96), dp(24), dp(72))
        }
        root.addView(
            TextView(this).apply {
                text = intent.getStringExtra("subtitle") ?: ""
                setTextColor(Color.parseColor("#B3FFFFFF"))
                textSize = 16f
                gravity = Gravity.CENTER
            },
        )
        val avatar = if (photo != null) {
            ImageView(this).apply {
                setImageBitmap(photo)
                scaleType = ImageView.ScaleType.CENTER_CROP
                clipToOutline = true
                outlineProvider = object : ViewOutlineProvider() {
                    override fun getOutline(view: View, outline: Outline) = outline.setOval(0, 0, view.width, view.height)
                }
            }
        } else {
            TextView(this).apply {
                text = name.trim().firstOrNull()?.uppercase() ?: "?"
                setTextColor(Color.WHITE)
                textSize = 48f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#00A3B8"))
                }
            }
        }
        root.addView(avatar, LinearLayout.LayoutParams(dp(128), dp(128)).apply { topMargin = dp(40) })
        root.addView(
            TextView(this).apply {
                text = name
                setTextColor(Color.WHITE)
                textSize = 28f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                setPadding(0, dp(24), 0, 0)
            },
        )
        root.addView(View(this), LinearLayout.LayoutParams(0, 0, 1f))
        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        buttons.addView(
            circleButton(Color.parseColor("#E53935"), android.R.drawable.ic_menu_close_clear_cancel, getString(R.string.call_decline)) {
                IncomingCall.act(this, "decline", key)
                finish()
            },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        buttons.addView(
            circleButton(Color.parseColor("#00C853"), android.R.drawable.ic_menu_call, getString(R.string.call_answer)) {
                IncomingCall.act(this, "accept", key)
                val keyguard = getSystemService(KeyguardManager::class.java)
                if (keyguard?.isKeyguardLocked == false) {
                    startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                }
                finish()
            },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
        )
        root.addView(buttons, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        return root
    }
}
