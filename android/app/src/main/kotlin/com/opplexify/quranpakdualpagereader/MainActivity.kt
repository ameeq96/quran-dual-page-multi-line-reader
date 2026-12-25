package com.opplexify.quranpakdualpagereader

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.view.WindowCompat
import com.facebook.FacebookSdk
import com.google.android.play.core.review.ReviewManagerFactory
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MosqueTimerReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: android.content.Context, intent: Intent) {
        runCatching { change(context, 0, intent.getLongExtra("until", -1)) }
    }

    companion object {
        fun change(context: android.content.Context, minutes: Int, expected: Long? = null): String {
            if (Build.VERSION.SDK_INT < 29) return "unsupported"
            val prefs = context.getSharedPreferences("mosqueTimer", 0)
            val until = prefs.getLong("until", 0)
            if (expected != null && until != expected) return "stale"
            val manager = context.getSystemService(android.app.NotificationManager::class.java) ?: return "error"
            if (!manager.isNotificationPolicyAccessGranted) return "permission"
            val alarm = context.getSystemService(android.app.AlarmManager::class.java) ?: return "error"
            val old = prefs.getString("rule", null)
            if (minutes == -1 && old == null) return "off"
            val now = System.currentTimeMillis()
            if (minutes == -1 && until > now && old != null &&
                manager.getAutomaticZenRule(old)?.isEnabled == true) return "active"
            if (old != null) {
                if (!manager.removeAutomaticZenRule(old) && manager.getAutomaticZenRule(old) != null) return "error"
                prefs.edit().clear().commit()
            }
            if (minutes <= 0) return "off"
            if (minutes !in listOf(15, 30, 60)) return "error"
            if (Build.VERSION.SDK_INT >= 31 && !alarm.canScheduleExactAlarms()) return "alarm"
            val end = now + minutes * 60000L
            val uri = Uri.parse("condition://" + context.packageName + "/mosque/" + end)
            val rule = android.app.AutomaticZenRule("Mosque", null,
                android.content.ComponentName(context, MainActivity::class.java), uri, null,
                android.app.NotificationManager.INTERRUPTION_FILTER_ALARMS, true)
            val id = manager.addAutomaticZenRule(rule) ?: return "error"
            try {
                check(prefs.edit().putString("rule", id).putLong("until", end).commit())
                val pending = android.app.PendingIntent.getBroadcast(context, 47219,
                    Intent(context, MosqueTimerReceiver::class.java).putExtra("until", end),
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
                alarm.setExactAndAllowWhileIdle(android.app.AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    android.os.SystemClock.elapsedRealtime() + minutes * 60000L, pending)
                manager.setAutomaticZenRuleState(id, android.service.notification.Condition(uri, "Mosque",
                    android.service.notification.Condition.STATE_TRUE))
                return "active"
            } catch (e: Exception) {
                manager.removeAutomaticZenRule(id)
                throw e
            }
        }
    }
}

class MainActivity : AudioServiceActivity() {
    companion object {
        private var metaInstallRequestedThisProcess = false
    }

