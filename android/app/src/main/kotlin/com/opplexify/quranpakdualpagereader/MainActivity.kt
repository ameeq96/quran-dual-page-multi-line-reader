package com.opplexify.quranpakdualpagereader

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.view.WindowCompat
import com.google.android.play.core.review.ReviewManagerFactory
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var prayerBridge: PrayerPlatformBridge? = null
    private var recordingBridge: ReaderRecordingBridge? = null
    private var updateBridge: ReaderUpdateBridge? = null
    private var reviewChannel: MethodChannel? = null
    private var reviewResult: MethodChannel.Result? = null
    private var reviewResumed = false
    private var reviewLaunched = false
    private var readerToolsChannel: MethodChannel? = null
    private var backupResult: MethodChannel.Result? = null
    private var packResult: MethodChannel.Result? = null
    private var volumeNavigation = false
    private var readingWidgetChannel: MethodChannel? = null
    private var readingWidgetOpenRequested = false

    private var assistBridge: ReaderAssistBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val cutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            } else {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
            val attributes = window.attributes
            if (attributes.layoutInDisplayCutoutMode != cutoutMode) {
                attributes.layoutInDisplayCutoutMode = cutoutMode
                window.attributes = attributes
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        readingWidgetOpenRequested = intent?.action == ReaderHomeWidgetProvider.ACTION_OPEN
        readingWidgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.opplexify.quranpakdualpagereader/readingWidget").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        val data = call.arguments as? Map<*, *>
                        if (data == null) result.error("widget", "Invalid reading place.", null)
                        else { ReaderHomeWidgetProvider.save(this, data); result.success(null) }
                    }
                    "pin" -> result.success(ReaderHomeWidgetProvider.pin(this))
                    "consumeOpen" -> {
                        val pending = readingWidgetOpenRequested || intent?.action == ReaderHomeWidgetProvider.ACTION_OPEN
                        readingWidgetOpenRequested = false
                        if (pending) intent?.action = Intent.ACTION_MAIN
                        result.success(pending)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        prayerBridge = PrayerPlatformBridge(this, flutterEngine)
        recordingBridge = ReaderRecordingBridge(this, flutterEngine)
        assistBridge = ReaderAssistBridge(this, flutterEngine)
        readerToolsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.opplexify.quranpakdualpagereader/readerTools").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepScreenOn" -> {
                        if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    "appInfo" -> {
                        @Suppress("DEPRECATION")
                        val info = packageManager.getPackageInfo(packageName, 0)
                        @Suppress("DEPRECATION")
                        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        result.success(mapOf("platform" to "android", "version" to (info.versionName ?: "unavailable"), "build" to code))
                    }
                    "volumeNavigation" -> { volumeNavigation = call.arguments == true; result.success(null) }
                    "pickQuranPack" -> {
                        if (backupResult != null || packResult != null) result.error("busy", "A file picker is already open.", null)
                        else try {
                            packResult = result
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                            }, 8318)
                        } catch (_: Exception) {
                            packResult = null
                            result.error("picker", "Unable to open Quran package picker.", null)
                        }
                    }
                    "pickBackup" -> {
                        if (backupResult != null || packResult != null) result.error("busy", "A backup picker is already open.", null)
                        else try {
                            backupResult = result
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain"))
                            }, 8317)
                        } catch (_: Exception) {
                            backupResult = null
                            result.error("picker", "Unable to open backup picker.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        reviewChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.opplexify.quranpakdualpagereader/review"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestReview" -> requestReview(result)
                    "openStoreListing" -> openStoreListing(result)
                    else -> result.notImplemented()
                }
            }
        }
        updateBridge = ReaderUpdateBridge(this, flutterEngine,
            canPresent = {
                reviewResult == null && reviewResumed && !isFinishing && !isDestroyed &&
                    !PrayerAzanService.playing &&
                    getSystemService(AudioManager::class.java)?.isMusicActive != true
            },
            canRestart = { reviewResult == null }
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == ReaderHomeWidgetProvider.ACTION_OPEN) {
            readingWidgetOpenRequested = true
            dispatchReadingWidget()
        }
    }

    private fun dispatchReadingWidget() {
        if (!readingWidgetOpenRequested) return
        readingWidgetChannel?.invokeMethod("openReader", null, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (result == true) {
                    readingWidgetOpenRequested = false
                    intent?.action = Intent.ACTION_MAIN
                }
            }
            override fun error(code: String, message: String?, details: Any?) { }
            override fun notImplemented() { }
        })
    }

    override fun onResume() {
        super.onResume()
        reviewResumed = true
        dispatchReadingWidget()
        prayerBridge?.onResume()
        recordingBridge?.onResume()
        updateBridge?.onResume()
    }

    override fun onPause() {
        reviewResumed = false
        if (!reviewLaunched) reviewResult?.let { completeReview(it, false) }
        updateBridge?.onPause()
        recordingBridge?.onPause()
        super.onPause()
    }

    override fun onStop() {
        assistBridge?.onStop()
        recordingBridge?.onStop()
        super.onStop()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (assistBridge?.onActivityResult(requestCode, resultCode, data) == true) return
        if (requestCode == 8318) {
            val pending = packResult
            packResult = null
            val uri = data?.data
            if (pending == null) return
            if (resultCode != RESULT_OK || uri == null) pending.success(null)
            else Thread {
                var temporary: java.io.File? = null
                try {
                    val picked = java.io.File.createTempFile("reader-pack-", ".quranpack", cacheDir)
                    temporary = picked
                    contentResolver.openInputStream(uri)?.use { input ->
                        picked.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            var total = 0L
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                total += count
                                if (total > 192L * 1024L * 1024L) throw IllegalArgumentException()
                                output.write(buffer, 0, count)
                            }
                            if (total < 10L) throw IllegalArgumentException()
                        }
                    } ?: throw IllegalArgumentException()
                    runOnUiThread {
                        if (isDestroyed) picked.delete() else pending.success(picked.absolutePath)
                    }
                } catch (_: Exception) {
                    temporary?.delete()
                    runOnUiThread { if (!isDestroyed) pending.error("pack", "Unable to read Quran package (maximum 192 MB).", null) }
                }
            }.start()
        }
        if (requestCode == 8317) {
            val pending = backupResult
            backupResult = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) pending?.success(null)
            else Thread {
                try {
                    val text = contentResolver.openInputStream(uri)?.use { input ->
                        val output = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        var count = input.read(buffer)
                        while (count >= 0) {
                            if (output.size() + count > 4 * 1024 * 1024) throw IllegalArgumentException()
                            output.write(buffer, 0, count)
                            count = input.read(buffer)
                        }
                        output.toString("UTF-8")
                    } ?: throw IllegalArgumentException()
                    runOnUiThread { pending?.success(text) }
                } catch (_: Exception) {
                    runOnUiThread { pending?.error("backup", "Unable to read backup (maximum 4 MB).", null) }
                }
            }.start()
        }
        recordingBridge?.onActivityResult(requestCode, resultCode, data)
        updateBridge?.onActivityResult(requestCode, resultCode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (assistBridge?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) return
        prayerBridge?.onPermissionsResult(requestCode, grantResults)
        recordingBridge?.onPermissionsResult(requestCode, grantResults)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (volumeNavigation && reviewResumed && reviewResult == null &&
            updateBridge?.isUiBusy != true && !PrayerAzanService.playing &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            if (event.repeatCount == 0) readerToolsChannel?.invokeMethod(
                "volumePage", keyCode == KeyEvent.KEYCODE_VOLUME_DOWN,
                object : MethodChannel.Result {
                    override fun success(result: Any?) { if (result != true) normalVolume(keyCode) }
                    override fun error(code: String, message: String?, details: Any?) { normalVolume(keyCode) }
                    override fun notImplemented() { normalVolume(keyCode) }
                })
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun normalVolume(keyCode: Int) {
        getSystemService(AudioManager::class.java)?.adjustSuggestedStreamVolume(
            if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER,
            AudioManager.USE_DEFAULT_STREAM_TYPE, AudioManager.FLAG_SHOW_UI)
    }

    private fun openStoreListing(result: MethodChannel.Result) {
        val appId = "com.opplexify.quranpakdualpagereader"
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$appId"))
                .setPackage("com.android.vending"))
            result.success(true)
        } catch (_: Exception) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW,
                    Uri.parse("https://play.google.com/store/apps/details?id=$appId")))
                result.success(true)
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun canRequestReview(): Boolean {
        return try {
            reviewResumed && !isFinishing && !isDestroyed && !PrayerAzanService.playing &&
                (updateBridge?.isUiBusy != true) &&
                getSystemService(AudioManager::class.java)?.isMusicActive != true
        } catch (_: Exception) {
            false
        }
    }

    private fun requestReview(result: MethodChannel.Result) {
        if (!canRequestReview() || reviewResult != null) {
            result.success(false)
            return
        }
        reviewResult = result
        reviewLaunched = false
        try {
            val manager = ReviewManagerFactory.create(this)
            manager.requestReviewFlow().addOnCompleteListener { request ->
                if (reviewResult !== result) return@addOnCompleteListener
                if (!request.isSuccessful || !canRequestReview()) {
                    completeReview(result, false)
                    return@addOnCompleteListener
                }
                val channel = reviewChannel
                if (channel == null) {
                    completeReview(result, false)
                    return@addOnCompleteListener
                }
                try {
                    channel.invokeMethod("canShowReview", null, object : MethodChannel.Result {
                        override fun success(response: Any?) {
                            if (reviewResult !== result) return
                            if (response != true || !canRequestReview()) {
                                completeReview(result, false)
                                return
                            }
                            try {
                                reviewLaunched = true
                                manager.launchReviewFlow(this@MainActivity, request.result)
                                    .addOnCompleteListener { launch ->
                                        completeReview(result, launch.isSuccessful)
                                    }
                            } catch (_: Exception) {
                                completeReview(result, false)
                            }
                        }

                        override fun error(code: String, message: String?, details: Any?) {
                            completeReview(result, false)
                        }

                        override fun notImplemented() {
                            completeReview(result, false)
                        }
                    })
                } catch (_: Exception) {
                    completeReview(result, false)
                }
            }
        } catch (_: Exception) {
            completeReview(result, false)
        }
    }

    private fun completeReview(result: MethodChannel.Result, launched: Boolean) {
        if (reviewResult !== result) return
        reviewResult = null
        reviewLaunched = false
        result.success(launched)
    }

    override fun onDestroy() {
        volumeNavigation = false
        packResult?.success(null)
        packResult = null
        backupResult?.success(null)
        backupResult = null
        readingWidgetChannel?.setMethodCallHandler(null)
        readingWidgetChannel = null
        readerToolsChannel?.setMethodCallHandler(null)
        readerToolsChannel = null
        reviewResumed = false
        reviewResult?.let { completeReview(it, reviewLaunched) }
        reviewChannel?.setMethodCallHandler(null)
        reviewChannel = null
        updateBridge?.dispose()
        updateBridge = null
        assistBridge?.dispose()
        assistBridge = null
        recordingBridge?.dispose()
        recordingBridge = null
        prayerBridge?.dispose()
        prayerBridge = null
        super.onDestroy()
    }
}
