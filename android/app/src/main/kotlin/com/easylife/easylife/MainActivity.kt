package com.easylife.easylife

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * FlutterFragmentActivity нужна библиотеке Health Connect (запрос разрешений).
 * Переключение иконки: в манифесте несколько activity-alias, включён ровно один.
 */
class MainActivity : FlutterFragmentActivity() {
    private val aliases = listOf("IconGuy", "IconShaker", "IconKettlebell", "IconElf", "IconSalad", "IconFirst")
    private val defaultAlias = "IconGuy" // включён в манифесте по умолчанию
    private val oldAliases = listOf("IconRing", "IconDumbbell", "IconBowl", "IconFire", "IconGauge", "IconClassic")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureLauncherEntry()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "easylife/icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "current" -> result.success(current())
                // «Назад» на главном экране: закрываем приложение полностью, в onDestroy сменится значок.
                "exit" -> {
                    result.success(null)
                    finishAndRemoveTask()
                }
                // Значок, который поставим при выходе из приложения (смена на открытом приложении его закрывает).
                "setPending" -> {
                    val name = call.argument<String>("name")
                    if (name != null && name in aliases) {
                        prefs().edit().putString("pending", name).apply()
                    }
                    result.success(null)
                }
                // Сменился ли значок с прошлого запуска (чтобы показать подсказку про рабочий стол).
                "takeChanged" -> {
                    val changed = prefs().getBoolean("changed", false)
                    prefs().edit().remove("changed").apply()
                    result.success(changed)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        // Пользователь сам вышел из приложения: теперь значок можно сменить.
        if (isFinishing) {
            val pending = prefs().getString("pending", null)
            if (pending != null && pending in aliases && pending != current()) {
                prefs().edit().remove("pending").putBoolean("changed", true).commit()
                try {
                    setIcon(pending)
                } catch (_: Exception) {
                    ensureLauncherEntry()
                }
            } else {
                prefs().edit().remove("pending").apply()
            }
        }
        super.onDestroy()
    }

    private fun prefs() = getSharedPreferences("easylife_icon", Context.MODE_PRIVATE)

    private fun cn(alias: String) = ComponentName(packageName, "$packageName.$alias")

    private fun state(alias: String): Int = try {
        packageManager.getComponentEnabledSetting(cn(alias))
    } catch (_: Exception) {
        PackageManager.COMPONENT_ENABLED_STATE_DISABLED
    }

    /** Включён ли значок: явно включённый, либо значок по умолчанию в исходном состоянии из манифеста. */
    private fun isOn(alias: String): Boolean = when (state(alias)) {
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> alias == defaultAlias
        else -> false
    }

    /** Явно включённый значок главнее значка по умолчанию. */
    private fun current(): String {
        aliases.firstOrNull { state(it) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED }?.let { return it }
        return defaultAlias
    }

    /** Страховка: если ни один значок не включён, приложение пропало бы из меню. Возвращаем значок по умолчанию. */
    private fun ensureLauncherEntry() {
        if (aliases.none { isOn(it) }) {
            packageManager.setComponentEnabledSetting(
                cn(defaultAlias),
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    private fun setIcon(name: String) {
        val pm = packageManager
        // 1. Включаем новый значок. Для значка по умолчанию возвращаем исходное состояние из манифеста.
        val on = if (name == defaultAlias) PackageManager.COMPONENT_ENABLED_STATE_DEFAULT else PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        pm.setComponentEnabledSetting(cn(name), on, PackageManager.DONT_KILL_APP)
        // 2. Выключаем остальные. Значки старого набора тоже, если они остались.
        for (a in aliases + oldAliases) {
            if (a == name) continue
            if (a in aliases && !isOn(a)) continue
            try {
                pm.setComponentEnabledSetting(cn(a), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
            } catch (_: Exception) {
            }
        }
    }
}
