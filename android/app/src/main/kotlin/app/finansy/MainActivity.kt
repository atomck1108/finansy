package app.finansy

import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Модель телефона — имя по умолчанию в списке связанных.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finansy/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "model") result.success(Build.MODEL)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finansy/bank")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "access" -> result.success(hasAccess())
                    "chosen" -> result.success(BankListener.apps(this).toList())
                    "choose" -> {
                        BankListener.setApps(this, call.arguments<List<String>>()!!.toSet())
                        result.success(null)
                    }
                    "installed" -> thread {
                        val list = installed()
                        runOnUiThread { result.success(list) }
                    }
                    "openAccess" -> { openAccess(); result.success(null) }
                    "openAppInfo" -> { openAppInfo(); result.success(null) }
                    "openNotifications" -> { openNotifications(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
    }

    private val listener get() = ComponentName(this, BankListener::class.java)

    private fun hasAccess() =
        Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            .orEmpty().split(":")
            .any { ComponentName.unflattenFromString(it) == listener }

    /** Приложения с иконкой на рабочем столе: пакет → название. */
    private fun installed(): Map<String, String> {
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        return packageManager.queryIntentActivities(launcher, 0)
            .filter { it.activityInfo.packageName != packageName }
            .associate { it.activityInfo.packageName to it.loadLabel(packageManager).toString() }
    }

    private fun openAccess() {
        if (Build.VERSION.SDK_INT >= 30) {
            val one = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                .putExtra(
                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                    listener.flattenToString()
                )
            try {
                return startActivity(one)
            } catch (_: Exception) {
                // Нет такого экрана: откроем общий список.
            }
        }
        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
    }

    /** Общие настройки уведомлений: там «Улучшенные уведомления». */
    private fun openNotifications() = try {
        startActivity(Intent("android.settings.NOTIFICATION_SETTINGS"))
    } catch (_: Exception) {
        startActivity(Intent(Settings.ACTION_SETTINGS))
    }

    private fun openAppInfo() = startActivity(
        Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null)
        )
    )
}
