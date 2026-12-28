package com.example.anchor_focus

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "anchor/block")
            .setMethodCallHandler { call, result ->
                if (call.method == "settings") {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                } else {
                    getSharedPreferences("anchor", MODE_PRIVATE).edit()
                        .putStringSet("apps", call.argument<List<String>>("apps")!!.toSet())
                        .putLong("until", call.argument<Number>("until")!!.toLong())
                        .apply()
                }
                result.success(null)
            }
    }
}
