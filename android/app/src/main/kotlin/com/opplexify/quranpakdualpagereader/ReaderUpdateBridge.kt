package com.opplexify.quranpakdualpagereader

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicLong

class ReaderUpdateBridge(
    private val activity: MainActivity,
    engine: FlutterEngine,
    private val canPresent: () -> Boolean,
    private val canRestart: () -> Boolean
) {
    private val channel = MethodChannel(
        engine.dartExecutor.binaryMessenger,
        "com.opplexify.quranpakdualpagereader/update"
    )
    private val manager: AppUpdateManager? = try {
        AppUpdateManagerFactory.create(activity)
    } catch (_: Exception) {
        null
    }
    private val options = AppUpdateOptions.newBuilder(AppUpdateType.FLEXIBLE).build()
    private var disposed = false
    private var resumed = false
    private var listenerRegistered = false
    private var infoRequestId = 0L
    private var revision = REVISIONS.incrementAndGet()
    private var available = false
    private var flexibleAllowed = false
    private var versionCode = 0
    private var installStatus = InstallStatus.UNKNOWN
    private var bytesDownloaded = 0L
    private var totalBytes = 0L
    private val stateResults = mutableSetOf<MethodChannel.Result>()
    private var pendingStart: StartRequest? = null
    private var completingResult: MethodChannel.Result? = null
    private var completingStarted = false

    private class StartRequest(
        val result: MethodChannel.Result,
        val ownerId: String,
        var versionCode: Int = 0,
        var launched: Boolean = false
    )

    val isUiBusy: Boolean
        get() = pendingStart != null || completingResult != null

    private val listener = InstallStateUpdatedListener { state ->
        activity.runOnUiThread {
            if (!disposed) {
                installStatus = state.installStatus()
                bytesDownloaded = state.bytesDownloaded().coerceAtLeast(0L)
                totalBytes = state.totalBytesToDownload().coerceAtLeast(0L)
                if (installStatus == InstallStatus.INSTALLED) {
                    available = false
                    flexibleAllowed = false
                }
                revision = REVISIONS.incrementAndGet()
                publishState()
            }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> queryState(result)
                "startFlexible" -> startFlexible(
                    (call.arguments as? Map<*, *>)?.get("ownerId") as? String,
                    result
                )
                "complete" -> complete(result)
                else -> result.notImplemented()
            }
        }
        registerListener()
    }

    private fun registerListener(): Boolean {
        if (disposed || manager == null) return false
        if (!listenerRegistered) {
            try {
                manager.registerListener(listener)
                listenerRegistered = true
            } catch (_: Exception) {
                return false
            }
        }
        return true
    }

    private fun state(): Map<String, Any> = mapOf(
        "available" to (!disposed && available),
        "flexibleAllowed" to (!disposed && flexibleAllowed),
        "versionCode" to versionCode,
        "installStatus" to installStatus,
        "bytesDownloaded" to bytesDownloaded,
        "totalBytes" to totalBytes,
        "revision" to revision
    )

    private fun applyInfo(info: AppUpdateInfo, requestId: Long, expectedRevision: Long) {
        if (disposed || requestId != infoRequestId || revision != expectedRevision) return
        available = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE
        flexibleAllowed = info.isUpdateTypeAllowed(options)
        versionCode = info.availableVersionCode().coerceAtLeast(0)
        installStatus = info.installStatus()
        bytesDownloaded = info.bytesDownloaded().coerceAtLeast(0L)
        totalBytes = info.totalBytesToDownload().coerceAtLeast(0L)
        revision = REVISIONS.incrementAndGet()
    }

    private fun queryState(result: MethodChannel.Result? = null) {
        val currentManager = manager
        if (disposed || currentManager == null) {
            result?.let { reply(it, state()) }
            return
        }
        result?.let { stateResults.add(it) }
        val requestId = ++infoRequestId
        val expectedRevision = revision
        try {
            currentManager.appUpdateInfo.addOnCompleteListener { task ->
                if (disposed) return@addOnCompleteListener
                try {
                    if (task.isSuccessful) applyInfo(task.result, requestId, expectedRevision)
                } catch (_: Exception) {
                }
                result?.let { replyState(it) }
                publishState()
            }
        } catch (_: Exception) {
            result?.let { replyState(it) }
        }
    }

    private fun replyState(result: MethodChannel.Result) {
        if (stateResults.remove(result)) reply(result, state())
    }

    private fun publishState() {
        if (!disposed && resumed) {
            try {
                channel.invokeMethod("onState", state())
            } catch (_: Exception) {
            }
        }
    }

    private fun canShow(): Boolean = try {
        !disposed && resumed && !activity.isFinishing && !activity.isDestroyed && canPresent()
    } catch (_: Exception) {
        false
    }

    private fun canComplete(): Boolean = try {
        !disposed && resumed && !activity.isFinishing && !activity.isDestroyed && canRestart()
    } catch (_: Exception) {
        false
    }

    private fun hasPendingInstall(status: Int): Boolean =
        status == InstallStatus.PENDING || status == InstallStatus.DOWNLOADING ||
            status == InstallStatus.INSTALLING || status == InstallStatus.DOWNLOADED

    private fun startFlexible(ownerId: String?, result: MethodChannel.Result) {
        val currentManager = manager
        if (ownerId.isNullOrBlank() || currentManager == null || isUiBusy || !canShow() ||
            !registerListener()) {
            reply(result, mapOf("launched" to false))
            return
        }
        val request = StartRequest(result, ownerId)
        pendingStart = request
        val requestId = ++infoRequestId
        val expectedRevision = revision
        try {
            currentManager.appUpdateInfo.addOnCompleteListener { task ->
                if (pendingStart !== request || disposed) return@addOnCompleteListener
                try {
                    if (!task.isSuccessful) {
                        finishStart(request, false)
                        return@addOnCompleteListener
                    }
                    val info = task.result
                    request.versionCode = info.availableVersionCode().coerceAtLeast(0)
                    applyInfo(info, requestId, expectedRevision)
                    if (!canShow() || info.updateAvailability() != UpdateAvailability.UPDATE_AVAILABLE ||
                        !info.isUpdateTypeAllowed(options) || hasPendingInstall(info.installStatus()) ||
                        hasPendingInstall(installStatus)) {
                        finishStart(request, false)
                        return@addOnCompleteListener
                    }
                    channel.invokeMethod("canShowUpdate", mapOf(
                        "ownerId" to request.ownerId,
                        "versionCode" to request.versionCode
                    ), object : MethodChannel.Result {
                        override fun success(response: Any?) {
                            if (pendingStart !== request || disposed) return
                            if (response != true || !canShow() || hasPendingInstall(installStatus)) {
                                finishStart(request, false)
                                return
                            }
                            try {
                                request.launched = true
                                if (!currentManager.startUpdateFlowForResult(
                                    info, activity, options, UPDATE_REQUEST
                                )) finishStart(request, false)
                            } catch (_: Exception) {
                                finishStart(request, false)
                            }
                        }

                        override fun error(code: String, message: String?, details: Any?) {
                            finishStart(request, false)
                        }

                        override fun notImplemented() {
                            finishStart(request, false)
                        }
                    })
                } catch (_: Exception) {
                    finishStart(request, false)
                }
            }
        } catch (_: Exception) {
            finishStart(request, false)
        }
    }

    private fun finishStart(request: StartRequest, launched: Boolean, accepted: Boolean? = null) {
        if (pendingStart !== request) return
        pendingStart = null
        val response = mutableMapOf<String, Any>("launched" to launched)
        if (request.versionCode > 0) response["versionCode"] = request.versionCode
        if (accepted != null) response["accepted"] = accepted
        reply(request.result, response)
    }

    private fun complete(result: MethodChannel.Result) {
        val currentManager = manager
        if (currentManager == null || isUiBusy || !canComplete()) {
            reply(result, false)
            return
        }
        completingResult = result
        completingStarted = false
        val requestId = ++infoRequestId
        val expectedRevision = revision
        try {
            currentManager.appUpdateInfo.addOnCompleteListener { task ->
                if (completingResult !== result || disposed) return@addOnCompleteListener
                try {
                    if (!task.isSuccessful) {
                        finishComplete(result, false)
                        return@addOnCompleteListener
                    }
                    val info = task.result
                    applyInfo(info, requestId, expectedRevision)
                    if (!canComplete() || info.installStatus() != InstallStatus.DOWNLOADED ||
                        installStatus != InstallStatus.DOWNLOADED) {
                        finishComplete(result, false)
                        return@addOnCompleteListener
                    }
                    completingStarted = true
                    currentManager.completeUpdate().addOnCompleteListener { install ->
                        finishComplete(result, install.isSuccessful)
                    }
                } catch (_: Exception) {
                    finishComplete(result, false)
                }
            }
        } catch (_: Exception) {
            finishComplete(result, false)
        }
    }

    private fun finishComplete(result: MethodChannel.Result, completed: Boolean) {
        if (completingResult !== result) return
        completingResult = null
        completingStarted = false
        reply(result, completed)
    }

    private fun reply(result: MethodChannel.Result, response: Any) {
        try {
            result.success(response)
        } catch (_: Exception) {
        }
    }

    fun onResume() {
        if (disposed) return
        resumed = true
        registerListener()
        publishState()
        queryState()
    }

    fun onPause() {
        resumed = false
        pendingStart?.takeIf { !it.launched }?.let { finishStart(it, false) }
        if (!completingStarted) completingResult?.let { finishComplete(it, false) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode != UPDATE_REQUEST) return
        pendingStart?.takeIf { it.launched }?.let { request ->
            val accepted = when (resultCode) {
                Activity.RESULT_OK -> true
                Activity.RESULT_CANCELED -> false
                else -> null
            }
            finishStart(request, true, accepted)
        }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        resumed = false
        pendingStart?.let { finishStart(it, it.launched) }
        completingResult?.let { finishComplete(it, false) }
        stateResults.toList().forEach { replyState(it) }
        if (listenerRegistered) {
            try {
                manager?.unregisterListener(listener)
            } catch (_: Exception) {
            }
            listenerRegistered = false
        }
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val UPDATE_REQUEST = 23107
        private val REVISIONS = AtomicLong()
    }
}
