package iq.albab.albab_courier

import android.content.Context
import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.pm.PackageManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.AudioAttributes
import android.media.AudioManager
import java.io.ByteArrayOutputStream
import android.media.MediaPlayer
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Small native helpers for the courier app (channel "albab/device"):
/// offer sounds on the alarm stream (heard even when the ringer is silent),
/// vibration, silent-mode check, and keeping the screen on while online.
class MainActivity : FlutterActivity() {
    private var tones: ToneGenerator? = null
    private var engine: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "albab/device")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "soundStatus" -> {
                            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            result.success(
                                mapOf(
                                    "ringerSilent" to (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL),
                                    "alarmVolume" to audio.getStreamVolume(AudioManager.STREAM_ALARM),
                                    "alarmMax" to audio.getStreamMaxVolume(AudioManager.STREAM_ALARM),
                                )
                            )
                        }
                        "openSoundSettings" -> {
                            startActivity(Intent(Settings.ACTION_SOUND_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            result.success(null)
                        }
                        "tone" -> {
                            // kind: "offer" (new order ring), "tick" (countdown),
                            // "urgent" (last seconds).
                            val kind = call.argument<String>("kind") ?: "tick"
                            val (tone, ms) = when (kind) {
                                "offer" -> Pair(ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD, 900)
                                "urgent" -> Pair(ToneGenerator.TONE_PROP_BEEP2, 250)
                                else -> Pair(ToneGenerator.TONE_PROP_BEEP, 150)
                            }
                            if (tones == null) tones = ToneGenerator(AudioManager.STREAM_ALARM, 100)
                            tones?.startTone(tone, ms)
                            result.success(null)
                        }
                        "engineSound" -> {
                            // Motorbike sound of the opening animation (res/raw/engine.ogg).
                            playEngine()
                            result.success(null)
                        }
                        "nv21ToJpeg" -> {
                            // A camera frame (NV21) to an upright JPEG; used for the
                            // live selfie when the camera can't take a still photo.
                            val bytes = call.argument<ByteArray>("bytes")!!
                            val w = call.argument<Int>("width")!!
                            val h = call.argument<Int>("height")!!
                            val rotation = call.argument<Int>("rotation") ?: 0
                            val raw = ByteArrayOutputStream()
                            YuvImage(bytes, ImageFormat.NV21, w, h, null)
                                .compressToJpeg(Rect(0, 0, w, h), 92, raw)
                            val bmp = BitmapFactory.decodeByteArray(raw.toByteArray(), 0, raw.size())
                            val upright = Bitmap.createBitmap(
                                bmp, 0, 0, bmp.width, bmp.height,
                                Matrix().apply { postRotate(rotation.toFloat()) }, true,
                            )
                            val out = ByteArrayOutputStream()
                            upright.compress(Bitmap.CompressFormat.JPEG, 92, out)
                            result.success(out.toByteArray())
                        }
                        "vibrate" -> {
                            val ms = (call.argument<Int>("ms") ?: 400).toLong()
                            val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                            if (Build.VERSION.SDK_INT >= 26) {
                                v.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
                            } else {
                                @Suppress("DEPRECATION") v.vibrate(ms)
                            }
                            result.success(null)
                        }
                        "notify" -> {
                            showNotification(
                                call.argument<Int>("id") ?: 1,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("body") ?: "",
                                call.argument<Boolean>("urgent") ?: false,
                            )
                            result.success(null)
                        }
                        "cancelNotifications" -> {
                            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).let {
                                it.cancel(1); it.cancel(2)
                            }
                            result.success(null)
                        }
                        "askNotificationPermission" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                            ) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                            }
                            result.success(null)
                        }
                        "navigate" -> {
                            val lat = call.argument<Double>("lat") ?: 0.0
                            val lng = call.argument<Double>("lng") ?: 0.0
                            result.success(navigate(call.argument<String>("app") ?: "google", lat, lng))
                        }
                        "keepScreenOn" -> {
                            val on = call.argument<Boolean>("on") ?: false
                            Handler(Looper.getMainLooper()).post {
                                if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("device", e.message, null)
                }
            }
    }

    /// Notification that opens the app when tapped. "urgent" = new order
    /// (own channel, so the courier can give it a louder sound).
    private fun showNotification(id: Int, title: String, body: String, urgent: Boolean) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = if (urgent) "albab_offers" else "albab_reminders"
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(channelId) == null) {
            val ch = NotificationChannel(
                channelId,
                if (urgent) "طلبات جديدة" else "تذكير بالعودة للتطبيق",
                NotificationManager.IMPORTANCE_HIGH,
            )
            ch.enableVibration(true)
            nm.createNotificationChannel(ch)
        }
        val open = PendingIntent.getActivity(
            this, id,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId)
        else @Suppress("DEPRECATION") Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
            .setDefaults(Notification.DEFAULT_ALL)
        b.setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(if (urgent) Notification.CATEGORY_CALL else Notification.CATEGORY_REMINDER)
        nm.notify(id, b.build())
    }

    /// Opens turn-by-turn directions in Waze, Darbuna or Google Maps. If the
    /// app is not installed, its Play Store page opens instead.
    private fun navigate(app: String, lat: Double, lng: Double): Boolean {
        val (pkg, uri) = when (app) {
            "waze" -> Pair("com.waze", "https://waze.com/ul?ll=$lat,$lng&navigate=yes")
            "darbuna" -> Pair("iq.darbuna.app", "geo:$lat,$lng?q=$lat,$lng")
            else -> Pair("com.google.android.apps.maps", "google.navigation:q=$lat,$lng")
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(uri)).setPackage(pkg).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return true
        } catch (_: ActivityNotFoundException) {
        }
        // Installed but does not take a location link: just open the app.
        packageManager.getLaunchIntentForPackage(pkg)?.let {
            startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return false
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        return false
    }

    /// Plays res/raw/engine.ogg on the media volume. The player is kept in a
    /// field (a player nobody holds can be garbage collected and fall
    /// silent), and any failure only means no sound, never a crash.
    private fun playEngine() {
        try {
            engine?.release()
            val afd = resources.openRawResourceFd(R.raw.engine) ?: return
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            player.setOnPreparedListener { it.start() }
            player.setOnCompletionListener {
                it.release()
                if (engine === it) engine = null
            }
            player.setOnErrorListener { mp, _, _ ->
                mp.release()
                if (engine === mp) engine = null
                true
            }
            engine = player
            player.prepareAsync()
        } catch (_: Throwable) {
            engine = null
        }
    }

    override fun onDestroy() {
        engine?.release()
        engine = null
        tones?.release()
        tones = null
        super.onDestroy()
    }
}
