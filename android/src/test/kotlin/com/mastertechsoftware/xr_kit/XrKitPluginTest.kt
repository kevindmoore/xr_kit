package com.mastertechsoftware.xr_kit

import android.content.pm.ActivityInfo
import androidx.xr.arcore.HandJointType
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Quaternion
import androidx.xr.runtime.math.Vector3
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/*
 * Run from example/android with: ./gradlew :xr_kit:testDebugUnitTest
 */
internal class XrCapabilityProbeTest {
    private val phone = XrFeatures.NONE
    private val headset = XrFeatures(spatialApiVersion = 1, openXrVersion = 0x10001)
    private val home = XrSessionState.Active(spatialUiEnabled = false)
    private val full = XrSessionState.Active(spatialUiEnabled = true)

    private fun snap(
        features: XrFeatures,
        session: XrSessionState,
        attached: Boolean = true,
    ) = XrCapabilityProbe.snapshot(features, attached, session, sdkInt = 34, deviceModel = "Test")

    @Test
    fun phoneReportsUnavailable() {
        val caps = snap(phone, XrSessionState.None)

        assertFalse(caps.spatialApiSupported)
        assertFalse(caps.openXrSupported)
        assertEquals(0L, caps.spatialApiVersion)
        assertEquals(SpaceModeMessage.UNAVAILABLE, caps.spaceMode)
        assertFalse(caps.canRequestFullSpace)
        assertFalse(caps.canRequestHomeSpace)
        assertEquals(XrKitPlugin.SCHEMA_VERSION, caps.schemaVersion)
    }

    @Test
    fun homeSpaceCanRequestFullSpace() {
        val caps = snap(headset, home)

        assertTrue(caps.spatialApiSupported)
        assertEquals(0x10001L, caps.openXrVersion)
        assertEquals(SpaceModeMessage.HOME, caps.spaceMode)
        assertTrue(caps.canRequestFullSpace)
        assertFalse(caps.canRequestHomeSpace)
    }

    @Test
    fun fullSpaceCanRequestHomeSpace() {
        val caps = snap(headset, full)

        assertEquals(SpaceModeMessage.FULL, caps.spaceMode)
        assertFalse(caps.canRequestFullSpace)
        assertTrue(caps.canRequestHomeSpace)
    }

    @Test
    fun noSessionIsUnknownAndCannotRequest() {
        val caps = snap(headset, XrSessionState.None, attached = false)

        assertEquals(SpaceModeMessage.UNKNOWN, caps.spaceMode)
        assertFalse(caps.canRequestFullSpace)
        assertFalse(caps.canRequestHomeSpace)
    }

    @Test
    fun failedSessionReportsReason() {
        val caps = snap(headset, XrSessionState.Failed("apk missing"))

        assertEquals(SpaceModeMessage.UNKNOWN, caps.spaceMode)
        assertEquals("apk missing", caps.sessionMessage)
        assertNull(snap(headset, home).sessionMessage)
    }

    @Test
    fun snapshotsCompareByValue() {
        assertEquals(snap(headset, home), snap(headset, home))
        assertTrue(snap(headset, home) != snap(headset, full))
    }

    @Test
    fun requestErrorsAreTyped() {
        fun code(f: XrFeatures, attached: Boolean, s: XrSessionState) =
            XrCapabilityProbe.requestError(f, attached, s)?.code

        assertEquals(XrErrorCodes.UNSUPPORTED, code(phone, true, XrSessionState.None))
        assertEquals(XrErrorCodes.ACTIVITY_DETACHED, code(headset, false, XrSessionState.None))
        assertEquals(XrErrorCodes.SESSION_LOST, code(headset, true, XrSessionState.None))
        assertEquals(XrErrorCodes.UNSUPPORTED, code(headset, true, XrSessionState.Failed("x")))
        assertNull(code(headset, true, home))
        assertNull(code(headset, true, full))
    }

