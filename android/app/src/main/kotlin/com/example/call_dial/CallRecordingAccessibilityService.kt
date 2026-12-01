package com.example.call_dial

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.text.TextUtils
import android.util.Log
import android.view.accessibility.AccessibilityEvent

/**
 * Lightweight AccessibilityService used strictly to unlock Android's built-in
 * AudioPolicy concurrent VOICE_RECOGNITION audio capture during active GSM calls
 * on Android 10-15 devices where the OS otherwise silences call recording.
 * It does NOT inspect or retrieve any screen or window content.
 */
class CallRecordingAccessibilityService : AccessibilityService() {
    companion object {
        private const val TAG = "CallRecAccessibility"

        @Volatile
        var instance: CallRecordingAccessibilityService? = null
            private set

        fun isEnabled(context: Context): Boolean {
            if (instance != null) return true
            return try {
                val expected = ComponentName(context, CallRecordingAccessibilityService::class.java)
                val enabledServices = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false
                val colonSplitter = TextUtils.SimpleStringSplitter(':')
                colonSplitter.setString(enabledServices)
                while (colonSplitter.hasNext()) {
                    val componentNameStr = colonSplitter.next()
                    val enabledComponent = ComponentName.unflattenFromString(componentNameStr)
                    if (enabledComponent != null && enabledComponent == expected) {
                        return true
                    }
                }
                false
            } catch (e: Exception) {
                Log.w(TAG, "Error checking accessibility status: ${e.message}")
                false
            }
        }

        fun openSettings(context: Context): Boolean {
            return try {
                val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                true
            } catch (e: Exception) {
                Log.e(TAG, "Failed to open accessibility settings", e)
                false
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.d(TAG, "CallRecordingAccessibilityService connected.")
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Deliberately no-op; no window content is read or stored.
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onUnbind(intent: Intent?): Boolean {
        if (instance == this) {
            instance = null
        }
        Log.d(TAG, "CallRecordingAccessibilityService unbound.")
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instance == this) {
            instance = null
        }
        super.onDestroy()
    }
}
