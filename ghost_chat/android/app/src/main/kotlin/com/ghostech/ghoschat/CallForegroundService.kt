package com.ghostech.ghoschat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Arama ve ekran paylaşımı sırasında çalışan ön plan servisi.
 *
 * - Android 11+ (API 30): uygulama arka plana geçtiğinde mikrofon/kamera
 *   erişiminin kesilmemesi için "microphone" / "camera" tipiyle çalışır.
 * - Android 10+ (API 29): ekran paylaşımı için "mediaProjection" tipi
 *   ZORUNLUDUR; aksi halde MediaProjection oluşturulurken SecurityException
 *   fırlatılır ve uygulama çöker.
 *
 * Tipler Flutter tarafından EXTRA_TYPES ile bit maskesi olarak gönderilir.
 */
class CallForegroundService : Service() {

    companion object {
        private const val TAG = "CallForegroundService"
        private const val CHANNEL_ID = "ghost_chat_call"
        private const val NOTIFICATION_ID = 4242

        const val EXTRA_TYPES = "types"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        const val TYPE_MICROPHONE = 1
        const val TYPE_CAMERA = 2
        const val TYPE_MEDIA_PROJECTION = 4

        /** Servis startForeground çağrısını tamamladığında tetiklenir (başarılı mı?). */
        @Volatile
        var onStarted: ((Boolean) -> Unit)? = null

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val types = intent?.getIntExtra(EXTRA_TYPES, TYPE_MICROPHONE) ?: TYPE_MICROPHONE
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "GHOST CHAT"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Arama devam ediyor"

        val ok = startForegroundSafely(buildNotification(title, text), types)
        isRunning = ok
        onStarted?.invoke(ok)
        onStarted = null
        if (!ok) stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    private fun startForegroundSafely(notification: Notification, types: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return try {
                startForeground(NOTIFICATION_ID, notification)
                true
            } catch (e: Exception) {
                Log.e(TAG, "startForeground failed", e)
                false
            }
        }

        val wantsProjection = types and TYPE_MEDIA_PROJECTION != 0
        val attempts = mutableListOf<Int>()
        attempts.add(toServiceTypes(types))
        if (types and TYPE_CAMERA != 0) {
            attempts.add(toServiceTypes(types and TYPE_CAMERA.inv()))
        }
        if (wantsProjection) attempts.add(toServiceTypes(TYPE_MEDIA_PROJECTION))
        if (!wantsProjection) attempts.add(toServiceTypes(TYPE_MICROPHONE))

        for (serviceTypes in attempts.distinct()) {
            if (serviceTypes == 0) continue
            if (wantsProjection &&
                serviceTypes and ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION == 0
            ) {
                continue
            }
            try {
                startForeground(NOTIFICATION_ID, notification, serviceTypes)
                return true
            } catch (e: Exception) {
                Log.w(TAG, "startForeground with types=$serviceTypes failed: ${e.message}")
            }
        }
        return false
    }

    private fun toServiceTypes(types: Int): Int {
        var result = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && types and TYPE_MEDIA_PROJECTION != 0) {
            result = result or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (types and TYPE_MICROPHONE != 0) {
                result = result or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (types and TYPE_CAMERA != 0) {
                result = result or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
            }
        }
        return result
    }

    private fun buildNotification(title: String, text: String): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Aramalar",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Devam eden sesli/görüntülü aramalar ve ekran paylaşımı"
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(this, 0, it, pendingFlags)
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_CALL)
            .apply { if (contentIntent != null) setContentIntent(contentIntent) }
            .build()
    }
}