    @Test
    fun placesSecondaryPanelAgainstEachEdge() {
        // Main panel 1.0 x 0.6 m, secondary 0.4 x 0.2 m; 0.05 m gap at the
        // sides, 0.15 m above and below to leave room for the move bars.
        fun check(p: PanelPlacementMessage, x: Float, y: Float) {
            val (ax, ay) = SecondaryPanelHost.edgeOffset(p, 1.0f, 0.6f, 0.4f, 0.2f)
            assertEquals(x, ax, 1e-5f, "$p x")
            assertEquals(y, ay, 1e-5f, "$p y")
        }
        check(PanelPlacementMessage.RIGHT, 0.75f, 0f)
        check(PanelPlacementMessage.LEFT, -0.75f, 0f)
        check(PanelPlacementMessage.ABOVE, 0f, 0.55f)
        check(PanelPlacementMessage.BELOW, 0f, -0.55f)
    }

    @Test
    fun closingPanelsThatAreNotOpenIsANoOp() {
        val host = SecondaryPanelHost()
        host.close("missing")
        host.close()
        assertEquals(0, host.openCount)
        assertTrue(!host.isOpen)
        assertEquals(4, SecondaryPanelHost.MAX_PANELS)
    }

    @Test
    fun posesRoundTripThroughMessages() {
        val m = PoseMessage(1.0, 2.0, -3.0, 0.0, 0.70710677, 0.0, 0.70710677)
        val back = TrackingHost.toMessage(TrackingHost.fromMessage(m))
        listOf(
            m.px to back.px, m.py to back.py, m.pz to back.pz,
            m.qx to back.qx, m.qy to back.qy, m.qz to back.qz, m.qw to back.qw,
        ).forEach { (want, got) -> assertEquals(want, got, 1e-5) }
        assertEquals(TrackingStateMessage.TRACKING, TrackingHost.toMessage(androidx.xr.arcore.TrackingState.TRACKING))
        assertEquals(TrackingStateMessage.PAUSED, TrackingHost.toMessage(androidx.xr.arcore.TrackingState.PAUSED))
        assertEquals(TrackingStateMessage.STOPPED, TrackingHost.toMessage(androidx.xr.arcore.TrackingState.STOPPED))
    }

    @Test
    fun flattensHandJointsInTypeOrder() {
        val joints = HandJointType.entries.associateWith { type ->
            Pose(Vector3(type.ordinal.toFloat(), 0f, 0f), Quaternion(0f, 0f, 0f, 1f))
        }
        val flat = TrackingHost.flattenJoints(joints)
        assertEquals(26 * 7, flat.size)
        assertEquals(HandJointType.INDEX_TIP.ordinal.toDouble(), flat[HandJointType.INDEX_TIP.ordinal * 7], 1e-6)
        assertEquals(1.0, flat[6], 1e-6)
        // A missing joint means the hand isn't tracked.
        assertTrue(TrackingHost.flattenJoints(joints - HandJointType.WRIST).isEmpty())
    }

    @Test
    fun mapsPermissionsToAndroidNames() {
        assertEquals("android.permission.HEAD_TRACKING", XrKitPlugin.permissionName(XrPermissionMessage.HEAD_TRACKING))
        assertEquals(
            "android.permission.SCENE_UNDERSTANDING_COARSE",
            XrKitPlugin.permissionName(XrPermissionMessage.SCENE_UNDERSTANDING),
        )
        assertEquals("android.permission.HAND_TRACKING", XrKitPlugin.permissionName(XrPermissionMessage.HAND_TRACKING))
    }

    @Test
    fun reportsMissingConfigChanges() {
        // Flutter template: handles keyboard, screen size, density, uiMode etc.
        val template = ActivityInfo.CONFIG_ORIENTATION or ActivityInfo.CONFIG_KEYBOARD or
            ActivityInfo.CONFIG_KEYBOARD_HIDDEN or ActivityInfo.CONFIG_SCREEN_SIZE or
            ActivityInfo.CONFIG_DENSITY or ActivityInfo.CONFIG_UI_MODE
        assertEquals(
            listOf("touchscreen", "navigation", "colorMode"),
            XrCapabilityProbe.missingConfigChanges(template),
        )
        val fixed = template or ActivityInfo.CONFIG_TOUCHSCREEN or
            ActivityInfo.CONFIG_NAVIGATION or ActivityInfo.CONFIG_COLOR_MODE
        assertTrue(XrCapabilityProbe.missingConfigChanges(fixed).isEmpty())
    }
}
