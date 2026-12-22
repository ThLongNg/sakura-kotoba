package com.local.sakura_kotoba_android

import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import kotlin.concurrent.thread

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "sakura_kotoba/native"
    private val ttsFallbackEndpoint = "https://sakura-kotoba.longnguyenthanh0710.workers.dev/api/tts?text="
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var mediaPlayer: MediaPlayer? = null
    private var pendingSharedText: String? = null
    private var methodChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this, this)
        handleShareIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleShareIntent(intent)
        pendingSharedText?.let { text ->
            methodChannel?.invokeMethod("sharedText", text)
            pendingSharedText = null
        }
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!shared.isNullOrEmpty()) {
                pendingSharedText = shared
            }
        }
    }

    private fun downloadAudioBytes(urlStr: String): ByteArray? {
        return try {
            val conn = URL(urlStr).openConnection() as HttpURLConnection
            conn.connectTimeout = 4500
            conn.readTimeout = 5000
            conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14)")
            if (conn.responseCode == 200) {
                conn.inputStream.use { it.readBytes() }
            } else null
        } catch (_: Exception) {
            null
        }
    }

    private fun playCloudJapaneseAudio(text: String, reading: String) {
        thread(start = true) {
            val cleanText = text.take(120)
            val cleanKana = reading.take(120)
            var audioBytes: ByteArray? = null
            var speed = 1.0f

            // 1. Try real studio native Japanese female voice (JapanesePod101) directly from phone
            if (cleanText.length <= 20) {
                val encKanji = URLEncoder.encode(cleanText, "UTF-8")
                val encKana = URLEncoder.encode(if (cleanKana.isNotEmpty()) cleanKana else cleanText, "UTF-8")
                val jpodUrl = "https://assets.languagepod101.com/dictionary/japanese/audiomp3.php?kanji=$encKanji&kana=$encKana"
                val bytes = downloadAudioBytes(jpodUrl)
                // 52288 bytes is JPod101's unavailable placeholder
                if (bytes != null && bytes.size > 800 && bytes.size != 52288) {
                    audioBytes = bytes
                    speed = 1.0f
                }
            }

            // 2. Fallback to Cloudflare /api/tts MP3 at crisp 1.18x speed
            if (audioBytes == null) {
                val encText = URLEncoder.encode(cleanText, "UTF-8")
                val bytes = downloadAudioBytes(ttsFallbackEndpoint + encText)
                if (bytes != null && bytes.size > 256) {
                    audioBytes = bytes
                    speed = 1.18f
                }
            }

            val finalBytes = audioBytes
            if (finalBytes == null) {
                runOnUiThread { fallbackLocalTts(cleanText) }
                return@thread
            }

            try {
                val tempFile = File(cacheDir, "sakura_tts_play.mp3")
                tempFile.writeBytes(finalBytes)
                runOnUiThread {
                    try {
                        mediaPlayer?.stop()
                        mediaPlayer?.release()
                        mediaPlayer = null

                        val mp = MediaPlayer()
                        mp.setAudioAttributes(
                            AudioAttributes.Builder()
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .build()
                        )
                        mp.setDataSource(tempFile.absolutePath)
                        mp.prepare()
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && speed != 1.0f) {
                            mp.playbackParams = mp.playbackParams.setSpeed(speed)
                        }
                        mp.setOnCompletionListener { player ->
                            player.release()
                            if (mediaPlayer === player) mediaPlayer = null
                        }
                        mp.start()
                        mediaPlayer = mp
                    } catch (_: Exception) {
                        fallbackLocalTts(cleanText)
                    }
                }
            } catch (_: Exception) {
                runOnUiThread { fallbackLocalTts(cleanText) }
            }
        }
    }

    private fun fallbackLocalTts(text: String) {
        if (ttsReady && text.isNotEmpty()) {
            tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "sakura_tts")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        this.methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getStoragePath" -> result.success(filesDir.absolutePath)
                "consumeSharedText" -> {
                    val txt = pendingSharedText
                    pendingSharedText = null
                    result.success(txt)
                }
                "speak" -> {
                    val text = call.argument<String>("text")?.trim() ?: ""
                    val reading = call.argument<String>("reading")?.trim() ?: ""
                    if (text.isNotEmpty()) playCloudJapaneseAudio(text, reading)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            tts?.language = Locale.JAPANESE
            tts?.setSpeechRate(1.0f)
            ttsReady = true
        }
    }

    override fun onDestroy() {
        mediaPlayer?.release()
        mediaPlayer = null
        tts?.stop()
        tts?.shutdown()
        super.onDestroy()
    }
}
