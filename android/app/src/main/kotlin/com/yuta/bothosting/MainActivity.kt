package com.yuta.bothosting

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEEP_LINK_CHANNEL
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Cold start: the link that launched the app,
                    // if any. Dart asks once, before runApp, and
                    // queues it until the user is logged in.
                    "getInitialLink" -> result.success(deepLinkFrom(intent))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Warm start (launchMode is singleTop): hand the link to
        // Dart, which queues it the same way as a push tap.
        deepLinkFrom(intent)?.let { link ->
            deepLinkChannel?.invokeMethod("onLink", link)
        }
    }

    private fun deepLinkFrom(intent: Intent?): String? {
        val data = intent?.data ?: return null
        return if (data.scheme == "yutahost") data.toString() else null
    }

    private companion object {
        const val DEEP_LINK_CHANNEL = "yutahost/deep_links"
    }
}
