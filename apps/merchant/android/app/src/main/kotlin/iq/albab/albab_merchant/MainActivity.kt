package iq.albab.albab_merchant

import android.media.AudioAttributes
import android.media.MediaPlayer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Channel "qwk/sound": the welcome tone of the opening animation
/// (res/raw/welcome.ogg), on the media volume.
class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qwk/sound")
            .setMethodCallHandler { call, result ->
                if (call.method == "welcome") playWelcome()
                result.success(null)
            }
    }

    /// Any failure only means no sound, never a crash.
    private fun playWelcome() {
        try {
            player?.release()
            val afd = resources.openRawResourceFd(R.raw.welcome) ?: return
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            mp.setOnPreparedListener { it.start() }
            mp.setOnCompletionListener {
                it.release()
                if (player === it) player = null
            }
            mp.setOnErrorListener { p, _, _ ->
                p.release()
                if (player === p) player = null
                true
            }
            player = mp
            mp.prepareAsync()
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
