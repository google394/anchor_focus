package com.example.anchor_focus

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent
import android.widget.Toast

class BlockService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val app = event?.packageName?.toString() ?: return
        val prefs = getSharedPreferences("anchor", MODE_PRIVATE)
        if (System.currentTimeMillis() < prefs.getLong("until", 0) &&
            prefs.getStringSet("apps", emptySet())!!.contains(app)) {
            performGlobalAction(GLOBAL_ACTION_HOME)
            Toast.makeText(this, "Blocked while you focus", Toast.LENGTH_SHORT).show()
        }
    }
    override fun onInterrupt() {}
}
