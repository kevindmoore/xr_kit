package com.mastertechsoftware.xr_kit

import android.content.Context
import android.util.Log
import androidx.xr.runtime.Session
import androidx.xr.runtime.math.Pose
import androidx.xr.runtime.math.FloatSize3d
import androidx.xr.runtime.math.Ray
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.EntityMoveListener
import androidx.xr.scenecore.InputEvent
import androidx.xr.scenecore.InteractableComponent
import androidx.xr.scenecore.MovableComponent
import androidx.xr.scenecore.GltfModel
import androidx.xr.scenecore.GltfModelEntity
import androidx.xr.scenecore.SpatialCapability
import androidx.xr.scenecore.SpatialEnvironment
import androidx.xr.scenecore.scene
import java.io.File
import java.io.FileNotFoundException
import java.util.UUID
import kotlinx.coroutines.CancellationException

/**
 * glTF models placed in space (plan section 5, 3D objects), through
 * SceneCore's [GltfModel] and [GltfModelEntity]. A model is loaded once and
 * can be placed many times; each placement is its own entity, either at a
 * perception-space pose or as a child of an anchor's space so it follows
 * the anchor.
 *
 * One instance per session; [close] disposes everything, so ids from an
 * earlier session are invalid.
 */
internal class ModelHost(
    private val session: Session,
    private val context: Context,
    /** Maps a Flutter asset key to its path inside the APK's assets. */
    private val assetPath: (String) -> String,
    /** Receives taps and moves of interactive models, on the main thread. */
    private val onEvent: (ModelEventMessage) -> Unit = {},
) {
    private class Placed(val modelId: Long, val entity: GltfModelEntity, val anchorId: String?) {
        var movable: MovableComponent? = null
        var interactable: InteractableComponent? = null

        /** Pointer direction at the last press, to tell a tap from a drag. */
        var downDirection: androidx.xr.runtime.math.Vector3? = null
    }

    private val models = HashMap<Long, GltfModel>()
    private val placed = LinkedHashMap<String, Placed>()
    private var nextModelId = 1L

    /** The model shown as the environment, or null for the system default. */
    private var environmentModel: Long? = null

    suspend fun load(asset: String?, path: String?): Long {
        if ((asset == null) == (path == null)) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Pass exactly one of asset or path.")
        }
        val started = System.nanoTime()
        val model = try {
            if (asset != null) {
                val name = assetPath(asset)
                val bytes = try {
                    context.assets.open(name).use { it.readBytes() }
                } catch (e: FileNotFoundException) {
                    throw FlutterError(
                        XrErrorCodes.NOT_FOUND,
                        "No asset \"$asset\". Is it listed under flutter: assets: in pubspec.yaml?",
                    )
                }
                // The key names the model for SceneCore's cache and tells it
                // the format by extension.
                GltfModel.create(session, bytes, File(asset).name)
            } else {
                val file = File(path!!)
                if (!file.isFile) throw FlutterError(XrErrorCodes.NOT_FOUND, "No file at $path.")
                GltfModel.create(session, file.toPath())
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: FlutterError) {
            throw e
        } catch (e: Exception) {
            throw FlutterError(
                XrErrorCodes.UNSUPPORTED,
                "Could not load ${asset ?: path} as glTF 2.0 (.glb or .gltf): ${e.message}",
            )
        }
        val id = nextModelId++
        models[id] = model
        Log.i(TAG, "Model $id loaded from ${asset ?: path} in ${(System.nanoTime() - started) / 1_000_000} ms")
        return id
    }

    /**
     * Places a copy of [modelId]. With [anchor] (the entity that follows
     * anchor [anchorId]) the pose is relative to it; otherwise [pose] is in
     * perception space and is converted to activity space once, here.
     */
    fun place(modelId: Long, pose: PoseMessage, anchor: Entity?, anchorId: String?, scale: Double): ModelInstanceMessage {
        val model = models[modelId]
            ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "Model $modelId is not loaded (or was unloaded).")
        if (placed.size >= MAX_PLACED) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Too many placed models ($MAX_PLACED); remove some first.")
        }
        requireSpatial3d()
        val entity = try {
            val parentPose = if (anchor != null) TrackingHost.fromMessage(pose) else toActivity(pose)
            GltfModelEntity.create(session, model, parentPose, anchor ?: session.scene.activitySpace)
        } catch (e: Exception) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Placing model $modelId failed: ${e.message}")
        }
        entity.setScale(scale.toFloat())
        val id = UUID.randomUUID().toString()
        placed[id] = Placed(modelId, entity, anchorId)
        val size = try {
            entity.getGltfModelBoundingBox().halfExtents
        } catch (e: Exception) {
            Log.w(TAG, "Reading the bounds of model $modelId failed: ${e.message}")
            null
        }
        Log.i(TAG, "Model $modelId placed as $id at ${anchorId ?: "a world pose"} (${placed.size} placed, half extents $size)")
        return ModelInstanceMessage(
            id,
            (size?.width ?: 0f) * 2.0,
            (size?.height ?: 0f) * 2.0,
            (size?.depth ?: 0f) * 2.0,
        )
    }

    fun move(instanceId: String, pose: PoseMessage, scale: Double) {
        val p = placed[instanceId]
            ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No placed model \"$instanceId\".")
        p.entity.setPose(if (p.anchorId != null) TrackingHost.fromMessage(pose) else toActivity(pose))
        p.entity.setScale(scale.toFloat())
    }

    /**
     * Lets the user grab and move [instanceId] with the system's move
     * gesture ([movable]) and tap it ([tappable]). Each change replaces the
     * previous setting.
     */
    fun setInteraction(instanceId: String, movable: Boolean, tappable: Boolean) {
        val p = placed[instanceId]
            ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "No placed model \"$instanceId\".")
        p.movable?.let { p.entity.removeComponent(it) }
        p.movable = null
        p.interactable?.let { p.entity.removeComponent(it) }
        p.interactable = null
        if (movable) {
            val component = MovableComponent.createSystemMovable(session, false)
            try {
                val half = p.entity.getGltfModelBoundingBox().halfExtents
                component.size = FloatSize3d(half.width * 2f, half.height * 2f, half.depth * 2f)
            } catch (e: Exception) {
                Log.d(TAG, "Sizing the move handle of $instanceId failed: ${e.message}")
            }
            component.addMoveListener(object : EntityMoveListener {
                override fun onMoveStart(entity: Entity, initialInputRay: Ray, initialPose: Pose, initialScale: Float, initialParent: Entity) =
                    send(instanceId, ModelEventKindMessage.MOVE_START)

                override fun onMoveEnd(entity: Entity, finalInputRay: Ray, finalPose: Pose, finalScale: Float, updatedParent: Entity?) =
                    send(instanceId, ModelEventKindMessage.MOVE_END)
            })
            if (!p.entity.addComponent(component)) {
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Model $instanceId can't be made movable.")
            }
            p.movable = component
        }
        if (tappable) {
            val component = InteractableComponent.create(session) { event -> onInput(instanceId, event) }
            if (!p.entity.addComponent(component)) {
                throw FlutterError(XrErrorCodes.UNSUPPORTED, "Model $instanceId can't take taps${if (movable) " while it is movable" else ""}.")
            }
            p.interactable = component
        }
        Log.i(TAG, "Model $instanceId: movable $movable, tappable $tappable")
    }

    /** A press and release with the pointer turning less than ~5 degrees is a tap. */
    private fun onInput(instanceId: String, event: InputEvent) {
        val p = placed[instanceId] ?: return
        when (event.action) {
            InputEvent.Action.DOWN -> p.downDirection = event.direction.toNormalized()
            InputEvent.Action.UP -> {
                val down = p.downDirection ?: return
                p.downDirection = null
                if (down.dot(event.direction.toNormalized()) > TAP_COS) send(instanceId, ModelEventKindMessage.TAP)
            }
            InputEvent.Action.CANCEL -> p.downDirection = null
            else -> Unit
        }
    }

    private fun send(instanceId: String, kind: ModelEventKindMessage) {
        val p = placed[instanceId] ?: return
        val pose = try {
            if (p.anchorId != null) p.entity.getPose() else p.entity.transformPoseTo(Pose(), session.scene.perceptionSpace)
        } catch (e: Exception) {
            Log.w(TAG, "Reading the pose of model $instanceId failed: ${e.message}")
            return
        }
        Log.i(TAG, "Model $instanceId: $kind")
        onEvent(ModelEventMessage(instanceId, kind, TrackingHost.toMessage(pose)))
    }

    /** Removes [instanceId], or every placed model when null. */
    fun remove(instanceId: String?) {
        val ids = if (instanceId == null) placed.keys.toList() else listOf(instanceId)
        ids.forEach { dispose(it) }
    }

    /** Removes the models placed at anchor [anchorId], before the anchor goes, or at any anchor when null. */
    fun removeAt(anchorId: String?) {
        placed.filterValues { it.anchorId != null && (anchorId == null || it.anchorId == anchorId) }
            .keys.toList().forEach { dispose(it) }
    }

    /**
     * Shows [modelId] around the user as the app's environment, or the
     * system default when null. Needs Full Space and `APP_ENVIRONMENT`.
     */
    fun setEnvironment(modelId: Long?) {
        val model = modelId?.let {
            models[it] ?: throw FlutterError(XrErrorCodes.NOT_FOUND, "Model $it is not loaded (or was unloaded).")
        }
        if (model != null && !hasCapability(SpatialCapability.APP_ENVIRONMENT)) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "App environments need Full Space on a device that allows them.")
        }
        try {
            session.scene.spatialEnvironment.preferredSpatialEnvironment =
                model?.let { SpatialEnvironment.SpatialEnvironmentPreference(null, it) }
        } catch (e: Exception) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Setting the environment failed: ${e.message}")
        }
        environmentModel = modelId
        Log.i(TAG, if (modelId == null) "Environment reset to the system default" else "Environment set to model $modelId")
    }

    /** Unloads [modelId] and its placed copies, or every model when null. */
    fun unload(modelId: Long?) {
        val ids = if (modelId == null) models.keys.toList() else listOf(modelId)
        if (environmentModel != null && environmentModel in ids) {
            try {
                setEnvironment(null)
            } catch (e: FlutterError) {
                Log.w(TAG, "Resetting the environment failed: ${e.message}")
            }
        }
        for (id in ids) {
            placed.filterValues { it.modelId == id }.keys.toList().forEach { dispose(it) }
            try {
                models.remove(id)?.close()
            } catch (e: Exception) {
                Log.w(TAG, "Closing model $id failed: ${e.message}")
            }
        }
    }

    fun close() = unload(null)

    private fun dispose(instanceId: String) {
        val p = placed.remove(instanceId) ?: return
        try {
            p.entity.dispose()
        } catch (e: Exception) {
            Log.w(TAG, "Disposing placed model $instanceId failed: ${e.message}")
        }
    }

    private fun toActivity(pose: PoseMessage): Pose {
        val scene = session.scene
        return scene.perceptionSpace.transformPoseTo(TrackingHost.fromMessage(pose), scene.activitySpace)
    }

    private fun hasCapability(c: SpatialCapability): Boolean = try {
        session.scene.spatialCapabilities.contains(c)
    } catch (e: Exception) {
        false
    }

    private fun requireSpatial3d() {
        if (!hasCapability(SpatialCapability.SPATIAL_3D_CONTENT)) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "3D content needs Full Space (requestFullSpace).")
        }
    }

    internal companion object {
        const val TAG = "XrKit"
        const val MAX_PLACED = 32

        /** cos(5 degrees). */
        const val TAP_COS = 0.9962f
    }
}
