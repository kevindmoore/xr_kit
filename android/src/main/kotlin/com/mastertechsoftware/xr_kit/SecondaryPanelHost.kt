package com.mastertechsoftware.xr_kit

import android.app.Activity
import android.os.SystemClock
import android.util.Log
import androidx.xr.runtime.Session
import androidx.xr.runtime.math.IntSize2d
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Vector3
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.MovableComponent
import androidx.xr.scenecore.PanelEntity
import androidx.xr.scenecore.scene
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout

/**
 * Experimental (plan row 06): extra Flutter surfaces, each in its own panel
 * and keyed by a caller-chosen id. Up to [MAX_PANELS] at once.
 *
 * The panel runs a separate Dart entrypoint in a second engine, so it has
 * its own widget tree, state and focus. Engines come from one
 * [FlutterEngineGroup] so they share the compiled Dart code.
 */
internal class SecondaryPanelHost {

    private class Open(
        val engine: FlutterEngine,
        val view: FlutterView,
        val entity: PanelEntity,
        val parent: PanelParentMessage,
        val anchorId: String?,
        /** The main panel or the activity space, per [parent]; poses are reported in it. */
        val frame: Entity,
    ) {
        /**
         * Where the panel is in [frame], even after the system has pinned
         * it to a surface (which reparents it).
         */
        fun poseInFrame(): Pose = entity.transformPoseTo(Pose(), frame)
    }

    /** A remembered pose and the frame it is in. */
    private class LastPose(val pose: Pose, val parent: PanelParentMessage, val anchorId: String?)

    private var group: FlutterEngineGroup? = null
    private val open = LinkedHashMap<String, Open>()

    /**
     * Where each panel was when it last closed, relative to the main panel.
     * Kept for the life of the plugin (not saved), so reopening an id puts
     * the panel back where the user left it.
     */
    private val lastPoses = HashMap<String, LastPose>()

    val isOpen: Boolean get() = open.isNotEmpty()

    val openCount: Int get() = open.size

