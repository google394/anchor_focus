package com.example.anchor_focus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.role.RoleManager
import android.app.Service
import android.content.Intent
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.content.pm.ServiceInfo
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Local-only app focus guard. It reads Android UsageEvents (foreground package names),
 * never screen contents, notifications, messages, or typed text.
 */
class BlockService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var cover: View? = null
    private var foregroundPackage = ""
    private var lastQueryTime = System.currentTimeMillis() - 2_000L
    private var deviceProtectedPackages: Set<String> = emptySet()

    private val ticker = object : Runnable {
        override fun run() {
            checkForegroundApp()
            handler.postDelayed(this, 1_000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        deviceProtectedPackages = resolveDeviceProtectedPackages()
        createNotificationChannel()
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            .setContentTitle("Anchor Focus is active")
            .setContentText("Your selected focus rules are running on this phone.")
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        handler.post(ticker)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        deviceProtectedPackages = resolveDeviceProtectedPackages()
        return START_STICKY
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Focus protection",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows when Anchor Focus app protection is active."
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun checkForegroundApp() {
        val now = System.currentTimeMillis()
        val power = getSystemService(POWER_SERVICE) as PowerManager
        if (!power.isInteractive) {
            hideBlockScreen()
            lastQueryTime = now - 2_000L
            return
        }

        try {
            val usageManager = getSystemService(USAGE_STATS_SERVICE) as android.app.usage.UsageStatsManager
            val events = usageManager.queryEvents(lastQueryTime, now)
            val event = android.app.usage.UsageEvents.Event()
            while (events.hasNextEvent()) {
                events.getNextEvent(event)
                val foregroundEvent = event.eventType == android.app.usage.UsageEvents.Event.MOVE_TO_FOREGROUND ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                        event.eventType == android.app.usage.UsageEvents.Event.ACTIVITY_RESUMED)
                if (foregroundEvent) {
                    foregroundPackage = event.packageName ?: foregroundPackage
                }
            }
            lastQueryTime = now - 2_000L

            val prefs = getSharedPreferences("block", MODE_PRIVATE)
            val sessionEnd = prefs.getLong("until", 0L)
            val savedBlockedApps = prefs.getStringSet("blocked", emptySet()) ?: emptySet()
            val savedLimits = prefs.getStringSet("limits", emptySet()) ?: emptySet()
            val hasActiveSessionRules = now < sessionEnd && savedBlockedApps.isNotEmpty()
            if (!hasActiveSessionRules && savedLimits.isEmpty()) {
                hideBlockScreen()
                stopSelf()
                return
            }

            val sessionActive = now < sessionEnd
            val blockedApps = savedBlockedApps
            val isProtected = foregroundPackage in deviceProtectedPackages
            var shouldBlock = !isProtected && sessionActive && foregroundPackage in blockedApps

            val limitEntry = savedLimits.firstOrNull { it.startsWith("$foregroundPackage=") }
            val limitMinutes = limitEntry?.substringAfter('=')?.toIntOrNull()

            if (!isProtected && limitMinutes != null && limitMinutes > 0 && foregroundPackage.isNotBlank()) {
                val date = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
                val dateKey = "used:$date:$foregroundPackage"
                val usedSeconds = prefs.getInt(dateKey, 0) + 1
                prefs.edit().putInt(dateKey, usedSeconds).apply()
                if (usedSeconds >= limitMinutes * 60) shouldBlock = true
            }

            if (shouldBlock) showBlockScreen() else hideBlockScreen()
        } catch (_: SecurityException) {
            // Permission can be revoked while the service is active; fail closed and stop covering apps.
            hideBlockScreen()
            stopSelf()
        } catch (_: Exception) {
            // A transient UsageStats failure must not leave a stale full-screen cover behind.
            hideBlockScreen()
        }
    }

    private fun resolveDeviceProtectedPackages(): Set<String> {
        val protected = mutableSetOf(
            packageName,
            "com.android.settings",
            "com.android.systemui",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.android.phone",
            "com.android.emergency",
            "com.google.android.dialer"
        )
        try {
            packageManager.resolveActivity(Intent(Settings.ACTION_SETTINGS), 0)
                ?.activityInfo?.packageName?.let { protected.add(it) }
            packageManager.resolveActivity(
                Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0
            )?.activityInfo?.packageName?.let { protected.add(it) }
            packageManager.resolveActivity(Intent(Intent.ACTION_DIAL), 0)
                ?.activityInfo?.packageName?.let { protected.add(it) }
        } catch (_: Exception) {
            // Keep the standard Android safety list if an intent resolver is unavailable.
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val roles = getSystemService(RoleManager::class.java)
                if (roles.isRoleAvailable(RoleManager.ROLE_DIALER)) {
                    protected.addAll(roles.getRoleHolders(RoleManager.ROLE_DIALER))
                }
            } catch (_: Exception) {
                // The ACTION_DIAL handler is already protected as a fallback.
            }
        }
        return protected
    }

    private fun showBlockScreen() {
        if (cover != null) return

        val background = GradientDrawable().apply {
            setColor(0xFF07151D.toInt())
            cornerRadius = 0f
        }
        val root = FrameLayout(this).apply {
            setBackground(background)
            isClickable = true
        }

        val card = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                setColor(0xFF12343B.toInt())
                cornerRadius = 36f
            }
            setPadding(34, 36, 34, 36)
        }
        val message = TextView(this).apply {
            text = "Pause.\nYou chose to focus.\n\nTap to return to your home screen."
            textSize = 21f
            gravity = Gravity.CENTER
            setTextColor(0xFFFFFFFF.toInt())
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            setLineSpacing(8f, 1f)
        }
        card.addView(message, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))
        root.addView(
            card,
            FrameLayout.LayoutParams(
                (resources.displayMetrics.widthPixels * 0.84f).toInt(),
                -2,
                Gravity.CENTER
            )
        )
        root.setOnClickListener {
            val home = Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_HOME)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(home)
        }

        @Suppress("DEPRECATION")
        val windowType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val params = WindowManager.LayoutParams(
            -1,
            -1,
            windowType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
        }

        try {
            (getSystemService(WINDOW_SERVICE) as WindowManager).addView(root, params)
            cover = root
        } catch (_: Exception) {
            // If Android rejects the overlay, leave the app usable rather than crashing.
            cover = null
        }
    }

    private fun hideBlockScreen() {
        val current = cover ?: return
        try {
            (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(current)
        } catch (_: Exception) {
            // The window may already have been removed by Android.
        } finally {
            cover = null
        }
    }

    override fun onDestroy() {
        handler.removeCallbacks(ticker)
        hideBlockScreen()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "anchor_focus_blocking"
        private const val NOTIFICATION_ID = 2301
    }
}
