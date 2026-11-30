package com.ghostech.ghoschat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val channelName = "ghost_chat/call_service"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureMessageChannel()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val types = call.argument<Int>("types") ?: CallForegroundService.TYPE_MICROPHONE
                        val title = call.argument<String>("title") ?: "GHOST CHAT"
                        val text = call.argument<String>("text") ?: "Arama devam ediyor"
                        startCallService(types, title, text, result)
                    }
                    "stop" -> {
                        try {
                            stopService(Intent(this, CallForegroundService::class.java))
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "isRunning" -> result.success(CallForegroundService.isRunning)
                    "notify" -> {
                        val title = call.argument<String>("title") ?: "GHOST CHAT"
                        val body = call.argument<String>("body") ?: ""
                        showMessageNotification(title, body)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun showMessageNotification(title: String, body: String) {
        ensureMessageChannel()
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, "ghost_chat_messages")
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setAutoCancel(true)
            .build()
        manager.notify((System.currentTimeMillis() % Int.MAX_VALUE).toInt(), notification)
    }

    private fun ensureMessageChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            "ghost_chat_messages",
            "Mesajlar",
            NotificationManager.IMPORTANCE_HIGH
        )
        channel.description = "Yeni mesaj ve arama bildirimleri"
        manager.createNotificationChannel(channel)
    }

    private fun startCallService(
        types: Int,
        title: String,
        text: String,
        result: MethodChannel.Result
    ) {
        val handler = Handler(Looper.getMainLooper())
        var replied = false
        val reply: (Boolean) -> Unit = { ok ->
            handler.post {
                if (!replied) {
                    replied = true
                    result.success(ok)
                }
            }
        }

        CallForegroundService.onStarted = reply
        // Servis 4 sn içinde yanıt vermezse Flutter tarafını bekletme.
        handler.postDelayed({ reply(CallForegroundService.isRunning) }, 4000)

        try {
            val intent = Intent(this, CallForegroundService::class.java).apply {
                putExtra(CallForegroundService.EXTRA_TYPES, types)
                putExtra(CallForegroundService.EXTRA_TITLE, title)
                putExtra(CallForegroundService.EXTRA_TEXT, text)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (e: Exception) {
            CallForegroundService.onStarted = null
            reply(false)
        }
    }
}
