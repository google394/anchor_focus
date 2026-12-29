package com.example.anchor_focus

import android.app.AppOpsManager
import android.app.role.RoleManager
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
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    private fun protectedPackages(): Set<String> {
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
            // Keep the standard Android safety list if a resolver is unavailable.
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val roles = getSystemService(RoleManager::class.java)
                if (roles.isRoleAvailable(RoleManager.ROLE_DIALER)) {
                    protected.addAll(roles.getRoleHolders(RoleManager.ROLE_DIALER))
                }
            } catch (_: Exception) {
                // The resolved ACTION_DIAL app remains protected as a fallback.
            }
        }
        return protected
    }

    @Suppress("DEPRECATION")
    private fun hasUsageAccess(): Boolean {
        val ops = getSystemService(APP_OPS_SERVICE) as AppOpsManager
        return ops.checkOpNoThrow(
            AppOpsManager.OPSTR_GET_USAGE_STATS,
            Process.myUid(),
            packageName
        ) == AppOpsManager.MODE_ALLOWED
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anchor")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apps" -> {
                        try {
                            val launcherIntent = Intent(Intent.ACTION_MAIN)
                                .addCategory(Intent.CATEGORY_LAUNCHER)
                            val safePackages = protectedPackages()
                            val installedApps = packageManager.queryIntentActivities(launcherIntent, 0)
                                .filter { it.activityInfo.packageName !in safePackages }
                                .map {
                                    mapOf(
                                        "id" to it.activityInfo.packageName,
                                        "name" to it.loadLabel(packageManager).toString()
                                    )
                                }
                                .distinctBy { it["id"] }
                                .sortedBy { it["name"]?.lowercase() ?: "" }
                            result.success(installedApps)
                        } catch (error: Exception) {
                            result.error("APP_LIST_FAILED", "Could not read launchable apps", error.message)
                        }
                    }

                    "allowed" -> result.success(hasUsageAccess() && Settings.canDrawOverlays(this))

                    "grant" -> {
                        val intent = if (!hasUsageAccess()) {
                            Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                        } else {
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                        }
                        try {
                            startActivity(intent)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("SETTINGS_UNAVAILABLE", "Could not open permission settings", error.message)
                        }
                    }

                    "update" -> {
                        val until = call.argument<Number>("until")?.toLong() ?: 0L
                        val protected = protectedPackages()
                        val blocked = (call.argument<List<String>>("blocked")?.toSet() ?: emptySet()) - protected
                        val limits = (call.argument<Map<String, Int>>("limits") ?: emptyMap())
                            .filterKeys { it !in protected }

                        getSharedPreferences("block", MODE_PRIVATE).edit()
                            .putLong("until", until)
                            .putStringSet("blocked", blocked)
                            .putStringSet("limits", limits.map { "${it.key}=${it.value}" }.toSet())
                            .apply()

                        val serviceIntent = Intent(this, BlockService::class.java)
                        val hasRules = (until > System.currentTimeMillis() && blocked.isNotEmpty()) || limits.isNotEmpty()
                        if (hasRules && hasUsageAccess() && Settings.canDrawOverlays(this)) {
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    startForegroundService(serviceIntent)
                                } else {
                                    startService(serviceIntent)
                                }
                            } catch (error: Exception) {
                                result.error("BLOCKER_START_FAILED", "Android did not allow the blocker service to start", error.message)
                                return@setMethodCallHandler
                            }
                        } else {
                            stopService(serviceIntent)
                        }
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
