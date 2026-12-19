package com.mastertechsoftware.xr_kit

import android.content.Context
import android.content.res.AssetFileDescriptor
import android.media.AudioAttributes
import android.media.SoundPool
import android.util.Log
import androidx.xr.runtime.Session
import androidx.xr.scenecore.Entity
import androidx.xr.scenecore.PointSourceParams
import androidx.xr.scenecore.SpatialCapability
import androidx.xr.scenecore.SpatialSoundPool
import androidx.xr.scenecore.scene
import java.io.File
import java.io.FileNotFoundException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Short sounds placed in space (plan section 5, spatial audio), through
 * Android's [SoundPool] and SceneCore's [SpatialSoundPool]. A sound plays
 * as a point source at an entity: an anchor's space, or the main panel.
 * When the system reports no spatial audio it plays as plain stereo.
 *
 * One instance per session; [close] releases the pool, so sound ids from
 * an earlier session are invalid.
 */
internal class AudioHost(
    private val session: Session,
    private val context: Context,
    /** Maps a Flutter asset key to its path inside the APK's assets. */
    private val assetPath: (String) -> String,
) {
    private val pool = SoundPool.Builder()
        .setMaxStreams(MAX_STREAMS)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()

    private val loading = HashMap<Int, CompletableDeferred<Boolean>>()
    private val openFds = HashMap<Int, AssetFileDescriptor>()
    private val loaded = HashSet<Int>()

    /** Playing (or possibly finished) streams and the anchor each plays at. */
    private val streams = HashMap<Int, String?>()

    init {
        // Runs on the main looper, after load() has returned its id.
        pool.setOnLoadCompleteListener { _, id, status ->
            closeFd(id)
            loading.remove(id)?.complete(status == 0)
        }
    }

    suspend fun load(asset: String?, path: String?): Long {
        if ((asset == null) == (path == null)) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Pass exactly one of asset or path.")
        }
        val id = if (asset != null) loadAsset(asset) else loadFile(path!!)
        if (id == 0) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "SoundPool could not load ${asset ?: path}.")
        }
        val done = CompletableDeferred<Boolean>()
        loading[id] = done
        val ok = withTimeoutOrNull(LOAD_TIMEOUT_MS) { done.await() }
        if (ok != true) {
            loading.remove(id)
            closeFd(id)
            pool.unload(id)
            throw FlutterError(
                XrErrorCodes.UNSUPPORTED,
                "Could not decode ${asset ?: path}${if (ok == null) " in time" else ""}. Use a short WAV, OGG or MP3.",
            )
        }
        loaded += id
        Log.i(TAG, "Sound $id loaded from ${asset ?: path}")
        return id.toLong()
    }

    private fun loadAsset(asset: String): Int {
        val name = assetPath(asset)
        return try {
            // SoundPool reads the descriptor asynchronously; it is closed
            // when loading completes.
            val fd = context.assets.openFd(name)
            pool.load(fd, 1).also { if (it != 0) openFds[it] = fd else fd.close() }
        } catch (e: FileNotFoundException) {
            // Missing, or stored compressed (openFd can't map those). Copy
            // it out and load the copy; open() tells the two apart.
            val input = try {
                context.assets.open(name)
            } catch (missing: FileNotFoundException) {
                throw FlutterError(
                    XrErrorCodes.NOT_FOUND,
                    "No asset \"$asset\". Is it listed under flutter: assets: in pubspec.yaml?",
                )
            }
            val copy = File(context.cacheDir, "xr_kit_sound_${name.hashCode().toUInt()}_${File(name).name}")
            input.use { src -> copy.outputStream().use { src.copyTo(it) } }
            pool.load(copy.path, 1)
        }
    }

    private fun loadFile(path: String): Int {
        if (!File(path).isFile) {
            throw FlutterError(XrErrorCodes.NOT_FOUND, "No file at $path.")
        }
        return pool.load(path, 1)
    }

    /**
     * Plays [soundId] at [at] (an anchor's entity), or at the main panel
     * when null. [anchorId] is remembered so detaching the anchor stops it.
     */
    fun play(soundId: Long, at: Entity?, anchorId: String?, volume: Double, loop: Boolean): SoundStreamMessage {
        val id = soundId.toInt()
        if (id !in loaded) {
            throw FlutterError(XrErrorCodes.NOT_FOUND, "Sound $soundId is not loaded (or was unloaded).")
        }
        val v = volume.coerceIn(0.0, 1.0).toFloat()
        val loopCount = if (loop) -1 else 0
        val spatial = spatialAudio()
        val stream = if (spatial) {
            val entity = at ?: session.scene.mainPanelEntity
            SpatialSoundPool.play(session, pool, id, PointSourceParams(), entity, v, 0, loopCount, 1f)
        } else {
            pool.play(id, v, v, 0, loopCount, 1f)
        }
        if (stream == 0 || stream == SpatialSoundPool.PLAY_FAILED) {
            throw FlutterError(XrErrorCodes.UNSUPPORTED, "Sound $soundId could not start (too many streams playing?).")
        }
        streams[stream] = anchorId
        Log.i(TAG, "Sound $id playing as stream $stream at ${anchorId ?: "main panel"} (${if (spatial) "spatial" else "stereo"})")
        return SoundStreamMessage(stream.toLong(), spatial)
    }

    private fun spatialAudio(): Boolean = try {
        session.scene.spatialCapabilities.contains(SpatialCapability.SPATIAL_AUDIO)
    } catch (e: Exception) {
        false
    }

    fun stop(streamId: Long) {
        val id = streamId.toInt()
        streams.remove(id)
        pool.stop(id)
    }

    /** Stops every stream playing at anchor [anchorId], or at any anchor when null. */
    fun stopAt(anchorId: String?) {
        val ids = streams.filterValues { it != null && (anchorId == null || it == anchorId) }.keys.toList()
        ids.forEach { stop(it.toLong()) }
    }

    /** Unloads [soundId], or every sound when null. */
    fun unload(soundId: Long?) {
        val ids = if (soundId == null) loaded.toList() else listOf(soundId.toInt())
        for (id in ids) {
            if (loaded.remove(id)) pool.unload(id)
        }
    }

    fun close() {
        loading.values.forEach { it.complete(false) }
        loading.clear()
        openFds.keys.toList().forEach { closeFd(it) }
        loaded.clear()
        streams.clear()
        pool.release()
    }

    private fun closeFd(id: Int) {
        try {
            openFds.remove(id)?.close()
        } catch (e: Exception) {
            Log.d(TAG, "Closing the descriptor for sound $id failed: ${e.message}")
        }
    }

    internal companion object {
        const val TAG = "XrKit"
        const val MAX_STREAMS = 8
        const val LOAD_TIMEOUT_MS = 5_000L
    }
}
