package com.ghostech.ghoschat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.PresetReverb
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val channelName = "ghost_chat/call_service"
    private val voiceFxChannelName = "ghost_chat/voice_fx"
    private val screenSecureChannelName = "ghost_chat/screen_secure"
    private var voiceEqualizer: Equalizer? = null
    private var voiceBassBoost: BassBoost? = null
    private var voiceReverb: PresetReverb? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
    }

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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, voiceFxChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setVoiceFx" -> {
                        val preset = call.argument<String>("preset") ?: "normal"
                        val applied = applyVoiceFxPreset(preset)
                        result.success(applied)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, screenSecureChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val enable = call.argument<Boolean>("enable") ?: false
                        runOnUiThread {
                            if (enable) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun applyVoiceFxPreset(preset: String): Boolean {
        return try {
            voiceEqualizer?.release()
            voiceBassBoost?.release()
            voiceReverb?.release()
            voiceEqualizer = null
            voiceBassBoost = null
            voiceReverb = null

            if (preset == "normal") return true

            val eq = Equalizer(0, 0).apply { enabled = true }
            voiceEqualizer = eq
            val bands = eq.numberOfBands.toInt()
            val range = eq.bandLevelRange
            val minLv = range[0]
            val maxLv = range[1]

            fun setBandNorm(bandIdx: Int, factor: Float) {
                if (bandIdx in 0 until bands) {
                    val lv = (minLv + (maxLv - minLv) * factor.coerceIn(0f, 1f)).toInt().toShort()
                    eq.setBandLevel(bandIdx.toShort(), lv)
                }
            }

            when (preset) {
                "deep", "anonymous" -> {
                    for (i in 0 until bands) setBandNorm(i, if (i == 0) 0.92f else if (i == 1) 0.72f else 0.18f)
                    voiceBassBoost = BassBoost(0, 0).apply {
                        if (strengthSupported) setStrength(850)
                        enabled = true
                    }
                }
                "chipmunk" -> {
                    for (i in 0 until bands) setBandNorm(i, if (i >= bands - 2) 0.95f else 0.15f)
                }
                "radio" -> {
                    for (i in 0 until bands) {
                        val mid = i == bands / 2
                        setBandNorm(i, if (mid) 0.90f else 0.10f)
                    }
                }
                "robot" -> {
                    for (i in 0 until bands) setBandNorm(i, if (i % 2 == 0) 0.85f else 0.25f)
                    voiceReverb = PresetReverb(0, 0).apply {
                        this.preset = PresetReverb.PRESET_SMALLROOM
                        enabled = true
                    }
                }
                "ghost" -> {
                    for (i in 0 until bands) setBandNorm(i, 0.55f)
                    voiceReverb = PresetReverb(0, 0).apply {
                        this.preset = PresetReverb.PRESET_LARGEHALL
                        enabled = true
                    }
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        try {
            voiceEqualizer?.release()
            voiceBassBoost?.release()
            voiceReverb?.release()
        } catch (_: Exception) {
        }
        super.onDestroy()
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
