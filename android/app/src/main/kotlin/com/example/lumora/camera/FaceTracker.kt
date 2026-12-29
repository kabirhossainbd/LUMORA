package com.example.lumora.camera

import android.graphics.Bitmap
import android.graphics.PointF
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.facemesh.FaceMesh
import com.google.mlkit.vision.facemesh.FaceMeshDetection
import com.google.mlkit.vision.facemesh.FaceMeshDetectorOptions
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.hypot

/** Finds faces on the device; pictures never leave the phone. */
class FaceTracker {
    private val executor: ExecutorService = Executors.newSingleThreadExecutor { work ->
        Thread(work, "LumoraFaces")
    }
    private val busy = AtomicBoolean(false)
    private var missed = 0
    private var bitmap: Bitmap? = null

    /** The newest result. Read from the GL thread. */
    @Volatile
    var latest: FaceFrame = FaceFrame.NONE
        private set

    val isIdle get() = !busy.get()

    /** The gray copy of the picture being searched. Set and read on the GL thread only. */
    var searching: GrayPicture? = null
        private set

    /**
     * Looks at one upright RGBA picture. [pixels] may be reused once this returns. [gray] is a
     * copy of it, and [expected] is where the known faces are in it.
     */
    fun submit(
        pixels: ByteBuffer, width: Int, height: Int, gray: GrayPicture, expected: List<FaceShape>,
    ) {
        if (!busy.compareAndSet(false, true)) return
        val target = bitmap?.takeIf { it.width == width && it.height == height }
            ?: Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { bitmap = it }
        pixels.rewind()
        target.copyPixelsFromBuffer(pixels)
        searching = gray
        val work = Runnable {
            try {
                val found = find(target)
                if (found.isEmpty() && expected.isNotEmpty() && ++missed < MAX_MISSED) return@Runnable
                missed = 0
                val steady = found.map { face -> face.steadied(nearest(face, expected), nearest(face, latest.shapes)) }
                latest = FaceFrame.of(steady, width.toFloat() / height, gray)
            } catch (err: Throwable) {
                Log.w(TAG, "Face search failed", err)
            } finally {
                busy.set(false)
            }
        }
        runCatching { executor.execute(work) }.onFailure { busy.set(false) }
    }

    fun close() {
        executor.shutdown()
    }

    private fun nearest(face: FaceShape, others: List<FaceShape>) = others.minByOrNull {
        val dx = it.chin.x - face.chin.x
        val dy = it.chin.y - face.chin.y
        dx * dx + dy * dy
    }

    companion object {
        private const val TAG = "LumoraFaces"

        /** One missed picture must not make the makeup blink. */
        private const val MAX_MISSED = 4
        private const val PHOTO_EDGE = 960

        // One detector for the whole app: it takes a moment to load.
        private val detector by lazy {
            FaceMeshDetection.getClient(
                FaceMeshDetectorOptions.Builder()
                    .setUseCase(FaceMeshDetectorOptions.FACE_MESH)
                    .build(),
            )
        }

        /** Faces in a full-size photo, largest first. Not for the main thread. */
        fun findInPhoto(photo: Bitmap): List<FaceShape> {
            val scale = PHOTO_EDGE.toFloat() / maxOf(photo.width, photo.height)
            if (scale >= 1f) return findSurely(photo)
            val small = Bitmap.createScaledBitmap(
                photo, (photo.width * scale).toInt(), (photo.height * scale).toInt(), true,
            )
            return try {
                findSurely(small)
            } finally {
                small.recycle()
            }
        }

        /**
         * The detector starts where the face was in the picture before, so its first answer about
         * another picture can be wrong or empty. Two answers have to agree.
         */
        private fun findSurely(picture: Bitmap): List<FaceShape> {
            var before = find(picture)
            repeat(3) {
                val now = find(picture)
                val agree = now.size == before.size && now.zip(before).all { (a, b) ->
                    hypot(a.chin.x - b.chin.x, a.chin.y - b.chin.y) < 0.015f &&
                        hypot(a.edgeLeft.x - b.edgeLeft.x, a.edgeLeft.y - b.edgeLeft.y) < 0.015f
                }
                if (agree) return now
                before = now
            }
            return before
        }

        private fun find(picture: Bitmap): List<FaceShape> {
            val meshes = Tasks.await(
                detector.process(InputImage.fromBitmap(picture, 0)), 5, TimeUnit.SECONDS,
            )
            return meshes
                .sortedByDescending { it.boundingBox.width() * it.boundingBox.height() }
                .mapNotNull { shape(it, picture.width.toFloat(), picture.height.toFloat()) }
        }

        private fun shape(mesh: FaceMesh, width: Float, height: Float): FaceShape? {
            val all = arrayOfNulls<PointF>(478)
            for (p in mesh.allPoints) {
                if (p.index in all.indices) {
                    all[p.index] = PointF(p.position.x / width, p.position.y / height)
                }
            }
            fun at(i: Int) = all[i] ?: PointF(0f, 0f)
            fun at(list: IntArray) = list.map { at(it) }
            if (all[CHIN] == null || all[467] == null) return null
            val upright = at(EDGE_A).x < at(EDGE_B).x
            fun <T> sides(a: T, b: T) = if (upright) a to b else b to a
            val eyes = sides(at(EYE_A), at(EYE_B))
            val brows = sides(at(BROW_A), at(BROW_B))
            val edges = sides(at(EDGE_A), at(EDGE_B))
            val nose = sides(at(NOSE_A), at(NOSE_B))
            return FaceShape(
                at(OUTER_LIPS), at(INNER_LIPS), eyes.first, eyes.second, brows.first, brows.second,
                edges.first, edges.second, nose.first, nose.second, at(CHIN),
            )
        }

        // Point numbers of the standard 468-point face mesh.
        private const val CHIN = 152
        private const val EDGE_A = 234
        private const val EDGE_B = 454
        private const val NOSE_A = 129
        private const val NOSE_B = 358
        private val OUTER_LIPS = intArrayOf(
            61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291, 409, 270, 269, 267, 0, 37, 39, 40, 185,
        )
        private val INNER_LIPS = intArrayOf(
            78, 95, 88, 178, 87, 14, 317, 402, 318, 324, 308, 415, 310, 311, 312, 13, 82, 81, 80, 191,
        )
        private val EYE_A = intArrayOf(
            33, 246, 161, 160, 159, 158, 157, 173, 133, 155, 154, 153, 145, 144, 163, 7,
        )
        private val EYE_B = intArrayOf(
            263, 466, 388, 387, 386, 385, 384, 398, 362, 382, 381, 380, 374, 373, 390, 249,
        )
        private val BROW_A = intArrayOf(70, 63, 105, 66, 107, 55, 65, 52, 53, 46)
        private val BROW_B = intArrayOf(300, 293, 334, 296, 336, 285, 295, 282, 283, 276)
    }
}
