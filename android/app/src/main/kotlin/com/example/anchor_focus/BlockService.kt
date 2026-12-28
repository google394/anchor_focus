package com.example.anchor_focus

import android.app.*
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.*
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import java.time.LocalDate

class BlockService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var cover: View? = null
    private var current = ""
    private var last = System.currentTimeMillis() - 3600000

    private val tick = object : Runnable {
        override fun run() {
            check()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(i: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        val b = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("block", "Blocking", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, "block")
        } else Notification.Builder(this)
        startForeground(1, b.setContentTitle("Anchor Focus is on").setSmallIcon(android.R.drawable.ic_lock_idle_lock).build())
        handler.post(tick)
    }

    override fun onStartCommand(i: Intent?, f: Int, id: Int) = START_STICKY

    private fun check() {
        val now = System.currentTimeMillis()
        val events = (getSystemService(USAGE_STATS_SERVICE) as UsageStatsManager).queryEvents(last, now)
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            if (e.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND) current = e.packageName
        }
        last = now - 2000

        val p = getSharedPreferences("block", MODE_PRIVATE)
        var block = now < p.getLong("until", 0) && current in p.getStringSet("blocked", emptySet())!!
        val limit = p.getStringSet("limits", emptySet())!!
            .firstOrNull { it.startsWith("$current=") }?.substringAfter('=')?.toInt()
        if (limit != null && (getSystemService(POWER_SERVICE) as PowerManager).isInteractive) {
            val key = "used:${LocalDate.now()}:$current"
            val used = p.getInt(key, 0) + 1
            p.edit().putInt(key, used).apply()
            if (used > limit * 60) block = true
        }
        if (block) show() else hide()
    }

    private fun show() {
        if (cover != null) return
        val v = TextView(this).apply {
            text = "This app is blocked.\n\nTap to go home."
            textSize = 24f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setBackgroundColor(Color.rgb(18, 52, 59))
            setOnClickListener {
                startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
        }
        @Suppress("DEPRECATION")
        val type = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        (getSystemService(WINDOW_SERVICE) as WindowManager).addView(v, WindowManager.LayoutParams(
            -1, -1, type, WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.OPAQUE))
        cover = v
    }

    private fun hide() {
        cover?.let { (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it) }
        cover = null
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        hide()
        super.onDestroy()
    }
}
