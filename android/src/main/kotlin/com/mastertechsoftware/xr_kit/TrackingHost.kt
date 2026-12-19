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
import androidx.xr.arcore.ArDevice
import androidx.xr.arcore.Hand
import androidx.xr.arcore.HandJointType
import androidx.xr.arcore.Plane
import androidx.xr.arcore.PlaneLabel
import androidx.xr.arcore.PlaneType
import androidx.xr.arcore.TrackingState
import androidx.xr.runtime.Config
import androidx.xr.runtime.DeviceTrackingMode
import androidx.xr.runtime.HandTrackingMode
import androidx.xr.runtime.PlaneTrackingMode
import androidx.xr.runtime.Session
import androidx.xr.runtime.SessionConfigureSuccess
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Quaternion
import androidx.xr.runtime.math.IntSize2d
import androidx.xr.runtime.math.Vector3
import androidx.xr.scenecore.AnchorSpace
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.PanelEntity
import java.util.UUID
import kotlinx.coroutines.flow.first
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
        val children = mutableListOf<Entity>()
    }

    private val anchors = LinkedHashMap<String, Placed>()
    private var deviceTrackingOn = false
    private var handTrackingOn = false
    private var planeTrackingOn = false

    /** Stable ids for the planes seen so far. */
    private val planeIds = HashMap<Plane, String>()

    suspend fun headPose(): TrackedPoseMessage {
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
        val state = device.state.value
        return TrackedPoseMessage(toMessage(state.devicePose), toMessage(state.trackingState))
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
     * Detected surfaces, without those merged into a larger one
     * (`subsumedBy`). The first call turns on plane detection and waits
     * briefly for a first result.
     */
    suspend fun planes(): List<PlaneMessage> {
        val firstRead = !planeTrackingOn
        if (firstRead) {
            configure("Plane detection") { it.setPlaneTracking(PlaneTrackingMode.HORIZONTAL_AND_VERTICAL) }
            planeTrackingOn = true
        }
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

    fun createAnchor(activity: Activity?, pose: PoseMessage, label: String?): AnchorMessage {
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
        val marked = label != null && activity != null && showMarker(activity, placed, id, label)
        Log.i(TAG, "Anchor $id created (${anchors.size} open${if (marked) ", with marker" else ""})")
        return anchorMessage(id, anchor)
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

    fun anchor(id: String): AnchorMessage? = anchors[id]?.let { anchorMessage(id, it.anchor) }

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

    private fun anchorMessage(id: String, anchor: Anchor): AnchorMessage {
        val state = anchor.state.value
        return AnchorMessage(id, toMessage(state.pose), toMessage(state.trackingState))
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
