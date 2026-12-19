package com.mastertechsoftware.xr_kit

import android.content.pm.ActivityInfo
import android.content.pm.PackageManager

/** System features read once per process; they cannot change at runtime. */
internal data class XrFeatures(
    val spatialApiVersion: Int?,
    val openXrVersion: Int?,
) {
    val spatialApiSupported: Boolean get() = spatialApiVersion != null
    val openXrSupported: Boolean get() = openXrVersion != null

    companion object {
        val NONE = XrFeatures(spatialApiVersion = null, openXrVersion = null)
    }
}

/** State of the Jetpack XR session owned by the plugin. */
internal sealed interface XrSessionState {
    /** No session: not an XR device, or no Activity attached. */
    data object None : XrSessionState

    /** Session running. [spatialUiEnabled] is true only in Full Space. */
    data class Active(val spatialUiEnabled: Boolean) : XrSessionState

    /** Session creation failed on a spatial device. */
    data class Failed(val reason: String) : XrSessionState
}

internal object XrCapabilityProbe {
    /** PackageManager.FEATURE_XR_API_SPATIAL, declared here to avoid an SDK level dependency. */
    const val FEATURE_XR_API_SPATIAL = "android.software.xr.api.spatial"

    /** PackageManager.FEATURE_XR_API_OPENXR. */
    const val FEATURE_XR_API_OPENXR = "android.software.xr.api.openxr"

    fun readFeatures(packageManager: PackageManager): XrFeatures {
        var spatial: Int? = null
        var openXr: Int? = null
        for (feature in packageManager.systemAvailableFeatures) {
            when (feature.name) {
                FEATURE_XR_API_SPATIAL -> spatial = feature.version
                FEATURE_XR_API_OPENXR -> openXr = feature.version
            }
        }
        return XrFeatures(spatialApiVersion = spatial, openXrVersion = openXr)
    }

    /**
     * `configChanges` values an XR app must handle itself. Without them,
     * XR input changes (entering Full Space, putting the glasses on)
     * recreate the Activity, which destroys the Flutter engine and its state.
     */
    private val REQUIRED_CONFIG_CHANGES = linkedMapOf(
        ActivityInfo.CONFIG_TOUCHSCREEN to "touchscreen",
        ActivityInfo.CONFIG_NAVIGATION to "navigation",
        ActivityInfo.CONFIG_COLOR_MODE to "colorMode",
    )

    /** Names from [REQUIRED_CONFIG_CHANGES] missing from [configChanges]. */
    fun missingConfigChanges(configChanges: Int): List<String> =
        REQUIRED_CONFIG_CHANGES.filterKeys { configChanges and it == 0 }.values.toList()

    /** Builds the snapshot sent to Dart. */
    fun snapshot(
        features: XrFeatures,
        activityAttached: Boolean,
        session: XrSessionState,
        sdkInt: Int,
        deviceModel: String,
    ): CapabilitiesMessage {
        val active = session as? XrSessionState.Active
        val spaceMode = when {
            !features.spatialApiSupported -> SpaceModeMessage.UNAVAILABLE
            active == null -> SpaceModeMessage.UNKNOWN
            active.spatialUiEnabled -> SpaceModeMessage.FULL
            else -> SpaceModeMessage.HOME
        }
        return CapabilitiesMessage(
            schemaVersion = XrKitPlugin.SCHEMA_VERSION,
            spatialApiSupported = features.spatialApiSupported,
            spatialApiVersion = (features.spatialApiVersion ?: 0).toLong(),
            openXrSupported = features.openXrSupported,
            openXrVersion = (features.openXrVersion ?: 0).toLong(),
            activityAttached = activityAttached,
            spaceMode = spaceMode,
            canRequestFullSpace = activityAttached && spaceMode == SpaceModeMessage.HOME,
            canRequestHomeSpace = activityAttached && spaceMode == SpaceModeMessage.FULL,
            sdkInt = sdkInt.toLong(),
            deviceModel = deviceModel,
            sessionMessage = (session as? XrSessionState.Failed)?.reason,
        )
    }

    /**
     * Error for a space request in the current state, or null if it may proceed.
     * Requesting the mode the app is already in is allowed and does nothing.
     */
    fun requestError(
        features: XrFeatures,
        activityAttached: Boolean,
        session: XrSessionState,
    ): FlutterError? = when {
        !features.spatialApiSupported ->
            FlutterError(XrErrorCodes.UNSUPPORTED, "This device does not support Android XR spatial APIs.")
        !activityAttached ->
            FlutterError(XrErrorCodes.ACTIVITY_DETACHED, "No Activity is attached to the Flutter engine.")
        session is XrSessionState.Failed ->
            FlutterError(XrErrorCodes.UNSUPPORTED, "XR session unavailable: ${session.reason}")
        session is XrSessionState.None ->
            FlutterError(XrErrorCodes.SESSION_LOST, "The XR session is not running.")
        else -> null
    }
}

/** Error codes shared with Dart's XrErrorCode. Keep the strings in sync. */
internal object XrErrorCodes {
    const val UNSUPPORTED = "unsupported"
    const val PERMISSION_DENIED = "permissionDenied"
    const val ACTIVITY_DETACHED = "activityDetached"
    const val SESSION_LOST = "sessionLost"
    const val NOT_FOUND = "notFound"
}
