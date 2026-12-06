package com.afetmesh.afet_mesh

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Dart tarafına küçük cihaz bilgileri veren kanal.
        // (Sadece bunun için ekstra paket eklemiyoruz.)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "afet_mesh/cihaz")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Android API seviyesi (ör. 31 = Android 12, 33 = Android 13)
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    // Uygulamaya özel dosya klasörü (takma adı burada saklıyoruz)
                    "dosyaKlasoru" -> result.success(filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }
    }
}
