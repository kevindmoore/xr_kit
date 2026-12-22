package com.mastertechsoftware.xr_kit

import android.app.Activity
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.widget.TextView
import androidx.xr.arcore.Anchor
import androidx.xr.arcore.AnchorCreateResourcesExhausted
import androidx.xr.arcore.AnchorCreateSuccess
import androidx.xr.arcore.AnchorCreateTrackingUnavailable
import androidx.xr.arcore.AnchorInvalidUuidException
import androidx.xr.arcore.ArDevice
import androidx.xr.arcore.Hand
import androidx.xr.arcore.HandJointType
import androidx.xr.arcore.hitTest
import androidx.xr.arcore.Plane
import androidx.xr.arcore.PlaneLabel
import androidx.xr.arcore.PlaneType
import androidx.xr.arcore.QrCode
import androidx.xr.arcore.TrackingState
import androidx.xr.runtime.AnchorPersistenceMode
import androidx.xr.runtime.Config
import androidx.xr.runtime.DeviceTrackingMode
import androidx.xr.runtime.HandTrackingMode
import androidx.xr.runtime.PlaneTrackingMode
import androidx.xr.runtime.QrCodeTrackingMode
import androidx.xr.runtime.Session
import androidx.xr.runtime.SessionConfigureSuccess
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Quaternion
import androidx.xr.runtime.math.Ray
import androidx.xr.runtime.math.IntSize2d
import androidx.xr.runtime.math.Vector3
import androidx.xr.scenecore.AnchorSpace
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.PanelEntity
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Head pose and anchors through ARCore for Jetpack XR (plan section 5,
 * poses and anchors). One instance per session: [close] detaches every
 * anchor, and the plugin makes a new host for each session.
 *
 * Poses are in the session's perception space: meters, +x right, +y up,
 * -z forward, origin wherever tracking started.
 */
