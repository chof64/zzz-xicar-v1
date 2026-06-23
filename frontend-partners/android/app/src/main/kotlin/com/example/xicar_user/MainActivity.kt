package com.xicardriver

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import android.util.Base64

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.xicardriver/signing"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getSigningCertHash") {
                try {
                    val hash = getSigningCertificateHash()
                    result.success(hash)
                } catch (e: Exception) {
                    result.error("ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun getSigningCertificateHash(): String {
        val packageName = applicationContext.packageName
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            info.signingInfo?.apkContentsSigners ?: throw Exception("No signing info found")
        } else {
            @Suppress("DEPRECATION")
            val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
            @Suppress("DEPRECATION")
            info.signatures ?: throw Exception("No signatures found")
        }
        val cert = signatures[0].toByteArray()
        val md = MessageDigest.getInstance("SHA-256")
        val hash = md.digest(cert)
        return Base64.encodeToString(hash, Base64.NO_WRAP)
    }
}
