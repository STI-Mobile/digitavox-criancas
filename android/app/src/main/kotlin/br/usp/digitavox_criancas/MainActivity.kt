package br.usp.digitavox_criancas

import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var ttsHandler: NativeTextToSpeechHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ttsHandler = NativeTextToSpeechHandler(this).also { handler ->
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "br.org.digitavox/audio_guidance_tts",
            ).setMethodCallHandler(handler)
        }
    }

    override fun onDestroy() {
        ttsHandler?.dispose()
        ttsHandler = null
        super.onDestroy()
    }
}

private class NativeTextToSpeechHandler(
    private val activity: MainActivity,
) : MethodChannel.MethodCallHandler {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var initialized = false
    private var initializationResult: MethodChannel.Result? = null
    private var activeSpeechResult: MethodChannel.Result? = null
    private var pendingSpeech: String? = null
    private var connecting = false
    private var connectionId = 0
    private var configuration: SpeechConfiguration? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> initialize(call, result)
            "speak" -> speak(call, result)
            "stop" -> {
                stop()
                result.success(null)
            }
            "dispose" -> {
                dispose()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun initialize(call: MethodCall, result: MethodChannel.Result) {
        configuration = SpeechConfiguration(
            locale = call.argument<String>("locale") ?: "pt-BR",
            rate = (call.argument<Double>("rate") ?: 0.85).toFloat(),
            pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat(),
            volume = (call.argument<Double>("volume") ?: 1.0).toFloat(),
            voice = call.argument<String>("voice"),
        )
        if (initialized) {
            applyConfiguration()
            result.success(null)
            return
        }
        if (initializationResult != null) {
            result.error("tts_initializing", "TTS initialization already pending", null)
            return
        }
        initializationResult = result
        connect()
    }

    /** Opens a new engine connection; callbacks from replaced ones are ignored. */
    private fun connect() {
        val id = ++connectionId
        connecting = true
        initialized = false
        tts?.shutdown()
        tts = null
        mainHandler.postDelayed({
            if (id == connectionId && connecting) failConnection(null)
        }, CONNECTION_TIMEOUT_MS)
        // Posting keeps a synchronous failure callback behind the assignment.
        tts = TextToSpeech(activity) { status ->
            mainHandler.post { if (id == connectionId) onConnected(status) }
        }
    }

    private fun failConnection(status: Int?) {
        ++connectionId
        connecting = false
        initialized = false
        tts?.shutdown()
        tts = null
        pendingSpeech = null
        initializationResult?.error("tts_unavailable", "System TTS initialization failed", status)
        initializationResult = null
        failSpeech("tts_unavailable")
    }

    private fun onConnected(status: Int) {
        if (status != TextToSpeech.SUCCESS) {
            failConnection(status)
            return
        }
        connecting = false
        initialized = true
        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) = Unit

            override fun onDone(utteranceId: String?) = completeSpeech()

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) = failSpeech("tts_error")

            override fun onError(utteranceId: String?, errorCode: Int) =
                failSpeech("tts_error_$errorCode")

            override fun onStop(utteranceId: String?, interrupted: Boolean) =
                completeSpeech()
        })
        applyConfiguration()
        initializationResult?.success(null)
        initializationResult = null
        val text = pendingSpeech ?: return
        pendingSpeech = null
        if (!startSpeech(text)) failSpeech("tts_start_failed")
    }

    private fun applyConfiguration() {
        val config = configuration ?: return
        val engine = tts ?: return
        val localeParts = config.locale.replace('_', '-').split('-')
        val locale = if (localeParts.size > 1) {
            Locale(localeParts[0], localeParts[1])
        } else {
            Locale.forLanguageTag(config.locale)
        }
        engine.language = locale
        engine.setSpeechRate(config.rate.coerceIn(0.1f, 2.0f))
        engine.setPitch(config.pitch.coerceIn(0.5f, 2.0f))
        config.voice?.let { requested ->
            engine.voices?.firstOrNull { it.name == requested }?.let { engine.voice = it }
        }
    }

    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        if (configuration == null) {
            result.error("tts_unavailable", "System TTS is not initialized", null)
            return
        }
        val text = call.argument<String>("text")?.trim().orEmpty()
        if (text.isEmpty()) {
            result.error("tts_invalid_text", "Speech text is empty", null)
            return
        }
        stop()
        activeSpeechResult = result
        if (initialized && startSpeech(text)) return
        // Android drops the binding when the engine is updated or crashes.
        pendingSpeech = text
        if (!connecting) connect()
    }

    private fun startSpeech(text: String): Boolean {
        val engine = tts ?: return false
        val params = Bundle().apply {
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, configuration?.volume ?: 1.0f)
        }
        return engine.speak(
            text,
            TextToSpeech.QUEUE_FLUSH,
            params,
            UUID.randomUUID().toString(),
        ) == TextToSpeech.SUCCESS
    }

    private fun stop() {
        pendingSpeech = null
        if (initialized) tts?.stop()
        completeSpeech()
    }

    fun dispose() {
        stop()
        ++connectionId
        connecting = false
        initializationResult?.error("tts_disposed", "TTS disposed during initialization", null)
        initializationResult = null
        tts?.shutdown()
        tts = null
        initialized = false
    }

    private fun completeSpeech() {
        activity.runOnUiThread {
            val result = activeSpeechResult
            activeSpeechResult = null
            result?.success(null)
        }
    }

    private fun failSpeech(code: String) {
        activity.runOnUiThread {
            val result = activeSpeechResult
            activeSpeechResult = null
            result?.error(code, "System TTS playback failed", null)
        }
    }

    private companion object {
        const val CONNECTION_TIMEOUT_MS = 5_000L
    }
}

private data class SpeechConfiguration(
    val locale: String,
    val rate: Float,
    val pitch: Float,
    val volume: Float,
    val voice: String?,
)
