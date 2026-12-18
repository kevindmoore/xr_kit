package com.mastertechsoftware.xr_kit

import android.app.Activity
import android.os.SystemClock
import android.util.Log
import androidx.xr.runtime.Session
import androidx.xr.runtime.math.IntSize2d
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.Vector3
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
 * Experimental (plan row 06): one extra Flutter surface in its own panel.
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
    )

    private var group: FlutterEngineGroup? = null
    private var open: Open? = null

    val isOpen: Boolean get() = open != null

    suspend fun open(
        activity: Activity,
        session: Session,
        entrypoint: String,
        libraryUri: String?,
        renderMode: PanelRenderModeMessage,
    ): SecondaryPanelMessage {
        close()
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
            val main = session.scene.mainPanelEntity
            // To the right of the main panel, in the main panel's space (meters).
            val offsetX = main.size.width / 2f + PANEL_GAP_M + PANEL_WIDTH_M / 2f
            PanelEntity.create(
                session,
                view,
                IntSize2d(WIDTH_PX, HEIGHT_PX),
                "xr_kit_secondary",
                Pose(Vector3(offsetX, 0f, 0f)),
                main,
            ).also { it.addComponent(MovableComponent.createSystemMovable(session)) }
        } catch (e: Exception) {
            view.detachFromFlutterEngine()
            engine.destroy()
            Log.w(TAG, "Creating the secondary panel failed", e)
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Creating the panel failed: ${e.message}")
        }
        open = Open(engine, view, entity)

        try {
            withTimeout(FIRST_FRAME_TIMEOUT_MS) { firstFrame.await() }
        } catch (e: TimeoutCancellationException) {
            close()
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "The panel showed no Flutter frame within ${FIRST_FRAME_TIMEOUT_MS / 1000} s. Check that '$entrypoint' exists${libraryUri?.let { " in $it" } ?: " in main.dart"} and is marked @pragma('vm:entry-point'); see adb logcat -s flutter.")
        }
        val startupMs = SystemClock.elapsedRealtime() - started
        Log.i(TAG, "Secondary panel open: $renderMode, first frame in $startupMs ms")
        return SecondaryPanelMessage(startupMs, WIDTH_PX.toLong(), HEIGHT_PX.toLong(), renderMode)
    }

    fun close() {
        val current = open ?: return
        open = null
        try {
            current.entity.dispose()
        } catch (e: Exception) {
            Log.w(TAG, "Disposing the secondary panel failed", e)
        }
        current.view.detachFromFlutterEngine()
        current.engine.destroy()
        Log.i(TAG, "Secondary panel closed")
    }

    private companion object {
        const val TAG = "XrKit"
        const val WIDTH_PX = 720
        const val HEIGHT_PX = 900
        // Approximate panel width for placement only; the system sizes the panel.
        const val PANEL_WIDTH_M = 0.6f
        const val PANEL_GAP_M = 0.05f
        const val FIRST_FRAME_TIMEOUT_MS = 10_000L
    }
}
