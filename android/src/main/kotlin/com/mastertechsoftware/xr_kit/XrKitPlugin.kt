package com.mastertechsoftware.xr_kit

import android.app.Activity
import android.os.Build
import android.util.Log
import androidx.xr.runtime.Session
import androidx.lifecycle.LifecycleOwner
import androidx.xr.runtime.SessionCreateApkRequired
import androidx.xr.runtime.SessionCreateResult
import androidx.xr.runtime.SessionCreateSuccess
import androidx.xr.runtime.SessionCreateUnsupportedDevice
import androidx.xr.runtime.math.FloatSize2d
import androidx.xr.scenecore.Component
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.MovableComponent
import androidx.xr.scenecore.ResizableComponent
import androidx.xr.scenecore.ResizeEvent
import androidx.xr.scenecore.SpatialCapability
import androidx.xr.scenecore.scene
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import java.util.function.Consumer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Android host for xr_kit. One instance per Flutter engine.
 *
 * On Android XR devices it owns one Jetpack XR [Session] per attached
 * Activity. The Activity's own window is the main panel; Flutter keeps
 * rendering into it unchanged, so Dart state survives space transitions.
 */
class XrKitPlugin :
    FlutterPlugin,
    ActivityAware,
    XrKitHostApi {

    companion object {
        /** Must match kXrKitSchemaVersion in lib/src/types.dart. */
        const val SCHEMA_VERSION = 2L
        private const val TAG = "XrKit"
    }

    private var flutterApi: XrKitFlutterApi? = null
    private var scope: CoroutineScope? = null
    private var features: XrFeatures = XrFeatures.NONE
    private var activity: Activity? = null
    private var session: Session? = null
    private var sessionJob: Job? = null
    private var sessionGeneration = 0
    private var sessionState: XrSessionState = XrSessionState.None
    private var capabilitiesListener: Consumer<Set<SpatialCapability>>? = null
    private var lastSent: CapabilitiesMessage? = null
    private var panelControls: List<Component> = emptyList()
    private val secondaryPanel = SecondaryPanelHost()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        features = XrCapabilityProbe.readFeatures(binding.applicationContext.packageManager)
        scope = MainScope()
        flutterApi = XrKitFlutterApi(binding.binaryMessenger)
        XrKitHostApi.setUp(binding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        XrKitHostApi.setUp(binding.binaryMessenger, null)
        closeSession()
        scope?.cancel()
        scope = null
        flutterApi = null
        activity = null
        lastSent = null
    }

    // ActivityAware. A config change detaches and reattaches with a new
    // Activity, so the session is rebuilt each time. Every step publishes a
    // snapshot so Dart never keeps a stale value.
    override fun onAttachedToActivity(binding: ActivityPluginBinding) = attach(binding.activity)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = attach(binding.activity)

    override fun onDetachedFromActivityForConfigChanges() = detach()

    override fun onDetachedFromActivity() = detach()

    private fun attach(activity: Activity) {
        Log.i(TAG, "Attached to ${activity.javaClass.simpleName}@${System.identityHashCode(activity)}")
        closeSession()
        this.activity = activity
        if (features.spatialApiSupported) {
            warnIfStateCanBeLost(activity)
            openSession(activity)
        }
        publish()
    }

    /** Logs once per attach when the manifest lets XR input changes recreate the Activity. */
    private fun warnIfStateCanBeLost(activity: Activity) {
        val flags = try {
            activity.packageManager.getActivityInfo(activity.componentName, 0).configChanges
        } catch (e: Exception) {
            return
        }
        val missing = XrCapabilityProbe.missingConfigChanges(flags)
        if (missing.isNotEmpty()) {
            Log.w(
                TAG,
                "${activity.javaClass.simpleName} is missing android:configChanges " +
                    "${missing.joinToString("|")}. Entering Full Space or putting the " +
                    "glasses on will recreate it and reset Flutter state. See the xr_kit README.",
            )
        }
    }

    private fun detach() {
        Log.i(TAG, "Detached from Activity")
        closeSession()
        activity = null
        publish()
    }

    /**
     * Creates the session asynchronously. Until it is ready the snapshot
     * reports no session (mode unknown); a publish follows either way.
     * [sessionGeneration] discards a result that arrives after the
     * Activity has detached or been replaced.
     */
    private fun openSession(activity: Activity) {
        val scope = scope ?: return
        val generation = ++sessionGeneration
        val owner = activity as? LifecycleOwner
        sessionJob = scope.launch {
            val result = try {
                if (owner != null) {
                    Session.create(context = activity, lifecycleOwner = owner)
                } else {
                    @Suppress("DEPRECATION")
                    Session.create(activity)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (generation != sessionGeneration) return@launch
                Log.w(TAG, "Session.create threw", e)
                sessionState = XrSessionState.Failed("Session.create threw ${e.javaClass.simpleName}: ${e.message}")
                publish()
                return@launch
            }
            if (generation != sessionGeneration) {
                Log.d(TAG, "Discarding session for a detached Activity")
                return@launch
            }
            applySessionResult(result)
            publish()
        }
    }

    private fun applySessionResult(result: SessionCreateResult) {
        when (result) {
            is SessionCreateSuccess -> {
                val newSession = result.session
                val listener = Consumer<Set<SpatialCapability>> { caps ->
                    // Ignore late callbacks from a session we already closed.
                    if (session !== newSession) return@Consumer
                    sessionState = XrSessionState.Active(caps.contains(SpatialCapability.SPATIAL_UI))
                    publish()
                }
                // The executor-less overload delivers on the main thread.
                newSession.scene.addSpatialCapabilitiesChangedListener(listener)
                session = newSession
                capabilitiesListener = listener
                addPanelControls(newSession)
                sessionState = XrSessionState.Active(
                    newSession.scene.spatialCapabilities.contains(SpatialCapability.SPATIAL_UI),
                )
            }
            is SessionCreateApkRequired ->
                sessionState = XrSessionState.Failed("Required XR runtime APK is missing or out of date.")
            is SessionCreateUnsupportedDevice ->
                sessionState = XrSessionState.Failed("Jetpack XR reports this device as unsupported.")
            else ->
                sessionState = XrSessionState.Failed("Session creation failed: ${result.javaClass.simpleName}.")
        }
    }

    /**
     * In Full Space the system draws no window controls on the main panel
     * (seen on the XREAL Aura), so the panel gets its own move and resize
     * handles. Home Space keeps using the system's window controls.
     * The components belong to the main panel entity, which lives as long
     * as the Activity, so they are added once per session.
     */
    private fun addPanelControls(session: Session) {
        try {
            val panel = session.scene.mainPanelEntity
            val movable = MovableComponent.createSystemMovable(session)
            val resizable = ResizableComponent.create(session) { event ->
                if (this.session !== session) return@create
                if (event.resizeState == ResizeEvent.ResizeState.END) {
                    panel.size = FloatSize2d(event.newSize.width, event.newSize.height)
                }
            }
            val added = listOf(movable, resizable).filter { panel.addComponent(it) }
            panelControls = added
            Log.i(TAG, "Panel controls added: ${added.size} of 2 (total on panel: ${panel.getComponents().size})")
        } catch (e: Exception) {
            Log.w(TAG, "Adding panel controls failed", e)
        }
    }

    /**
     * Drops our listener and reference. The Session itself is bound to the
     * Activity lifecycle and is released by Jetpack XR when the Activity is
     * destroyed.
     */
    private fun closeSession() {
        sessionGeneration++
        sessionJob?.cancel()
        sessionJob = null
        secondaryPanel.close()
        val current = session
        val listener = capabilitiesListener
        if (current != null && listener != null) {
            try {
                current.scene.removeSpatialCapabilitiesChangedListener(listener)
            } catch (e: Exception) {
                Log.w(TAG, "Removing capabilities listener failed", e)
            }
        }
        if (current != null && panelControls.isNotEmpty()) {
            try {
                val panel = current.scene.mainPanelEntity
                panelControls.forEach { panel.removeComponent(it) }
            } catch (e: Entity.DisposedException) {
                // The Activity is being destroyed; its panel went with it.
                Log.d(TAG, "Main panel already disposed; controls went with it")
            } catch (e: Exception) {
                Log.w(TAG, "Removing panel controls failed", e)
            }
        }
        panelControls = emptyList()
        session = null
        capabilitiesListener = null
        sessionState = XrSessionState.None
    }

    private fun currentSnapshot(): CapabilitiesMessage = XrCapabilityProbe.snapshot(
        features = features,
        activityAttached = activity != null,
        session = sessionState,
        sdkInt = Build.VERSION.SDK_INT,
        deviceModel = Build.MODEL ?: "",
    )

    /** Sends the snapshot to Dart only when it differs from the last one sent. */
    private fun publish() {
        val api = flutterApi ?: return
        val scope = scope ?: return
        val snapshot = currentSnapshot()
        if (snapshot == lastSent) return
        lastSent = snapshot
        scope.launch {
            try {
                api.onCapabilitiesChanged(snapshot)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                // No Dart listener yet; Dart reads the current state on demand.
                Log.d(TAG, "Capability change not delivered: ${e.message}")
            }
        }
    }

    // XrKitHostApi

    override fun getCapabilities(): CapabilitiesMessage = currentSnapshot()

    /** Returns once the request is made. The mode change arrives via onCapabilitiesChanged. */
    override suspend fun requestFullSpace() = request("Full Space") { it.scene.requestFullSpace() }

    override suspend fun requestHomeSpace() = request("Home Space") {
        // Secondary panels only exist in Full Space; close ours first.
        secondaryPanel.close()
        it.scene.requestHomeSpace()
    }

    override suspend fun openSecondaryPanel(
        entrypoint: String,
        libraryUri: String?,
        renderMode: PanelRenderModeMessage,
    ): SecondaryPanelMessage {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        val attached = activity
            ?: throw FlutterError(XrErrorCodes.ACTIVITY_DETACHED, "No Activity is attached.")
        val state = sessionState
        if (state !is XrSessionState.Active || !state.spatialUiEnabled) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Secondary panels need Full Space.")
        }
        return secondaryPanel.open(attached, current, entrypoint, libraryUri, renderMode)
    }

    override fun closeSecondaryPanel() = secondaryPanel.close()

    /**
     * Validates state, then calls Jetpack XR. Runtime failures become typed
     * errors instead of generic ones, so Dart always gets an XrErrorCode.
     */
    private fun request(label: String, call: (Session) -> Unit) {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        try {
            call(current)
        } catch (e: SecurityException) {
            throw FlutterError(XrErrorCodes.PERMISSION_DENIED, "$label request denied: ${e.message}")
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.SESSION_LOST, "$label request failed: ${e.message}")
        }
    }
}