    private var prayerBridge: PrayerPlatformBridge? = null
    private var recordingBridge: ReaderRecordingBridge? = null
    private var updateBridge: ReaderUpdateBridge? = null
    private var reviewChannel: MethodChannel? = null
    private var reviewResult: MethodChannel.Result? = null
    private var reviewResumed = false
    private var reviewLaunched = false
    private var readerToolsChannel: MethodChannel? = null
    private var shakeEnabled = false
    private var lastPeak = 0L
    private var lastShake = -3000L
    private val motion by lazy { getSystemService(android.content.Context.SENSOR_SERVICE) as android.hardware.SensorManager }
    private val shakeListener = object : android.hardware.SensorEventListener {
        override fun onAccuracyChanged(sensor: android.hardware.Sensor?, accuracy: Int) {}
        override fun onSensorChanged(event: android.hardware.SensorEvent) {
            if (!shakeEnabled || !reviewResumed || !hasWindowFocus()) return
            val (x, y, z) = event.values
            if (x*x + y*y + z*z < 625f) return
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - lastShake < 3000 || now - lastPeak < 160) return
            if (lastPeak != 0L && now - lastPeak <= 650) {
                lastPeak = 0L
                lastShake = now
                readerToolsChannel?.invokeMethod("shakeBookmark", null)
            } else lastPeak = now
        }
    }
    private fun syncShake() {
        lastPeak = 0L
        motion.unregisterListener(shakeListener)
        if (shakeEnabled && reviewResumed) {
            val sensor = motion.getDefaultSensor(android.hardware.Sensor.TYPE_ACCELEROMETER)
            shakeEnabled = sensor != null && motion.registerListener(shakeListener, sensor,
                android.hardware.SensorManager.SENSOR_DELAY_GAME)
        }
    }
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

    private val metaInstallConsentFile
        get() = java.io.File(noBackupFilesDir, "meta-install-measurement-v1")

    private fun supportsMetaInstallMeasurement(): Boolean {
        if (packageName != "com.opplexify.quranpakdualpagereader") return false
        return getString(R.string.reader_meta_install_app_id).matches(Regex("[0-9]+")) &&
            getString(R.string.reader_meta_install_client_token).isNotBlank()
    }

    @Suppress("DEPRECATION")
    private fun isFreshMetaInstall(): Boolean {
        val info = packageManager.getPackageInfo(packageName, 0)
        return info.firstInstallTime == info.lastUpdateTime
    }

    @Suppress("DEPRECATION", "VisibleForTests")
    private fun requestMetaInstallMeasurement() {
        if (metaInstallRequestedThisProcess || !metaInstallConsentFile.exists() ||
            !supportsMetaInstallMeasurement() || !isFreshMetaInstall()) return

        // The standard activateApp entry point also installs a session tracker.
        // Keep the SDK limited to its install request and do not start that tracker.
        val context = applicationContext
        val appId = getString(R.string.reader_meta_install_app_id)
        FacebookSdk.setLimitEventAndDataUsage(context, true)
        if (!FacebookSdk.isInitialized()) {
            FacebookSdk.setApplicationId(appId)
            FacebookSdk.setClientToken(getString(R.string.reader_meta_install_client_token))
            FacebookSdk.sdkInitialize(context)
        }
        FacebookSdk.fullyInitialize()
        FacebookSdk.publishInstallAsync(context, appId)
        metaInstallRequestedThisProcess = true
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
                    "shakeBookmark" -> {
                        shakeEnabled = call.arguments == true
                        syncShake()
                        result.success(shakeEnabled)
                    }
                    "editionTransfer" -> {
                        val url = call.argument<String>("url").orEmpty()
                        val action = call.argument<String>("action").orEmpty()
                        Thread {
                            val state = runCatching { editionTransfer(url, action) }.getOrDefault("error")
                            runOnUiThread { result.success(state) }
                        }.start()
                    }
                    "mosqueTimer" -> result.success(runCatching {
                        MosqueTimerReceiver.change(this, call.arguments as Int)
                    }.getOrDefault("error"))
                    "mosquePermission" -> result.success(runCatching {
                        startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                    }.isSuccess)
                    "mosqueSettings" -> {
                        result.success(runCatching {
                            startActivity(Intent("android.settings.ZEN_MODE_SETTINGS"))
                        }.recoverCatching {
                            startActivity(Intent(android.provider.Settings.ACTION_SOUND_SETTINGS))
                        }.isSuccess)
                    }
                    "metaInstallConsent" -> {
                        result.success(
                            if (supportsMetaInstallMeasurement() &&
                                (isFreshMetaInstall() || metaInstallConsentFile.exists())
                            ) metaInstallConsentFile.exists() else null
                        )
                    }
                    "setMetaInstallConsent" -> {
                        val enabled = call.arguments as? Boolean
                        if (enabled == null || !supportsMetaInstallMeasurement() ||
                            (enabled && !isFreshMetaInstall())
                        ) {
                            result.error("meta_install", "Install measurement is unavailable.", null)
                        } else {
                            try {
                                if (enabled) {
                                    metaInstallConsentFile.createNewFile()
                                    runCatching { requestMetaInstallMeasurement() }
                                } else {
                                    if (metaInstallConsentFile.exists() && !metaInstallConsentFile.delete()) {
                                        throw java.io.IOException("Cannot save install measurement choice")
                                    }
                                }
                                result.success(metaInstallConsentFile.exists())
                            } catch (_: java.io.IOException) {
                                result.error("meta_install", "Could not save the choice.", null)
                            }
                        }
                    }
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

    @Synchronized
    private fun editionTransfer(url: String, action: String): String {
        val uri = Uri.parse(url)
        val name = uri.lastPathSegment ?: return "unsupported"
        if (url != "https://quran.opplexify.com/assets/asset_packs/" + name ||
            !Regex("((10|13|14|15|16|17)_line|kanzul_iman)[.]zip").matches(name)) return "unsupported"
        val dm = getSystemService(android.app.DownloadManager::class.java) ?: return "error"
        val prefs = getSharedPreferences("editionDownloads", 0)
        val id = prefs.getLong(name, -1)
        val root = getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS) ?: return "error"
        val file = java.io.File(root, "reader-" + name)
        if (id >= 0) {
            val status = dm.query(android.app.DownloadManager.Query().setFilterById(id))?.use {
                if (it.moveToFirst() && it.getString(it.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_URI)) == url)
                    it.getInt(it.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_STATUS)) else null
            }
            if (action != "clear") {
                if (status == android.app.DownloadManager.STATUS_SUCCESSFUL && file.isFile)
                    return if (action == "file") file.absolutePath else "ready"
                if (status != null && status != android.app.DownloadManager.STATUS_FAILED &&
                    status != android.app.DownloadManager.STATUS_SUCCESSFUL) return "waiting"
            }
            if (status != null) dm.remove(id)
            prefs.edit().remove(name).commit()
            file.delete()
            if (action != "clear") return "failed"
        }
        if (action != "start") return "idle"
        if (file.exists()) return "error"
        val request = android.app.DownloadManager.Request(uri).setTitle(name)
            .setAllowedNetworkTypes(android.app.DownloadManager.Request.NETWORK_WIFI)
            .setAllowedOverMetered(false).setAllowedOverRoaming(false)
            .setNotificationVisibility(android.app.DownloadManager.Request.VISIBILITY_VISIBLE)
            .setDestinationInExternalFilesDir(this, android.os.Environment.DIRECTORY_DOWNLOADS, file.name)
        val job = dm.enqueue(request)
        if (!prefs.edit().putLong(name, job).commit()) {
            dm.remove(job)
            return "error"
        }
        return "waiting"
    }

    override fun onResume() {
        super.onResume()
        runCatching { requestMetaInstallMeasurement() }
        reviewResumed = true
        if (shakeEnabled) syncShake()
        dispatchReadingWidget()
        runCatching { MosqueTimerReceiver.change(this, -1) }
        prayerBridge?.onResume()
        recordingBridge?.onResume()
        updateBridge?.onResume()
    }

    override fun onPause() {
        reviewResumed = false
        if (shakeEnabled) syncShake()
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
        if (shakeEnabled) motion.unregisterListener(shakeListener)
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