    suspend fun open(
        id: String,
        activity: Activity,
        session: Session,
        entrypoint: String,
        libraryUri: String?,
        renderMode: PanelRenderModeMessage,
        placement: PanelPlacementMessage,
        widthPx: Int,
        heightPx: Int,
        pose: Pose? = null,
        restoreLastPose: Boolean = true,
        pinToSurfaces: Boolean = false,
        parent: PanelParentMessage = PanelParentMessage.MAIN_PANEL,
        anchorId: String? = null,
        /** The entity that follows anchor [anchorId], or null when there is none. */
        anchorEntity: (String) -> Entity? = { null },
    ): SecondaryPanelMessage {
        if (widthPx !in MIN_PX..MAX_PX || heightPx !in MIN_PX..MAX_PX) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Panel size must be $MIN_PX..$MAX_PX px per side; got ${widthPx}x$heightPx.")
        }
        if (id.isBlank()) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Panel id must not be blank.")
        }
        close(id)
        val main = session.scene.mainPanelEntity
        val frame: Entity = frameFor(session, parent, anchorId, anchorEntity)
            ?: throw FlutterError(XrErrorCodes.NOT_FOUND, if (anchorId == null) "Attaching a panel to an anchor needs an anchorId." else "No anchor \"$anchorId\" (detached, or from an earlier session).")
        val startPose = pose ?: if (restoreLastPose) lastPoses[id]?.let { remembered(it, frame, session, anchorEntity) } else null
        if (open.size >= MAX_PANELS) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "At most $MAX_PANELS extra panels can be open; close one first (open: ${open.keys.joinToString()}).")
        }
        val started = SystemClock.elapsedRealtime()

        val engineGroup = group ?: FlutterEngineGroup(activity.applicationContext).also { group = it }
        val bundlePath = FlutterInjector.instance().flutterLoader().findAppBundlePath()
        // Without a library URI the engine looks in the root library (the
        // app's main.dart). A name it can't resolve fails silently in the
        // engine and surfaces as the first-frame timeout below.
        val dartEntrypoint = if (libraryUri == null) {
            DartExecutor.DartEntrypoint(bundlePath, entrypoint)
        } else {
            DartExecutor.DartEntrypoint(bundlePath, libraryUri, entrypoint)
        }
        val engine = try {
            engineGroup.createAndRunEngine(activity, dartEntrypoint)
        } catch (e: Exception) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Could not start entrypoint '$entrypoint': ${e.message}")
        }

        val view = when (renderMode) {
            PanelRenderModeMessage.SURFACE -> FlutterView(activity, FlutterSurfaceView(activity))
            PanelRenderModeMessage.TEXTURE -> FlutterView(activity, FlutterTextureView(activity))
        }
        val firstFrame = CompletableDeferred<Unit>()
        view.addOnFirstFrameRenderedListener(object : FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() {
                firstFrame.complete(Unit)
            }

            override fun onFlutterUiNoLongerDisplayed() = Unit
        })
        view.attachToFlutterEngine(engine)
        engine.lifecycleChannel.appIsResumed()

        val entity = try {
            // Created at the main panel's centre, then moved against the
            // chosen edge once its size in meters is known.
            PanelEntity.create(
                session,
                view,
                IntSize2d(widthPx, heightPx),
                "xr_kit_secondary_$id",
                Pose(Vector3(0f, 0f, 0f)),
                frame,
            ).also {
                val offset = edgeOffset(
                    placement,
                    main.size.width, main.size.height,
                    it.size.width, it.size.height,
                )
                // The edge is relative to the main panel; in the activity
                // space it is worked out once, here, so the panel then stays
                // put when the main panel moves.
                val edge = Pose(Vector3(offset.first, offset.second, 0f))
                val atEdge = if (parent == PanelParentMessage.MAIN_PANEL) edge else main.transformPoseTo(edge, frame)
                // A given or remembered pose (where the user left it) wins
                // over the edge.
                it.setPose(startPose ?: atEdge)
                // Anchorable: released near a detected surface, the panel
                // sticks to it.
                it.addComponent(
                    if (pinToSurfaces) MovableComponent.createAnchorable(session)
                    else MovableComponent.createSystemMovable(session),
                )
            }
        } catch (e: Exception) {
            view.detachFromFlutterEngine()
            engine.destroy()
            Log.w(TAG, "Creating the secondary panel failed", e)
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Creating the panel failed: ${e.message}")
        }
        open[id] = Open(engine, view, entity, parent, anchorId, frame)

        try {
            withTimeout(FIRST_FRAME_TIMEOUT_MS) { firstFrame.await() }
        } catch (e: TimeoutCancellationException) {
            close(id)
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "The panel showed no Flutter frame within ${FIRST_FRAME_TIMEOUT_MS / 1000} s. Check that '$entrypoint' exists${libraryUri?.let { " in $it" } ?: " in main.dart"} and is marked @pragma('vm:entry-point'); see adb logcat -s flutter.")
        }
        val startupMs = SystemClock.elapsedRealtime() - started
        Log.i(TAG, "Secondary panel '$id' open in ${when (parent) { PanelParentMessage.ACTIVITY_SPACE -> "the activity space"; PanelParentMessage.ANCHOR -> "anchor $anchorId"; else -> "the main panel" }}${if (pinToSurfaces) " (pins to surfaces)" else ""}: $renderMode, ${if (startPose != null) "at ${if (pose != null) "the given" else "its last"} pose" else placement.toString()}, ${widthPx}x$heightPx, first frame in $startupMs ms")
        return SecondaryPanelMessage(id, startupMs, widthPx.toLong(), heightPx.toLong(), renderMode, placement)
    }

    /**
     * Where the panel with [id] is now, in the frame it was opened in (the
     * main panel or the activity space), or where it was when it last
     * closed, or null when it has never been open. Moving it by the system
     * bar changes this.
     */
    fun pose(id: String): Pose? = try {
        open[id]?.poseInFrame() ?: lastPoses[id]?.pose
    } catch (e: Exception) {
        Log.w(TAG, "Reading the pose of secondary panel '$id' failed", e)
        lastPoses[id]?.pose
    }

    private fun frameFor(
        session: Session,
        parent: PanelParentMessage,
        anchorId: String?,
        anchorEntity: (String) -> Entity?,
    ): Entity? = when (parent) {
        PanelParentMessage.MAIN_PANEL -> session.scene.mainPanelEntity
        PanelParentMessage.ACTIVITY_SPACE -> session.scene.activitySpace
        PanelParentMessage.ANCHOR -> anchorId?.let(anchorEntity)
    }

    /**
     * [last] in [frame], converting when it was remembered in another one.
     * Null when its old frame is gone (an anchor that was detached).
     */
    private fun remembered(last: LastPose, frame: Entity, session: Session, anchorEntity: (String) -> Entity?): Pose? {
        val from = frameFor(session, last.parent, last.anchorId, anchorEntity) ?: return null
        return if (from == frame) last.pose else from.transformPoseTo(last.pose, frame)
    }

    /** Closes the panels attached to anchor [anchorId] (every anchor when null), before it goes. */
    fun closeAttachedTo(anchorId: String?) {
        open.filterValues { it.parent == PanelParentMessage.ANCHOR && (anchorId == null || it.anchorId == anchorId) }
            .keys.toList().forEach { close(it) }
    }

    /** Forgets where panel [id] was, or every panel when [id] is null. */
    fun forgetPose(id: String?) {
        if (id == null) lastPoses.clear() else lastPoses.remove(id)
    }

    /** Closes the panel with [id], or every panel when [id] is null. */
    fun close(id: String? = null) {
        val ids = if (id == null) open.keys.toList() else listOf(id)
        for (key in ids) {
            val current = open.remove(key) ?: continue
            try {
                lastPoses[key] = LastPose(current.poseInFrame(), current.parent, current.anchorId)
            } catch (e: Exception) {
                Log.d(TAG, "Remembering where secondary panel '$key' was failed: ${e.message}")
            }
            try {
                current.entity.dispose()
            } catch (e: Exception) {
                Log.w(TAG, "Disposing secondary panel '$key' failed", e)
            }
            current.view.detachFromFlutterEngine()
            current.engine.destroy()
            Log.i(TAG, "Secondary panel '$key' closed")
        }
    }

    internal companion object {
        const val TAG = "XrKit"
        const val MIN_PX = 64
        const val MAX_PX = 4096
        const val MAX_PANELS = 4
        const val PANEL_GAP_M = 0.05f

        /**
         * Gap above and below the main panel. The system move bar hangs
         * under each panel, so a panel only [PANEL_GAP_M] below the main
         * one covered the main panel's bar, and on the Aura its own bar
         * took no moves; one only that far above puts its bar over the
         * main panel's top edge. This leaves room for a bar in the gap.
         */
        const val VERTICAL_GAP_M = 0.15f
        const val FIRST_FRAME_TIMEOUT_MS = 10_000L

        /**
         * Centre of a panel sized [w] x [h] placed against one edge of a main
         * panel sized [mainW] x [mainH], in the main panel's space (meters,
         * +x right, +y up), with a [PANEL_GAP_M] gap at the sides and
         * [VERTICAL_GAP_M] above and below, clear of the move bars.
         */
        fun edgeOffset(
            placement: PanelPlacementMessage,
            mainW: Float,
            mainH: Float,
            w: Float,
            h: Float,
        ): Pair<Float, Float> = when (placement) {
            PanelPlacementMessage.RIGHT -> Pair(mainW / 2f + PANEL_GAP_M + w / 2f, 0f)
            PanelPlacementMessage.LEFT -> Pair(-(mainW / 2f + PANEL_GAP_M + w / 2f), 0f)
            PanelPlacementMessage.ABOVE -> Pair(0f, mainH / 2f + VERTICAL_GAP_M + h / 2f)
            PanelPlacementMessage.BELOW -> Pair(0f, -(mainH / 2f + VERTICAL_GAP_M + h / 2f))
        }
    }
}
