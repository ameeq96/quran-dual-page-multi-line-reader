package com.opplexify.quranpakdualpagereader

import android.Manifest
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import java.nio.ByteBuffer
import java.nio.ByteOrder
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class ReaderAssistBridge(private val activity: Activity, engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "com.opplexify.quranpakdualpagereader/readerAssist")
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private var speech: SpeechRecognizer? = null
    private var listening = false
    private var disposed = false
    private var locale = "en-US"
    private var recognitionLocale = "en-US"
    private var useDeviceService = false
    @Volatile private var voiceGeneration = 0
    private var voiceStartResult: MethodChannel.Result? = null
    private var permissionResult: MethodChannel.Result? = null
    private var photoResult: MethodChannel.Result? = null
    @Volatile private var streamRecorder: AudioRecord? = null
    private var streamRequested = false
    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "voiceStreamStart" -> {
                    stop()
                    streamRequested = true
                    if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        permissionResult = result
                        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 8431)
                    } else beginStream(result)
                }
                "voiceStart" -> {
                    stop()
                    useDeviceService = call.argument<Boolean>("useDeviceService") == true
                    val available = if (useDeviceService) SpeechRecognizer.isRecognitionAvailable(activity)
                        else Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
                    if (!available) {
                        result.error("unavailable", "The selected speech service is unavailable.", null)
                    } else if (permissionResult != null || photoResult != null) result.error("busy", "Another reader action is open.", null)
                    else {
                        locale = call.argument<String>("locale")?.takeIf { it in listOf("en-US", "ur-PK", "ar-SA") } ?: "en-US"
                        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                            permissionResult = result
                            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 8431)
                        } else begin(result)
                    }
                }
                "voiceStop" -> { stop(); permissionResult?.error("cancelled", "Microphone stopped.", null); permissionResult = null; result.success(null) }
                "pickScanPhoto" -> {
                    stop()
                    if (photoResult != null || permissionResult != null) result.error("busy", "Another reader action is open.", null)
                    else try {
                        photoResult = result
                        val camera = call.argument<Boolean>("camera") == true
                        val intent = if (camera) Intent(MediaStore.ACTION_IMAGE_CAPTURE) else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            type = "image/*"; addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        activity.startActivityForResult(intent, if (camera) 8432 else 8433)
                    } catch (_: Exception) { photoResult = null; result.error("photo", "Camera or gallery unavailable.", null) }
                }
                else -> result.notImplemented()
            }
        }
    }
    private fun begin(result: MethodChannel.Result) {
        if (disposed || (!useDeviceService && Build.VERSION.SDK_INT < 31)) { result.error("unavailable", "On-device speech unavailable.", null); return }
        try {
            val generation = ++voiceGeneration
            voiceStartResult = result
            var retries = 0
            recognitionLocale = locale
            speech = if (useDeviceService) SpeechRecognizer.createSpeechRecognizer(activity)
                else SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            speech!!.setRecognitionListener(object: RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    if (!listening || generation != voiceGeneration) return
                    val pending = voiceStartResult; voiceStartResult = null
                    pending?.success(null)
                }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onResults(results: Bundle?) {
                    if (!listening || generation != voiceGeneration) return
                    retries = 0
                    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let { channel.invokeMethod("voiceResult", it) }
                    handler.postDelayed({ if (generation == voiceGeneration) listen() }, 600)
                }
                override fun onError(error: Int) {
                    if (!listening || generation != voiceGeneration) return
                    if (useDeviceService && error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED &&
                        recognitionLocale == locale && locale.contains("-")) {
                        recognitionLocale = locale.substringBefore("-")
                        handler.postDelayed({ if (generation == voiceGeneration) listen() }, 800)
                    } else if (error in listOf(SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT)) {
                        handler.postDelayed({ if (generation == voiceGeneration) listen() }, 800)
                    } else if ((error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY && retries++ < 2) ||
                        (useDeviceService && error in listOf(SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
                            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_SERVER) && retries++ < 1)) {
                        handler.postDelayed({ if (generation == voiceGeneration) listen() }, 1200)
                    } else {
                        val pending = voiceStartResult; voiceStartResult = null
                        stop()
                        if (pending != null) pending.error(error.toString(), "Speech recognition could not start.", null)
                        else channel.invokeMethod("voiceError", error)
                    }
                }
            })
            listening = true; listen()
            handler.postDelayed({
                if (generation == voiceGeneration && voiceStartResult != null) {
                    val pending = voiceStartResult; voiceStartResult = null
                    stop(); pending?.error("not_ready", "The speech service did not become ready.", null)
                }
            }, 12000)
        } catch (_: Exception) {
            val pending = voiceStartResult; voiceStartResult = null
            stop(); pending?.error("speech", "Speech recognition could not start.", null)
        }
    }
    private fun listen() {
        if (!listening || disposed) return
        try { speech?.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, recognitionLocale)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, !useDeviceService)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }) } catch (_: Exception) {
            val pending = voiceStartResult; voiceStartResult = null
            stop()
            if (pending != null) pending.error("unavailable", "Speech recognition is unavailable.", null)
            else channel.invokeMethod("voiceError", "unavailable")
        }
    }
    private fun beginStream(result: MethodChannel.Result) {
        streamRequested = false
        if (disposed) { result.error("unavailable", "Microphone unavailable.", null); return }
        val generation = ++voiceGeneration
        try {
            val minimum = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val recorder = AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 16000,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, minimum.coerceAtLeast(8192))
            if (recorder.state != AudioRecord.STATE_INITIALIZED) { recorder.release(); result.error("unavailable", "Microphone unavailable.", null); return }
            streamRecorder = recorder; recorder.startRecording(); listening = true
            val echo = if (AcousticEchoCanceler.isAvailable()) AcousticEchoCanceler.create(recorder.audioSessionId)?.apply { enabled = true } else null
            result.success(null)
            Thread({
                val block = ShortArray(1024)
                var bytes = ByteArrayOutputStream()
                var voiced = 0; var quiet = 0
                try {
                    while (streamRecorder === recorder && generation == voiceGeneration) {
                        val count = recorder.read(block, 0, block.size)
                        if (count < 0) throw IllegalStateException("Microphone capture stopped")
                        if (count == 0) continue
                        var energy = 0.0
                        for (i in 0 until count) energy += block[i].toDouble() * block[i]
                        val speech = kotlin.math.sqrt(energy / count) >= 590
                        if (bytes.size() == 0 && !speech) continue
                        for (i in 0 until count) { bytes.write(block[i].toInt() and 255); bytes.write(block[i].toInt() shr 8 and 255) }
                        if (speech) { voiced += count; quiet = 0 } else quiet += count
                        if (quiet < 8800 && bytes.size() < 320000) continue
                        if (voiced >= 3200) {
                            val pcm = bytes.toByteArray()
                            val wave = ByteBuffer.allocate(44 + pcm.size).order(ByteOrder.LITTLE_ENDIAN)
                            wave.put("RIFF".toByteArray()).putInt(36 + pcm.size).put("WAVEfmt ".toByteArray())
                            wave.putInt(16).putShort(1).putShort(1).putInt(16000).putInt(32000).putShort(2).putShort(16)
                            wave.put("data".toByteArray()).putInt(pcm.size).put(pcm)
                            handler.post { if (generation == voiceGeneration && streamRecorder === recorder) channel.invokeMethod("voiceAudio", wave.array()) }
                        }
                        bytes = ByteArrayOutputStream(); voiced = 0; quiet = 0
                    }
                } catch (_: Exception) {
                    handler.post { if (generation == voiceGeneration) { stop(); channel.invokeMethod("voiceError", "capture") } }
                } finally { try { echo?.release(); recorder.release() } catch (_: Exception) {} }
            }, "reader-voice-command").start()
        } catch (_: Exception) {
            val recorder = streamRecorder
            stop(); try { recorder?.release() } catch (_: Exception) {}
            result.error("unavailable", "Microphone unavailable.", null)
        }
    }
    fun stop() {
        voiceGeneration++; listening = false; handler.removeCallbacksAndMessages(null)
        streamRequested = false
        val recorder = streamRecorder; streamRecorder = null
        try { recorder?.stop() } catch (_: Exception) {}
        val pending = voiceStartResult; voiceStartResult = null
        pending?.error("cancelled", "Microphone stopped.", null)
        speech?.cancel(); speech?.destroy(); speech = null
    }
    fun onStop() {
        val wasListening = listening; stop()
        if (wasListening) channel.invokeMethod("voiceError", "background")
        permissionResult?.error("cancelled", "Reader left the foreground.", null); permissionResult = null
    }
    fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grants: IntArray): Boolean {
        if (requestCode != 8431) return false
        val result = permissionResult ?: return true; permissionResult = null
        if (grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED) { if (streamRequested) beginStream(result) else begin(result) }
        else result.error("permission", "Microphone permission was not granted.", null)
        return true
    }
    @Suppress("DEPRECATION")
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != 8432 && requestCode != 8433) return false
        val result = photoResult ?: return true; photoResult = null
        if (resultCode != Activity.RESULT_OK) { result.success(null); return true }
        executor.execute {
            try {
                val image: Bitmap
                if (requestCode == 8432) image = data?.extras?.get("data") as? Bitmap ?: throw IllegalStateException()
                else {
                    val uri = data?.data ?: throw IllegalStateException()
                    val bytes = activity.contentResolver.openInputStream(uri)?.use { input ->
                        val buffer = ByteArrayOutputStream(); val block = ByteArray(8192)
                        while (true) {
                            val n = input.read(block); if (n < 0) break
                            if (buffer.size() + n > 12 * 1024 * 1024) throw IllegalArgumentException()
                            buffer.write(block, 0, n)
                        }
                        buffer.toByteArray()
                    } ?: throw IllegalStateException()
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                    if (bounds.outWidth <= 0 || bounds.outHeight <= 0 || bounds.outWidth.toLong()*bounds.outHeight > 64000000) throw IllegalArgumentException()
                    val options = BitmapFactory.Options()
                    while (bounds.outWidth/options.inSampleSize.coerceAtLeast(1) > 2048 || bounds.outHeight/options.inSampleSize.coerceAtLeast(1) > 2048) {
                        options.inSampleSize = options.inSampleSize.coerceAtLeast(1)*2
                    }
                    image = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: throw IllegalArgumentException()
                }
                val output = ByteArrayOutputStream()
                image.compress(Bitmap.CompressFormat.JPEG, 95, output); image.recycle()
                handler.post { if (!disposed) result.success(output.toByteArray()) }
            } catch (_: Exception) { handler.post { if (!disposed) result.error("photo", "Choose a clear image under 12 MB.", null) } }
        }
        return true
    }
    fun dispose() {
        disposed = true; stop(); executor.shutdownNow()
        permissionResult?.error("cancelled", "Reader closed.", null); permissionResult = null
        photoResult?.error("cancelled", "Reader closed.", null); photoResult = null
        channel.setMethodCallHandler(null)
    }
}
