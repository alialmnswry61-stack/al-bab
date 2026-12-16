package iq.albab.albab_merchant

import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Channel "qwk/sound": the welcome tone of the opening animation
/// (res/raw/welcome.ogg), on the media volume.
class MainActivity : FlutterActivity() {
    private var player: SoundPool? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qwk/sound")
            .setMethodCallHandler { call, result ->
                if (call.method == "welcome") playWelcome()
                result.success(null)
            }
    }

    /// SoundPool (made for short sounds). Any failure only means no sound,
    /// never a crash.
    private fun playWelcome() {
        try {
            player?.release()
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val pool = SoundPool.Builder().setMaxStreams(1).setAudioAttributes(attrs).build()
            player = pool
            pool.setOnLoadCompleteListener { sp, id, status ->
                if (status == 0) sp.play(id, 1f, 1f, 1, 0, 1f)
            }
            pool.load(this, R.raw.welcome, 1)
        } catch (_: Throwable) {
            player = null
        }
    }

    override fun onDestroy() {
        player?.release()
        player = null
        super.onDestroy()
    }
}
