package iq.albab.albab_courier

import android.content.Context
import android.content.Intent
import android.media.AudioManager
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
                } catch (e: Exception) {
                    result.error("device", e.message, null)
                }
            }
    }

    override fun onDestroy() {
        tones?.release()
        tones = null
        super.onDestroy()
    }
}