internal class TrackingHost(
    private val session: Session,
    /** Called each time a marker panel is shown; the plugin decides on depth testing. */
    private val onMarkerShown: () -> Unit = {},
) {

    /**
     * An anchor plus the SceneCore entities that follow it: its
     * [AnchorSpace] (made on first use, by a marker or a sound) and any
     * children such as the marker panel. Children are disposed first.
     */
    private class Placed(val anchor: Anchor) {
        var space: AnchorSpace? = null

        /** Its id on the device, once persisted or when restored. */
        var persistentId: String? = null
        val children = mutableListOf<Entity>()
    }

    private val anchors = LinkedHashMap<String, Placed>()
    private var deviceTrackingOn = false
    private var handTrackingOn = false
    private var planeTrackingOn = false
    private var qrTrackingOn = false
    private var persistenceOn = false

    /** Stable ids for the QR codes seen so far. */
    private val qrIds = HashMap<QrCode, String>()

    /** Stable ids for the planes seen so far. */
    private val planeIds = HashMap<Plane, String>()

    suspend fun headPose(): TrackedPoseMessage {
        val state = startDeviceTracking().state.value
        return TrackedPoseMessage(toMessage(state.devicePose), toMessage(state.trackingState))
    }

    /**
     * Turns on device tracking once and waits briefly for the first real
     * pose. Until then the session has no frame, and Anchor.create fails
     * with XR_ERROR_TIME_INVALID (seen on the Aura when an anchor was the
     * first tracking call).
     */
    private suspend fun startDeviceTracking(): ArDevice {
        val firstRead = !deviceTrackingOn
        if (firstRead) {
            configure("Head tracking") {
                it.setDeviceTracking(DeviceTrackingMode.LAST_KNOWN)
            }
            deviceTrackingOn = true
        }
        // Only after device tracking is configured: getInstance can throw
        // before that.
        val device = try {
            ArDevice.getInstance(session)
        } catch (e: SecurityException) {
            throw permissionError("Head pose", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Head pose is unavailable: ${e.message}")
        }
        if (firstRead) {
            // Right after tracking is turned on the device reports STOPPED
            // with a zero pose (seen on the Aura). Wait briefly for the first
            // real pose so callers don't place things relative to the origin.
            withTimeoutOrNull(FIRST_POSE_TIMEOUT_MS) {
                device.state.first { it.trackingState == TrackingState.TRACKING }
            }
        }
        return device
    }

    fun hand(side: HandSideMessage): HandMessage {
        if (!handTrackingOn) {
            configure("Hand tracking") { it.setHandTracking(HandTrackingMode.BOTH) }
            handTrackingOn = true
        }
        val hand = try {
            when (side) {
                HandSideMessage.LEFT -> Hand.left(session)
                HandSideMessage.RIGHT -> Hand.right(session)
            }
        } catch (e: SecurityException) {
            throw permissionError("Hand tracking", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Hand tracking is unavailable: ${e.message}")
        } ?: return HandMessage(side, TrackingStateMessage.STOPPED, emptyList())
        val state = hand.state.value
        return HandMessage(side, toMessage(state.trackingState), flattenJoints(state.handJoints))
    }

    /**
     * Real surfaces along a ray, nearest first. Plane detection must be on
     * for there to be anything to hit, so the first call turns it on.
     */
    fun hitTest(origin: Vector3, direction: Vector3): List<HitMessage> {
        ensurePlaneTracking()
        val hits = try {
            hitTest(session, Ray(origin, direction))
        } catch (e: SecurityException) {
            throw permissionError("Hit testing", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Hit testing is unavailable: ${e.message}")
        }
        return hits.sortedBy { it.distance }.map { hit ->
            HitMessage(
                pose = toMessage(hit.hitPose),
                distance = hit.distance.toDouble(),
                planeId = (hit.trackable as? Plane)?.let { planeIds.getOrPut(it) { UUID.randomUUID().toString() } },
            )
        }
    }

    /**
     * QR codes in view. The first call turns QR detection on (tracking
     * moving codes where the device can, else still ones) and waits
     * briefly for a first code.
     */
    suspend fun qrCodes(): List<QrCodeMessage> {
        val firstRead = !qrTrackingOn
        if (firstRead) {
            try {
                configure("QR codes (moving)") { it.setQrCodeTracking(QrCodeTrackingMode.DYNAMIC) }
            } catch (e: FlutterError) {
                if (e.code != XrErrorCodes.UNSUPPORTED) throw e
                configure("QR codes") { it.setQrCodeTracking(QrCodeTrackingMode.STATIC) }
            }
            qrTrackingOn = true
        }
        val flow = try {
            QrCode.subscribe(session)
        } catch (e: SecurityException) {
            throw permissionError("QR detection", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "QR detection is unavailable: ${e.message}")
        }
        if (firstRead) {
            withTimeoutOrNull(FIRST_QR_TIMEOUT_MS) { flow.first { it.isNotEmpty() } }
        }
        val current = flow.value
        qrIds.keys.retainAll(current.toSet())
        return current.map { code ->
            val state = code.state.value
            QrCodeMessage(
                id = qrIds.getOrPut(code) { UUID.randomUUID().toString() },
                data = state.data,
                centerPose = toMessage(state.centerPose),
                width = state.extents.width.toDouble(),
                height = state.extents.height.toDouble(),
                trackingState = toMessage(state.trackingState),
            )
        }
    }

    /** Turns plane detection on, if it isn't yet. Panels pinned to surfaces need it too. */
    fun ensurePlaneTracking() {
        if (planeTrackingOn) return
        configure("Plane detection") { it.setPlaneTracking(PlaneTrackingMode.HORIZONTAL_AND_VERTICAL) }
        planeTrackingOn = true
    }

    /**
     * Detected surfaces, without those merged into a larger one
     * (`subsumedBy`). The first call turns on plane detection and waits
     * briefly for a first result.
     */
    suspend fun planes(): List<PlaneMessage> {
        val firstRead = !planeTrackingOn
        ensurePlaneTracking()
        val flow = try {
            Plane.subscribe(session)
        } catch (e: SecurityException) {
            throw permissionError("Plane detection", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Plane detection is unavailable: ${e.message}")
        }
        if (firstRead) {
            withTimeoutOrNull(FIRST_PLANES_TIMEOUT_MS) { flow.first { it.isNotEmpty() } }
        }
        val current = flow.value
        planeIds.keys.retainAll(current.toSet())
        return current.mapNotNull { plane ->
            val state = plane.state.value
            if (state.subsumedBy != null) return@mapNotNull null
            val polygon = ArrayList<Double>(state.vertices.size * 2)
            for (v in state.vertices) {
                polygon += v.x.toDouble()
                polygon += v.y.toDouble()
            }
            PlaneMessage(
                id = planeIds.getOrPut(plane) { UUID.randomUUID().toString() },
                type = when (plane.type) {
                    PlaneType.HORIZONTAL_UPWARD_FACING -> PlaneTypeMessage.HORIZONTAL_UP
                    PlaneType.HORIZONTAL_DOWNWARD_FACING -> PlaneTypeMessage.HORIZONTAL_DOWN
                    else -> PlaneTypeMessage.VERTICAL
                },
                label = when (state.label) {
                    PlaneLabel.WALL -> PlaneLabelMessage.WALL
                    PlaneLabel.FLOOR -> PlaneLabelMessage.FLOOR
                    PlaneLabel.CEILING -> PlaneLabelMessage.CEILING
                    PlaneLabel.TABLE -> PlaneLabelMessage.TABLE
                    else -> PlaneLabelMessage.UNKNOWN
                },
                centerPose = toMessage(state.centerPose),
                width = state.extents.width.toDouble(),
                depth = state.extents.height.toDouble(),
                polygon = polygon,
                trackingState = toMessage(state.trackingState),
            )
        }
    }

    suspend fun createAnchor(activity: Activity?, pose: PoseMessage, label: String?, persist: Boolean = false): AnchorMessage {
        if (persist) ensurePersistence()
        startDeviceTracking()
        val result = try {
            Anchor.create(session, fromMessage(pose))
        } catch (e: SecurityException) {
            throw permissionError("Creating an anchor", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Creating an anchor failed: ${e.message}")
        }
        val anchor = when (result) {
            is AnchorCreateSuccess -> result.anchor
            is AnchorCreateTrackingUnavailable ->
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Tracking is unavailable, so no anchor was created. Try again once the device is tracking.")
            is AnchorCreateResourcesExhausted ->
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Too many anchors; detach some first.")
            else ->
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Creating an anchor failed: ${result.javaClass.simpleName}.")
        }
        val id = UUID.randomUUID().toString()
        val placed = Placed(anchor)
        anchors[id] = placed
        if (persist) {
            placed.persistentId = try {
                withTimeout(PERSIST_TIMEOUT_MS) { anchor.persist() }.toString()
            } catch (e: TimeoutCancellationException) {
                detach(id)
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Saving the anchor took over ${PERSIST_TIMEOUT_MS / 1000} s; try again once tracking is steady.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                detach(id)
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Saving the anchor failed: ${e.message}")
            }
        }
        val marked = label != null && activity != null && showMarker(activity, placed, id, label)
        Log.i(TAG, "Anchor $id created (${anchors.size} open${if (marked) ", with marker" else ""}${placed.persistentId?.let { ", saved as $it" } ?: ""})")
        return anchorMessage(id, placed)
    }

    /**
     * Loads saved anchor [persistentId] and waits up to [timeoutMs] for it
     * to track. Null when nothing is saved under that id, or when the
     * device doesn't recognise the place in time (the anchor is released).
     */
    suspend fun restoreAnchor(persistentId: String, timeoutMs: Long): AnchorMessage? {
        ensurePersistence()
        val uuid = try {
            UUID.fromString(persistentId)
        } catch (e: IllegalArgumentException) {
            throw FlutterError(XrErrorCodes.NOT_FOUND, "\"$persistentId\" is not an anchor id.")
        }
        anchors.entries.firstOrNull { it.value.persistentId == persistentId }?.let {
            return anchorMessage(it.key, it.value)
        }
        val result = try {
            Anchor.load(session, uuid)
        } catch (e: AnchorInvalidUuidException) {
            Log.i(TAG, "No saved anchor $persistentId")
            return null
        } catch (e: SecurityException) {
            throw permissionError("Restoring an anchor", e)
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Restoring an anchor failed: ${e.message}")
        }
        val anchor = (result as? AnchorCreateSuccess)?.anchor ?: run {
            Log.i(TAG, "Restoring anchor $persistentId failed: ${result.javaClass.simpleName}")
            return null
        }
        val started = System.nanoTime()
        val tracking = withTimeoutOrNull(timeoutMs) {
            anchor.state.first { it.trackingState == TrackingState.TRACKING }
        } != null
        val waited = (System.nanoTime() - started) / 1_000_000
        if (!tracking) {
            Log.i(TAG, "Anchor $persistentId loaded but not recognised within $timeoutMs ms (${anchor.state.value.trackingState}); released")
            try {
                anchor.detach()
            } catch (e: Exception) {
                Log.w(TAG, "Releasing anchor $persistentId failed", e)
            }
            return null
        }
        val id = UUID.randomUUID().toString()
        val placed = Placed(anchor).also { it.persistentId = persistentId }
        anchors[id] = placed
        Log.i(TAG, "Anchor $persistentId restored as $id, tracking after $waited ms")
        return anchorMessage(id, placed)
    }

    fun unpersistAnchor(persistentId: String) {
        ensurePersistence()
        val uuid = try {
            UUID.fromString(persistentId)
        } catch (e: IllegalArgumentException) {
            throw FlutterError(XrErrorCodes.NOT_FOUND, "\"$persistentId\" is not an anchor id.")
        }
        try {
            Anchor.unpersist(session, uuid)
        } catch (e: AnchorInvalidUuidException) {
            throw FlutterError(XrErrorCodes.NOT_FOUND, "No saved anchor $persistentId.")
        } catch (e: SecurityException) {
            throw permissionError("Deleting a saved anchor", e)
        }
        anchors.values.filter { it.persistentId == persistentId }.forEach { it.persistentId = null }
        Log.i(TAG, "Saved anchor $persistentId deleted")
    }

    fun persistedAnchorIds(): List<String> {
        ensurePersistence()
        return try {
            Anchor.getPersistedAnchorUuids(session).map { it.toString() }
        } catch (e: SecurityException) {
            throw permissionError("Listing saved anchors", e)
        }
    }

    private fun ensurePersistence() {
        if (persistenceOn) return
        configure("Anchor persistence") { it.setAnchorPersistence(AnchorPersistenceMode.LOCAL) }
        persistenceOn = true
    }

    /**
     * The SceneCore entity that follows anchor [id], for attaching things
     * such as sounds. Null when there is no such anchor.
     */
    fun anchorEntity(id: String): Entity? = anchors[id]?.let { spaceFor(it) }

    private fun spaceFor(placed: Placed): AnchorSpace =
        placed.space ?: AnchorSpace.create(session, placed.anchor).also { placed.space = it }

    /**
     * A small native label panel that follows [anchor] through
     * SceneCore's [AnchorSpace]. A marker failing to show doesn't fail the
     * anchor; it is logged and the anchor is returned without one.
     */
    private fun showMarker(activity: Activity, placed: Placed, id: String, label: String): Boolean {
        return try {
            val space = spaceFor(placed)
            val text = TextView(activity).apply {
                this.text = label
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
                background = GradientDrawable().apply {
                    setColor(Color.rgb(48, 63, 159))
                    cornerRadius = 32f
                }
            }
            // Identity pose: the panel faces back along the anchor's -z,
            // toward a user who placed it while looking forward.
            val panel = PanelEntity.create(session, text, IntSize2d(MARKER_W, MARKER_H), "xr_kit_anchor_$id", Pose(), space)
            placed.children += panel
            onMarkerShown()
            true
        } catch (e: Exception) {
            Log.w(TAG, "Showing a marker for anchor $id failed", e)
            false
        }
    }

    fun anchor(id: String): AnchorMessage? = anchors[id]?.let { anchorMessage(id, it) }

    /** Detaches anchor [id], or every anchor when [id] is null. */
    fun detach(id: String? = null) {
        val ids = if (id == null) anchors.keys.toList() else listOf(id)
        for (key in ids) {
            val placed = anchors.remove(key) ?: continue
            for (entity in placed.children + listOfNotNull(placed.space)) {
                try {
                    entity.dispose()
                } catch (e: Exception) {
                    Log.w(TAG, "Disposing an entity of anchor $key failed", e)
                }
            }
            try {
                placed.anchor.detach()
            } catch (e: Exception) {
                Log.w(TAG, "Detaching anchor $key failed", e)
            }
        }
    }

    fun close() = detach()

    private fun anchorMessage(id: String, placed: Placed): AnchorMessage {
        val state = placed.anchor.state.value
        return AnchorMessage(id, toMessage(state.pose), toMessage(state.trackingState), placed.persistentId)
    }

    private fun configure(label: String, change: (Config.Builder) -> Unit) {
        val config = Config.Builder(session.config).also(change).build()
        val result = try {
            session.configure(config)
        } catch (e: SecurityException) {
            throw permissionError(label, e)
        } catch (e: UnsupportedOperationException) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "$label is not supported on this device: ${e.message}")
        } catch (e: IllegalStateException) {
            throw FlutterError(XrErrorCodes.SESSION_LOST, "$label: the session rejected the configuration: ${e.message}")
        }
        if (result !is SessionConfigureSuccess) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "$label could not be turned on: ${result.javaClass.simpleName}.")
        }
        Log.i(TAG, "$label on")
    }

    private fun permissionError(label: String, e: SecurityException) = FlutterError(
        XrErrorCodes.PERMISSION_DENIED,
        "$label needs a runtime permission (requestPermission): ${e.message}",
    )

    internal companion object {
        const val TAG = "XrKit"
        const val FIRST_POSE_TIMEOUT_MS = 2_000L
        const val FIRST_PLANES_TIMEOUT_MS = 3_000L
        const val FIRST_QR_TIMEOUT_MS = 2_000L
        const val PERSIST_TIMEOUT_MS = 10_000L
        const val MARKER_W = 360
        const val MARKER_H = 140

        fun toMessage(pose: Pose) = PoseMessage(
            pose.translation.x.toDouble(),
            pose.translation.y.toDouble(),
            pose.translation.z.toDouble(),
            pose.rotation.x.toDouble(),
            pose.rotation.y.toDouble(),
            pose.rotation.z.toDouble(),
            pose.rotation.w.toDouble(),
        )

        fun fromMessage(m: PoseMessage) = Pose(
            Vector3(m.px.toFloat(), m.py.toFloat(), m.pz.toFloat()),
            Quaternion(m.qx.toFloat(), m.qy.toFloat(), m.qz.toFloat(), m.qw.toFloat()),
        )

        /**
         * Joint poses as 7 numbers each in [HandJointType] order, or empty
         * when any joint is missing (the hand isn't tracked).
         */
        fun flattenJoints(joints: Map<HandJointType, Pose>): List<Double> {
            val out = ArrayList<Double>(HandJointType.entries.size * 7)
            for (type in HandJointType.entries) {
                val p = joints[type] ?: return emptyList()
                out += p.translation.x.toDouble()
                out += p.translation.y.toDouble()
                out += p.translation.z.toDouble()
                out += p.rotation.x.toDouble()
                out += p.rotation.y.toDouble()
                out += p.rotation.z.toDouble()
                out += p.rotation.w.toDouble()
            }
            return out
        }

        fun toMessage(state: TrackingState): TrackingStateMessage = when (state) {
            TrackingState.TRACKING -> TrackingStateMessage.TRACKING
            TrackingState.PAUSED -> TrackingStateMessage.PAUSED
            else -> TrackingStateMessage.STOPPED
        }
    }
}
