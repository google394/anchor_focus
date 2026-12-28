package com.example.anchor_focus

import android.app.AppOpsManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1)
    }

    @Suppress("DEPRECATION")
    private fun hasUsage(): Boolean {
        val ops = getSystemService(APP_OPS_SERVICE) as AppOpsManager
        return ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName) == AppOpsManager.MODE_ALLOWED
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "anchor").setMethodCallHandler { call, result ->
            when (call.method) {
                "apps" -> {
                    val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                    result.success(packageManager.queryIntentActivities(i, 0)
                        .filter { it.activityInfo.packageName != packageName }
                        .map { mapOf("id" to it.activityInfo.packageName, "name" to it.loadLabel(packageManager).toString()) }
                        .distinctBy { it["id"] }.sortedBy { it["name"]!!.lowercase() })
                }
                "allowed" -> result.success(hasUsage() && Settings.canDrawOverlays(this))
                "grant" -> {
                    startActivity(if (!hasUsage()) Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        else Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "update" -> {
                    val until = call.argument<Number>("until")!!.toLong()
                    val blocked = call.argument<List<String>>("blocked")!!.toSet()
                    val limits = call.argument<Map<String, Int>>("limits")!!
                    getSharedPreferences("block", MODE_PRIVATE).edit().putLong("until", until)
                        .putStringSet("blocked", blocked)
                        .putStringSet("limits", limits.map { "${it.key}=${it.value}" }.toSet()).apply()
                    val s = Intent(this, BlockService::class.java)
                    val needed = (until > System.currentTimeMillis() && blocked.isNotEmpty()) || limits.isNotEmpty()
                    if (needed && hasUsage() && Settings.canDrawOverlays(this)) {
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(s) else startService(s)
                    } else stopService(s)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
