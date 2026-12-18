package com.mastertechsoftware.xr_kit

import android.content.pm.ActivityInfo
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
