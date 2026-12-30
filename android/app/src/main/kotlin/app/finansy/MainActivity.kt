package app.finansy

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Модель телефона — имя по умолчанию в списке связанных.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finansy/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "model") result.success(Build.MODEL)
                else result.notImplemented()
            }
    }
}
