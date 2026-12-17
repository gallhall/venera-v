package com.github.wgh136.venera

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// Flutter tooling needs a concrete launcher. Keep the alias target enabled for deep links.
class LauncherDawn : MainActivity()

class LauncherIcons(context: Context) {
    private val preferences = context.getSharedPreferences("launcher", Context.MODE_PRIVATE)
    private val pm = context.packageManager
    private val aliases = listOf("Dawn", "Polar", "WovenDawn", "WovenPolar", "Classic").associate {
        it.lowercase() to if (it == "Dawn") ComponentName(context, LauncherDawn::class.java)
        else ComponentName(context.packageName, "${context.packageName}.Launcher$it")
    }
    private fun enabled(key: String): Boolean = when (pm.getComponentEnabledSetting(aliases.getValue(key))) {
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> key == "dawn"
        else -> pm.getComponentEnabledSetting(aliases.getValue(key)) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "venera/launcher_icon").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "current" -> result.success(preferences.getString("pending", null)
                        ?: aliases.keys.firstOrNull(::enabled) ?: "dawn")
                    "select" -> {
                        val key = call.arguments as String
                        require(aliases.containsKey(key))
                        preferences.edit().putString("pending", key).apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("launcher_icon", error.message, null)
            }
        }
    }

    // Disabling a visible launcher entry can finish its activity, even with
    // DONT_KILL_APP. Only switch once Android has hidden the window.
    fun applyPending() {
        val key = preferences.getString("pending", null) ?: return
        if (key !in aliases) {
            preferences.edit().remove("pending").apply()
            return
        }
        try {
            val changes = aliases.keys.filter { enabled(it) != (it == key) }
                .sortedByDescending { it == key }
            fun state(id: String) = if (id == key)
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            val flags = PackageManager.DONT_KILL_APP
            if (changes.isNotEmpty() && Build.VERSION.SDK_INT >= 33) {
                pm.setComponentEnabledSettings(changes.map {
                    PackageManager.ComponentEnabledSetting(aliases.getValue(it), state(it), flags)
                })
            } else {
                // Older Android versions require enabling the new entry first.
                val previous = changes.associateWith { pm.getComponentEnabledSetting(aliases.getValue(it)) }
                try {
                    changes.forEach { pm.setComponentEnabledSetting(aliases.getValue(it), state(it), flags) }
                } catch (error: Exception) {
                    changes.asReversed().forEach {
                        pm.setComponentEnabledSetting(aliases.getValue(it), previous.getValue(it), flags)
                    }
                    throw error
                }
            }
            preferences.edit().remove("pending").apply()
        } catch (error: Exception) {
            android.util.Log.w("LauncherIcons", "Icon switch failed, will retry on stop", error)
        }
    }
}
