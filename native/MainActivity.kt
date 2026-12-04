package com.vpn.mytunnel

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Bundle
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val backend by lazy { GoBackend(applicationContext) }
    private val tunnel = object : Tunnel {
        override fun getName(): String = "mytunnel"
        override fun onStateChange(newState: Tunnel.State) {}
    }
    private var pendingConfig: String? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingImport: String? = null

    private fun handleIntent(i: Intent?) {
        if (i == null || i.action != Intent.ACTION_VIEW) return
        val uri = i.data ?: return
        try {
            contentResolver.openInputStream(uri)?.use { s ->
                val bytes = s.readBytes()
                if (bytes.size <= 2_000_000) pendingImport = String(bytes, Charsets.UTF_8)
            }
        } catch (e: Exception) {
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mytunnel/vpn")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "connect" -> {
                        val cfg = call.arguments as? String
                        if (cfg == null) {
                            result.error("ERR", "إعداد غير صالح", null)
                        } else {
                            val intent = VpnService.prepare(this)
                            if (intent != null) {
                                pendingConfig = cfg
                                pendingResult = result
                                startActivityForResult(intent, 100)
                            } else {
                                up(cfg, result)
                            }
                        }
                    }
                    "disconnect" -> thread {
                        try {
                            backend.setState(tunnel, Tunnel.State.DOWN, null)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERR", e.message ?: "فشل الفصل", null) }
                        }
                    }
                    "status" -> result.success(isUp())
                    "stats" -> {
                        val upNow = isUp()
                        var rx = 0L
                        var tx = 0L
                        if (upNow) {
                            try {
                                val s = backend.getStatistics(tunnel)
                                rx = s.totalRx()
                                tx = s.totalTx()
                            } catch (e: Exception) {
                            }
                        }
                        result.success(mapOf("up" to upNow, "rx" to rx, "tx" to tx))
                    }
                    "hwid" -> result.success(
                        android.provider.Settings.Secure.getString(
                            contentResolver, android.provider.Settings.Secure.ANDROID_ID
                        ) ?: ""
                    )
                    "isWifi" -> {
                        val cm = getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        var wifi = false
                        try {
                            if (android.os.Build.VERSION.SDK_INT >= 23) {
                                val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                                wifi = caps != null && caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)
                            } else {
                                @Suppress("DEPRECATION")
                                wifi = cm.activeNetworkInfo?.type == android.net.ConnectivityManager.TYPE_WIFI
                            }
                        } catch (e: Exception) {
                        }
                        result.success(wifi)
                    }
                    "isRooted" -> {
                        val paths = arrayOf(
                            "/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/su",
                            "/system/app/Superuser.apk", "/data/local/xbin/su", "/data/local/bin/su",
                            "/su/bin/su", "/system/sd/xbin/su", "/magisk/.core/bin/su"
                        )
                        result.success(paths.any { java.io.File(it).exists() })
                    }
                    "takeImport" -> {
                        val v = pendingImport
                        pendingImport = null
                        result.success(v)
                    }
                    "apkPath" -> result.success(applicationInfo.sourceDir)
                    else -> result.notImplemented()
                }
            }
    }

    private fun isUp(): Boolean = try {
        backend.getState(tunnel) == Tunnel.State.UP
    } catch (e: Exception) {
        false
    }

    private fun up(cfg: String, result: MethodChannel.Result) {
        thread {
            try {
                val config = Config.parse(ByteArrayInputStream(cfg.toByteArray()))
                backend.setState(tunnel, Tunnel.State.UP, config)
                runOnUiThread { result.success(true) }
            } catch (e: Exception) {
                runOnUiThread { result.error("ERR", "فشل الاتصال: " + (e.message ?: ""), null) }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 100) {
            val r = pendingResult
            val c = pendingConfig
            pendingResult = null
            pendingConfig = null
            if (r != null && c != null) {
                if (resultCode == Activity.RESULT_OK) up(c, r)
                else r.error("ERR", "تم رفض إذن VPN", null)
            }
        } else {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }
}
