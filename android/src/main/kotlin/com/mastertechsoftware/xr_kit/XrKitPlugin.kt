package com.mastertechsoftware.xr_kit

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.xr.runtime.Session
import androidx.lifecycle.LifecycleOwner
import androidx.xr.runtime.SessionCreateApkRequired
import androidx.xr.runtime.SessionCreateResult
import androidx.xr.runtime.SessionCreateSuccess
import androidx.xr.runtime.SessionCreateUnsupportedDevice
import androidx.xr.runtime.DisplayBlendMode
import androidx.xr.runtime.XrDevice
import androidx.xr.runtime.math.FloatSize2d
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Vector3
import androidx.xr.scenecore.Component
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.MovableComponent
import androidx.xr.scenecore.PanelClippingConfig
import androidx.xr.scenecore.ResizableComponent
import androidx.xr.scenecore.ResizeEvent
import androidx.xr.scenecore.ScenePose
import androidx.xr.scenecore.SpatialCapability
import androidx.xr.scenecore.SpatialEnvironment
import androidx.xr.scenecore.scene
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import java.util.function.Consumer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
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
        const val SCHEMA_VERSION = 11L
        private const val TAG = "XrKit"
        private const val PERMISSION_REQUEST_CODE = 0x58_52 // "XR"

        fun permissionName(p: XrPermissionMessage): String = when (p) {
            XrPermissionMessage.HEAD_TRACKING -> "android.permission.HEAD_TRACKING"
            XrPermissionMessage.SCENE_UNDERSTANDING -> "android.permission.SCENE_UNDERSTANDING_COARSE"
            XrPermissionMessage.HAND_TRACKING -> "android.permission.HAND_TRACKING"
        }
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
    private var tracking: TrackingHost? = null
    private var audio: AudioHost? = null
    private var models: ModelHost? = null

    /** The app's panel depth-test choice, or null to let markers decide. */
    private var panelDepthTest: Boolean? = null
    private var appContext: Context? = null
    private var flutterAssets: FlutterPlugin.FlutterAssets? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermission: CompletableDeferred<Boolean>? = null
    private val permissionListener = PluginRegistry.RequestPermissionsResultListener { code, _, results ->
        if (code != PERMISSION_REQUEST_CODE) return@RequestPermissionsResultListener false
        val pending = pendingPermission
        pendingPermission = null
        pending?.complete(results.isNotEmpty() && results.all { it == PackageManager.PERMISSION_GRANTED })
        true
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        features = XrCapabilityProbe.readFeatures(binding.applicationContext.packageManager)
        appContext = binding.applicationContext
        flutterAssets = binding.flutterAssets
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
        appContext = null
        flutterAssets = null
        lastSent = null
    }

    // ActivityAware. A config change detaches and reattaches with a new
    // Activity, so the session is rebuilt each time. Every step publishes a
    // snapshot so Dart never keeps a stale value.
    override fun onAttachedToActivity(binding: ActivityPluginBinding) = attach(binding)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = attach(binding)

    override fun onDetachedFromActivityForConfigChanges() = detach()

    override fun onDetachedFromActivity() = detach()

    private fun attach(binding: ActivityPluginBinding) {
        val activity = binding.activity
        activityBinding?.removeRequestPermissionsResultListener(permissionListener)
        binding.addRequestPermissionsResultListener(permissionListener)
        activityBinding = binding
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
        activityBinding?.removeRequestPermissionsResultListener(permissionListener)
        activityBinding = null
        // A prompt still open when the Activity goes has no answer.
        pendingPermission?.complete(false)
        pendingPermission = null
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
                    Log.i(TAG, "Spatial capabilities: ${caps.joinToString()}")
                    sessionState = XrSessionState.Active(caps.contains(SpatialCapability.SPATIAL_UI))
                    publish()
                }
                // The executor-less overload delivers on the main thread.
                newSession.scene.addSpatialCapabilitiesChangedListener(listener)
                session = newSession
                capabilitiesListener = listener
                Log.i(TAG, "Spatial capabilities: ${newSession.scene.spatialCapabilities.joinToString()}")
                addPanelControls(newSession)
                panelDepthTest?.let { applyPanelDepthTest(newSession, it, "the app's choice") }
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
        audio?.close()
        audio = null
        models?.close()
        models = null
        tracking?.close()
        tracking = null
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

    private fun sendModelEvent(event: ModelEventMessage) {
        val api = flutterApi ?: return
        val scope = scope ?: return
        scope.launch {
            try {
                api.onModelEvent(event)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                Log.d(TAG, "Model event not delivered: ${e.message}")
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
        id: String,
        entrypoint: String,
        libraryUri: String?,
        renderMode: PanelRenderModeMessage,
        placement: PanelPlacementMessage,
        widthPx: Long,
        heightPx: Long,
        pose: PoseMessage?,
        restoreLastPose: Boolean,
        pinToSurfaces: Boolean,
        parent: PanelParentMessage,
        anchorId: String?,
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
        // Pinning snaps to detected planes, so detection must be on (and
        // its permission granted).
        if (pinToSurfaces) trackingHost().ensurePlaneTracking()
        return secondaryPanel.open(
            id, attached, current, entrypoint, libraryUri, renderMode, placement,
            widthPx.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt(),
            heightPx.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt(),
            pose?.let { TrackingHost.fromMessage(it) },
            restoreLastPose,
            pinToSurfaces,
            parent,
            anchorId,
        ) { tracking?.anchorEntity(it) }
    }

    override fun forgetSecondaryPanelPose(id: String?) = secondaryPanel.forgetPose(id)

    override fun getSecondaryPanelPose(id: String): PoseMessage? =
        secondaryPanel.pose(id)?.let { TrackingHost.toMessage(it) }

    override fun closeSecondaryPanel(id: String?) = secondaryPanel.close(id)

    override fun hasPermission(permission: XrPermissionMessage): Boolean {
        val context = activity ?: return false
        return context.checkSelfPermission(permissionName(permission)) == PackageManager.PERMISSION_GRANTED
    }

    override suspend fun requestPermission(permission: XrPermissionMessage): Boolean {
        val attached = activity
            ?: throw FlutterError(XrErrorCodes.ACTIVITY_DETACHED, "No Activity is attached.")
        if (hasPermission(permission)) return true
        if (pendingPermission != null) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Another permission request is still open.")
        }
        val name = permissionName(permission)
        val declared = try {
            attached.packageManager
                .getPackageInfo(attached.packageName, PackageManager.GET_PERMISSIONS)
                .requestedPermissions?.contains(name) == true
        } catch (e: Exception) {
            true
        }
        if (!declared) {
            throw FlutterError(XrErrorCodes.PERMISSION_DENIED, "Add <uses-permission android:name=\"$name\"/> to the app's AndroidManifest.xml.")
        }
        val result = CompletableDeferred<Boolean>()
        pendingPermission = result
        attached.requestPermissions(arrayOf(name), PERMISSION_REQUEST_CODE)
        return result.await()
    }

    override suspend fun getHeadPose(): TrackedPoseMessage = trackingHost().headPose()

    override suspend fun getHand(side: HandSideMessage): HandMessage = trackingHost().hand(side)

    override suspend fun createAnchor(pose: PoseMessage, label: String?, persist: Boolean): AnchorMessage =
        trackingHost().createAnchor(activity, pose, label, persist)

    override suspend fun restoreAnchor(persistentId: String, timeoutMs: Long): AnchorMessage? =
        trackingHost().restoreAnchor(persistentId, timeoutMs.coerceIn(0L, 60_000L))

    override fun unpersistAnchor(persistentId: String) = trackingHost().unpersistAnchor(persistentId)

    override fun getPersistedAnchorIds(): List<String> = trackingHost().persistedAnchorIds()

    override fun getMainPanelPose(anchorId: String?): PoseMessage {
        val current = spatialSession()
        val main = current.scene.mainPanelEntity
        val frame = frameFor(current, anchorId)
        return TrackingHost.toMessage(main.transformPoseTo(Pose(), frame))
    }

    override fun setMainPanelPose(pose: PoseMessage, anchorId: String?) {
        val current = spatialSession()
        val main = current.scene.mainPanelEntity
        val frame = frameFor(current, anchorId)
        val parent = main.parent ?: current.scene.activitySpace
        try {
            main.setPose(frame.transformPoseTo(TrackingHost.fromMessage(pose), parent))
        } catch (e: Exception) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Moving the main panel failed: ${e.message}")
        }
        Log.i(TAG, "Main panel moved${anchorId?.let { " relative to anchor $it" } ?: ""}")
    }

    /** Perception space, or the space that follows anchor [anchorId]. */
    private fun frameFor(session: Session, anchorId: String?): ScenePose =
        if (anchorId == null) session.scene.perceptionSpace
        else tracking?.anchorEntity(anchorId)
            ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No anchor \"$anchorId\" (detached, or from an earlier session).")

    private fun spatialSession(): Session {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        return session ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
    }

    override suspend fun getPlanes(): List<PlaneMessage> = trackingHost().planes()

    override suspend fun hitTest(ox: Double, oy: Double, oz: Double, dx: Double, dy: Double, dz: Double): List<HitMessage> =
        trackingHost().hitTest(
            Vector3(ox.toFloat(), oy.toFloat(), oz.toFloat()),
            Vector3(dx.toFloat(), dy.toFloat(), dz.toFloat()),
        )

    /** Works without a session: it asks the device, not the scene. */
    override fun getDisplayBlendMode(): DisplayBlendModeMessage {
        if (!features.spatialApiSupported) return DisplayBlendModeMessage.NO_DISPLAY
        val context = appContext ?: return DisplayBlendModeMessage.UNKNOWN
        return try {
            when (XrDevice.getCurrentDevice(context).getPreferredDisplayBlendMode()) {
                DisplayBlendMode.ADDITIVE -> DisplayBlendModeMessage.ADDITIVE
                DisplayBlendMode.ALPHA_BLEND -> DisplayBlendModeMessage.ALPHA_BLEND
                DisplayBlendMode.NO_DISPLAY -> DisplayBlendModeMessage.NO_DISPLAY
                else -> DisplayBlendModeMessage.UNKNOWN
            }
        } catch (e: Exception) {
            Log.w(TAG, "Reading the display blend mode failed: ${e.message}")
            DisplayBlendModeMessage.UNKNOWN
        }
    }

    override fun getAnchor(id: String): AnchorMessage? = tracking?.anchor(id)

    override fun detachAnchor(id: String?) {
        // Panels attached to the anchor would go with its space; close them
        // properly first so their engines stop.
        secondaryPanel.closeAttachedTo(id)
        audio?.stopAt(id)
        models?.removeAt(id)
        tracking?.detach(id)
    }

    override suspend fun loadSound(asset: String?, path: String?): Long = audioHost().load(asset, path)

    override suspend fun playSound(soundId: Long, anchorId: String?, volume: Double, loop: Boolean): SoundStreamMessage {
        val host = audioHost()
        val at = anchorId?.let {
            tracking?.anchorEntity(it)
                ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No anchor \"$it\" (detached, or from an earlier session).")
        }
        return host.play(soundId, at, anchorId, volume, loop)
    }

    override fun stopSound(streamId: Long) {
        audio?.stop(streamId)
    }

    override fun unloadSound(soundId: Long?) {
        audio?.unload(soundId)
    }

    override suspend fun loadModel(asset: String?, path: String?): Long = modelHost().load(asset, path)

    override suspend fun placeModel(modelId: Long, pose: PoseMessage, anchorId: String?, scale: Double): ModelInstanceMessage {
        val host = modelHost()
        val at = anchorId?.let {
            tracking?.anchorEntity(it)
                ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No anchor \"$it\" (detached, or from an earlier session).")
        }
        return host.place(modelId, pose, at, anchorId, scale)
    }

    override fun moveModel(instanceId: String, pose: PoseMessage, scale: Double) {
        val host = models ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No placed model \"$instanceId\".")
        host.move(instanceId, pose, scale)
    }

    override fun setModelInteraction(instanceId: String, movable: Boolean, tappable: Boolean) {
        val host = models ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No placed model \"$instanceId\".")
        host.setInteraction(instanceId, movable, tappable)
    }

    override suspend fun getQrCodes(): List<QrCodeMessage> = trackingHost().qrCodes()

    override fun removeModel(instanceId: String?) {
        models?.remove(instanceId)
    }

    override fun unloadModel(modelId: Long?) {
        models?.unload(modelId)
    }

    override fun setEnvironment(modelId: Long?) {
        val host = if (modelId == null) models ?: return else modelHost()
        host.setEnvironment(modelId)
    }

    override fun setPassthroughOpacity(opacity: Double?) {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        val env = current.scene.spatialEnvironment
        if (opacity != null && !current.scene.spatialCapabilities.contains(SpatialCapability.PASSTHROUGH_CONTROL)) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Passthrough control needs Full Space on a device that allows it.")
        }
        try {
            env.preferredPassthroughOpacity =
                opacity?.coerceIn(0.0, 1.0)?.toFloat() ?: SpatialEnvironment.NO_PASSTHROUGH_OPACITY_PREFERENCE
        } catch (e: Exception) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Setting passthrough failed: ${e.message}")
        }
        Log.i(TAG, "Passthrough preference ${opacity ?: "cleared"} (now ${env.currentPassthroughOpacity})")
    }

    override fun getPassthroughOpacity(): Double {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        return current.scene.spatialEnvironment.currentPassthroughOpacity.toDouble()
    }

    override fun setPanelDepthTest(enabled: Boolean) {
        panelDepthTest = enabled
        session?.let { applyPanelDepthTest(it, enabled, "the app's choice") }
    }

    /**
     * With SceneCore's default panel depth testing, a marker panel at an
     * anchor flickers on the XREAL Aura, and the system pointer ring
     * flickers near it (seen hands-on; anchor pose and tracking were steady
     * at the time). Turning depth testing off stops it, so the first marker
     * turns it off unless the app chose with setPanelDepthTest.
     */
    private fun onMarkerShown() {
        val current = session ?: return
        if (panelDepthTest == null) applyPanelDepthTest(current, false, "anchor markers flicker with it on")
    }

    private fun applyPanelDepthTest(session: Session, enabled: Boolean, why: String) {
        try {
            val scene = session.scene
            if (scene.panelClippingConfig.isDepthTestEnabled != enabled) {
                scene.panelClippingConfig = PanelClippingConfig(isDepthTestEnabled = enabled)
                Log.i(TAG, "Panel depth testing turned ${if (enabled) "on" else "off"} ($why)")
            }
        } catch (e: Exception) {
            Log.w(TAG, "Setting panel depth testing failed: ${e.message}")
        }
    }

    private fun modelHost(): ModelHost {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        val context = appContext
            ?: throw FlutterError(XrErrorCodes.ACTIVITY_DETACHED, "The plugin is not attached.")
        val assets = flutterAssets
        return models ?: ModelHost(
            current,
            context,
            { key -> assets?.getAssetFilePathByName(key) ?: "flutter_assets/$key" },
            ::sendModelEvent,
        ).also { models = it }
    }

    private fun audioHost(): AudioHost {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        val context = appContext
            ?: throw FlutterError(XrErrorCodes.ACTIVITY_DETACHED, "The plugin is not attached.")
        val assets = flutterAssets
        return audio ?: AudioHost(current, context) { key -> assets?.getAssetFilePathByName(key) ?: "flutter_assets/$key" }
            .also { audio = it }
    }

    private fun trackingHost(): TrackingHost {
        XrCapabilityProbe.requestError(features, activity != null, sessionState)?.let { throw it }
        val current = session
            ?: throw FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        return tracking ?: TrackingHost(current) { onMarkerShown() }.also { tracking = it }
    }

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
