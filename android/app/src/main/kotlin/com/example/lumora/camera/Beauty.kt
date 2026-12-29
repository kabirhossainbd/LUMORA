package com.example.lumora.camera

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min

/** Everything in the Beauty panel. Strengths run from 0 to 1. */
data class BeautySettings(
    val smooth: Float = 0f,
    val bright: Float = 0f,
    val slim: Float = 0f,
    val jaw: Float = 0f,
    val chin: Float = 0f,
    val eyes: Float = 0f,
    val nose: Float = 0f,
    val lips: Float = 0f,
    val lipstick: Float = 0f,
    val blush: Float = 0f,
    val shadow: Float = 0f,
    val liner: Float = 0f,
    val brows: Float = 0f,
    val eyeLight: Float = 0f,
    val lipColor: Int = Color.WHITE,
    val blushColor: Int = Color.WHITE,
    val shadowColor: Int = Color.WHITE,
    val acne: Float = 0f,
    val rosy: Float = 0f,
    val clarity: Float = 0f,
    val sharpen: Float = 0f,
    val contour: Float = 0f,
    val teeth: Float = 0f,
    val darkCircles: Float = 0f,
    val wrinkles: Float = 0f,
    /** Brightens the whole picture instead of skin only. */
    val brightAll: Boolean = false,
) {
    val needsFace
        get() = maxOf(maxOf(slim, jaw, chin), maxOf(eyes, nose, lips), maxOf(lipstick, blush, shadow)) > MIN ||
            maxOf(liner, brows, eyeLight) > MIN ||
            maxOf(maxOf(acne, contour), maxOf(teeth, darkCircles, wrinkles)) > MIN

    /** Whether the picture has to be split into tone and texture. */
    val needsLayers
        get() = maxOf(maxOf(smooth, bright, rosy), clarity) > MIN ||
            maxOf(acne, darkCircles, wrinkles) > MIN || maxOf(brows, eyeLight) > MIN
    val isOn get() = needsLayers || sharpen > MIN || needsFace

    companion object {
        private const val MIN = 0.01f

        fun fromMap(map: Map<*, *>): BeautySettings {
            fun f(key: String) = ((map[key] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
            fun c(key: String) = (map[key] as? Number)?.toInt() ?: Color.WHITE
            return BeautySettings(
                f("smooth"), f("bright"), f("slim"), f("jaw"), f("chin"), f("eyes"), f("nose"),
                f("lips"), f("lipstick"), f("blush"), f("shadow"), f("liner"), f("brows"),
                f("eyeLight"), c("lipColor"), c("blushColor"), c("shadowColor"),
                f("acne"), f("rosy"), f("clarity"), f("sharpen"), f("contour"), f("teeth"),
                f("darkCircles"), f("wrinkles"), map["brightAll"] == true,
            )
        }
    }
}

/**
 * One face. Every point is a position in the upright picture, from 0,0 at the top left to 1,1.
 * "Left" is the left side of the picture.
 */
class FaceShape(
    val outerLips: List<PointF>,
    val innerLips: List<PointF>,
    val eyeLeft: List<PointF>,
    val eyeRight: List<PointF>,
    val browLeft: List<PointF>,
    val browRight: List<PointF>,
    val edgeLeft: PointF,
    val edgeRight: PointF,
    val noseLeft: PointF,
    val noseRight: PointF,
    val chin: PointF,
) {
    private fun groups() = listOf(
        outerLips, innerLips, eyeLeft, eyeRight, browLeft, browRight,
        listOf(edgeLeft, edgeRight, noseLeft, noseRight, chin),
    )

    private fun with(g: List<List<PointF>>): FaceShape {
        val (l, r, nl, nr, c) = g[6]
        return FaceShape(g[0], g[1], g[2], g[3], g[4], g[5], l, r, nl, nr, c)
    }

    /** This face after [move], which counts in pixels of a picture of [width] x [height]. */
    fun moved(move: Move, width: Int, height: Int) = with(
        groups().map { group ->
            group.map {
                val x = it.x * width
                val y = it.y * height
                PointF(move.x(x, y) / width, move.y(x, y) / height)
            }
        },
    )

    /** Places on the face that are easy to follow, as x,y pairs in pixels. */
    fun trackPoints(width: Int, height: Int): FloatArray {
        val eyes = listOf(eyeLeft, eyeRight)
        val bridge = FaceSpace.center(eyes.map { FaceSpace.center(it) })
        val nose = PointF((noseLeft.x + noseRight.x) / 2, (noseLeft.y + noseRight.y) / 2)
        val chosen = eyes.flatMap { it.filterIndexed { i, _ -> i % 3 == 0 } } +
            listOf(browLeft, browRight).flatMap { it.filterIndexed { i, _ -> i % 3 == 0 } } +
            outerLips.filterIndexed { i, _ -> i % 3 == 0 } +
            listOf(noseLeft, noseRight, nose, bridge, FaceSpace.center(listOf(bridge, nose)))
        return FloatArray(chosen.size * 2) {
            if (it % 2 == 0) chosen[it / 2].x * width else chosen[it / 2].y * height
        }
    }

    /**
     * Moves from [old], where the face is expected, towards this face: slowly while it rests, so
     * nothing trembles. [before] is where it was seen last: once it moves, only this face counts.
     */
    fun steadied(old: FaceShape?, before: FaceShape? = old): FaceShape {
        if (old == null) return this
        val width = hypot(edgeRight.x - edgeLeft.x, edgeRight.y - edgeLeft.y)
        val a = groups()
        val b = old.groups()
        if (width <= 0f || a.zip(b).any { (x, y) -> x.size != y.size }) return this
        val moved = a.zip(b) { x, y -> x.zip(y).maxOf { (p, q) -> hypot(p.x - q.x, p.y - q.y) } / width }
        if (moved.last() > 0.5f) return this
        val shift = before?.let {
            groups().last().zip(it.groups().last()).maxOf { (p, q) -> hypot(p.x - q.x, p.y - q.y) } / width
        } ?: 0f
        // Each part for itself: a mouth can open while the head rests.
        val mixed = a.indices.map { i ->
            val (x, y) = a[i] to b[i]
            val k = (0.35f + maxOf(moved[i], shift) * 12f).coerceAtMost(1f)
            x.zip(y) { p, q -> PointF(q.x + (p.x - q.x) * k, q.y + (p.y - q.y) * k) }
        }
        return with(mixed)
    }
}

/** Faces turned into what the shader reads: numbers for reshaping and a picture for makeup. */
class FaceFrame(
    val count: Int,
    val values: FloatArray,
    val mask: Bitmap?,
    val shapes: List<FaceShape> = emptyList(),
    /** The picture the faces were found in. */
    val picture: GrayPicture? = null,
) {
    /** The same faces after [moves]: only where they are changes, not the makeup itself. */
    fun moved(moves: List<Move>, width: Int, height: Int): FaceFrame {
        if (count == 0) return this
        val placed = values.copyOf()
        moves.forEachIndexed { i, move ->
            val at = i * VECTORS * 4
            val x = values[at] * width
            val y = values[at + 1] * height
            placed[at] = move.x(x, y) / width
            placed[at + 1] = move.y(x, y) / height
            // Back through the move, then into the face as before.
            val size = move.xx * move.yy - move.xy * move.yx
            for (k in listOf(at + 2, at + 18)) {
                placed[k] = (values[k] * move.yy - values[k + 1] * move.yx) / size
                placed[k + 1] = (values[k + 1] * move.xx - values[k] * move.xy) / size
            }
        }
        return FaceFrame(count, placed, mask, shapes, picture)
    }

    companion object {
        const val MAX_FACES = 2

        /** Four numbers each: see [FaceSpace.values]. */
        const val VECTORS = 5
        const val CELL = 160
        val NONE = FaceFrame(0, FloatArray(MAX_FACES * VECTORS * 4), null)

        /** [aspect] is width / height of the picture the points belong to. */
        fun of(faces: List<FaceShape>, aspect: Float, picture: GrayPicture? = null): FaceFrame {
            val shown = faces.take(MAX_FACES).map { FaceSpace(it, aspect) }.filter { it.isUsable }
            if (shown.isEmpty()) return NONE
            val values = FloatArray(MAX_FACES * VECTORS * 4)
            shown.forEachIndexed { i, face -> face.values().copyInto(values, i * VECTORS * 4) }
            return FaceFrame(shown.size, values, MakeupMask.draw(shown), shown.map { it.shape }, picture)
        }
    }
}

/**
 * Coordinates that move and turn with the face: 0,0 between the eyes, x along the line through
 * the eyes, y towards the chin, and 1 is half the width of the face.
 */
class FaceSpace(val shape: FaceShape, private val aspect: Float) {
    private val origin: PointF
    private val axis: PointF

    init {
        val l = center(shape.eyeLeft)
        val r = center(shape.eyeRight)
        origin = PointF((l.x + r.x) / 2, (l.y + r.y) / 2)
        val dx = (r.x - l.x) * aspect
        val dy = r.y - l.y
        val length = hypot(dx, dy).coerceAtLeast(1e-6f)
        val ux = dx / length
        val uy = dy / length
        fun along(p: PointF) = (p.x - origin.x) * aspect * ux + (p.y - origin.y) * uy
        val half = ((along(shape.edgeRight) - along(shape.edgeLeft)) / 2).coerceAtLeast(1e-6f)
        axis = PointF(ux / half, uy / half)
    }

    fun toFace(p: PointF): PointF {
        val dx = (p.x - origin.x) * aspect
        val dy = p.y - origin.y
        return PointF(dx * axis.x + dy * axis.y, -dx * axis.y + dy * axis.x)
    }

    private val left = toFace(shape.edgeLeft).x
    private val right = toFace(shape.edgeRight).x
    private val chinY = toFace(shape.chin).y

    /** False for faces seen so far from the side that the points no longer make sense. */
    val isUsable get() = left < -0.25f && right > 0.25f && chinY > 0.5f

    fun values(): FloatArray {
        val eyeL = toFace(center(shape.eyeLeft))
        val eyeR = toFace(center(shape.eyeRight))
        val eyeWidth = listOf(shape.eyeLeft, shape.eyeRight).maxOf { eye ->
            val xs = eye.map { toFace(it).x }
            xs.max() - xs.min()
        }
        val noseL = toFace(shape.noseLeft)
        val noseR = toFace(shape.noseRight)
        val mouth = shape.outerLips.map { toFace(it) }
        val mouthLeft = mouth.minOf { it.x }
        val mouthRight = mouth.maxOf { it.x }
        val mouthY = (mouth.minOf { it.y } + mouth.maxOf { it.y }) / 2
        return floatArrayOf(
            origin.x, origin.y, axis.x, axis.y,
            eyeL.x, eyeL.y, eyeR.x, eyeR.y,
            (noseL.x + noseR.x) / 2, (noseL.y + noseR.y) / 2, abs(noseR.x - noseL.x) / 2, eyeWidth / 2,
            (mouthLeft + mouthRight) / 2, mouthY, (mouthRight - mouthLeft) / 2, chinY,
            left, right, -axis.y, axis.x,
        )
    }

    companion object {
        fun center(points: List<PointF>) = PointF(
            points.sumOf { it.x.toDouble() }.toFloat() / points.size,
            points.sumOf { it.y.toDouble() }.toFloat() / points.size,
        )
    }
}

/**
 * Paints where each tool works. Each face has four squares, one above the other, with an area each
 * in red, green and blue: lips, cheeks and eyelids; eyeliner, brows and eyes; under the eyes,
 * wrinkles and the open mouth; highlights, shade and the plain skin of the face.
 */
private object MakeupMask {
    /** The part of the face space that a square covers. The shader uses the same numbers. */
    private const val LEFT = -1.4f
    private const val TOP = -1.0f
    private const val SIZE = 2.8f
    private const val UNIT = FaceFrame.CELL / SIZE

    fun draw(faces: List<FaceSpace>): Bitmap {
        val cell = FaceFrame.CELL
        val bitmap = Bitmap.createBitmap(
            cell * FaceFrame.MAX_FACES, cell * 4, Bitmap.Config.ARGB_8888,
        )
        bitmap.eraseColor(Color.BLACK)
        val canvas = Canvas(bitmap)
        faces.forEachIndexed { i, face ->
            fun on(points: List<PointF>) = points.map {
                val p = face.toFace(it)
                PointF((p.x - LEFT) * UNIT, (p.y - TOP) * UNIT)
            }
            square(canvas, i, 0) { first(it, face.shape, ::on) }
            square(canvas, i, 1) { second(it, face.shape, ::on) }
            square(canvas, i, 2) { third(it, face.shape, ::on) }
            square(canvas, i, 3) { fourth(it, face.shape, ::on) }
        }
        return bitmap
    }

    private fun square(canvas: Canvas, column: Int, row: Int, paint: (Canvas) -> Unit) {
        val cell = FaceFrame.CELL.toFloat()
        canvas.save()
        canvas.translate(column * cell, row * cell)
        // An empty rim keeps neighbouring squares from showing through.
        canvas.clipRect(2f, 2f, cell - 2f, cell - 2f)
        paint(canvas)
        canvas.restore()
    }

    private fun first(canvas: Canvas, shape: FaceShape, on: (List<PointF>) -> List<PointF>) {
        val lips = closed(on(shape.outerLips))
        lips.addPath(closed(on(shape.innerLips)))
        lips.fillType = Path.FillType.EVEN_ODD
        canvas.drawPath(lips, soft(Color.RED, 0.025f))

        val eyes = listOf(on(shape.eyeLeft), on(shape.eyeRight))
        val brows = listOf(on(shape.browLeft), on(shape.browRight))
        val mouth = FaceSpace.center(on(shape.outerLips))
        val between = (FaceSpace.center(eyes[0]).x + FaceSpace.center(eyes[1]).x) / 2
        val edges = on(listOf(shape.edgeLeft, shape.edgeRight))
        eyes.zip(brows).forEachIndexed { i, (eye, brow) ->
            val e = FaceSpace.center(eye)
            // The far cheek of a turned head is narrow, and its blush too.
            val reach = abs(edges[i].x - between)
            val outwards = if (i == 0) -1f else 1f
            val cheekX = between + outwards * min(abs(e.x - between) * 1.35f, reach * 0.6f)
            val half = min(0.2f * UNIT, reach * 0.2f)
            val cheekY = e.y + (mouth.y - e.y) * 0.62f
            canvas.drawOval(
                cheekX - half, cheekY - 0.13f * UNIT,
                cheekX + half, cheekY + 0.13f * UNIT, soft(Color.GREEN, 0.16f),
            )
            val lid = upperLid(eye)
            val lift = (e.y - FaceSpace.center(brow).y) * 0.5f
            val top = lid.mapIndexed { i, p ->
                val arch = 1f - abs(2f * i / (lid.size - 1).coerceAtLeast(1) - 1f)
                PointF(p.x, p.y - lift * (0.35f + 0.65f * arch))
            }
            canvas.drawPath(closed(lid + top.reversed()), soft(Color.BLUE, 0.05f))
        }
    }

    private fun second(canvas: Canvas, shape: FaceShape, on: (List<PointF>) -> List<PointF>) {
        val eyes = listOf(on(shape.eyeLeft), on(shape.eyeRight))
        val between = (FaceSpace.center(eyes[0]).x + FaceSpace.center(eyes[1]).x) / 2
        for (eye in eyes) {
            canvas.drawPath(closed(eye), soft(Color.BLUE, 0.02f))
            // From the inner corner outwards, ending in a small wing.
            val lid = upperLid(eye).sortedBy { abs(it.x - between) }
            val width = abs(lid.last().x - lid.first().x)
            val outwards = if (lid.last().x > between) 1f else -1f
            val wing = PointF(lid.last().x + outwards * width * 0.16f, lid.last().y - width * 0.1f)
            val line = lid + wing
            val rise = width * 0.09f
            val upper = line.mapIndexed { i, p ->
                val along = i.toFloat() / (line.size - 1)
                PointF(p.x, p.y - if (i == line.size - 1) 0f else rise * (0.25f + along))
            }
            canvas.drawPath(closed(line + upper.reversed()), soft(Color.RED, 0.012f))
        }
        for (brow in listOf(shape.browLeft, shape.browRight)) {
            canvas.drawPath(closed(on(brow)), soft(Color.GREEN, 0.035f))
        }
    }

    private fun third(canvas: Canvas, shape: FaceShape, on: (List<PointF>) -> List<PointF>) {
        val eyes = listOf(on(shape.eyeLeft), on(shape.eyeRight))
        val mouth = on(shape.outerLips)
        val nose = on(listOf(shape.noseLeft, shape.noseRight))
        val corners = listOf(mouth.minBy { it.x }, mouth.maxBy { it.x })
        eyes.forEachIndexed { i, eye ->
            val outwards = if (i == 0) -1f else 1f
            val middle = FaceSpace.center(eye)
            val low = eye.maxOf { it.y }
            val half = (eye.maxOf { it.x } - eye.minOf { it.x }) / 2
            // A crescent below the lower lid.
            val under = Path().apply {
                moveTo(middle.x - half * 1.1f, low - half * 0.1f)
                quadTo(middle.x, low + half * 0.35f, middle.x + half * 1.1f, low - half * 0.1f)
                quadTo(middle.x, low + half * 1.7f, middle.x - half * 1.1f, low - half * 0.1f)
                close()
            }
            canvas.drawPath(under, soft(Color.RED, 0.045f))
            // Laugh lines, crow's feet and below the eyes.
            val line = Path().apply {
                moveTo(nose[i].x + outwards * 0.02f * UNIT, nose[i].y - 0.06f * UNIT)
                quadTo(
                    corners[i].x + outwards * 0.12f * UNIT, (nose[i].y + corners[i].y) / 2,
                    corners[i].x + outwards * 0.1f * UNIT, corners[i].y + 0.05f * UNIT,
                )
            }
            canvas.drawPath(line, soft(Color.GREEN, 0.05f).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.13f * UNIT
            })
            canvas.drawPath(under, soft(Color.GREEN, 0.05f))
            val x = middle.x + outwards * half * 1.55f
            canvas.drawOval(
                x - half * 0.45f, middle.y - half * 0.5f, x + half * 0.45f, middle.y + half * 0.6f,
                soft(Color.GREEN, 0.05f),
            )
        }
        val brows = on(shape.browLeft) + on(shape.browRight)
        val top = brows.minOf { it.y }
        val middle = brows.map { it.x }.average().toFloat()
        canvas.drawOval(
            middle - 0.55f * UNIT, top - 0.42f * UNIT, middle + 0.55f * UNIT, top - 0.04f * UNIT,
            soft(Color.GREEN, 0.06f),
        )
        canvas.drawPath(closed(on(shape.innerLips)), soft(Color.BLUE, 0.012f))
    }

    private fun fourth(canvas: Canvas, shape: FaceShape, on: (List<PointF>) -> List<PointF>) {
        val (left, right, noseLeft, noseRight) =
            on(listOf(shape.edgeLeft, shape.edgeRight, shape.noseLeft, shape.noseRight))
        val chin = on(listOf(shape.chin)).single()
        val eyes = listOf(on(shape.eyeLeft), on(shape.eyeRight))
        val brows = listOf(on(shape.browLeft), on(shape.browRight))
        val eyeY = (FaceSpace.center(eyes[0]).y + FaceSpace.center(eyes[1]).y) / 2
        val middle = (FaceSpace.center(eyes[0]).x + FaceSpace.center(eyes[1]).x) / 2
        val tip = PointF((noseLeft.x + noseRight.x) / 2, (noseLeft.y + noseRight.y) / 2)
        val mouth = FaceSpace.center(on(shape.outerLips))

        val top = brows.minOf { b -> b.minOf { it.y } } - 0.38f * UNIT
        val low = chin.y - eyeY
        val face = Path().apply {
            moveTo(middle, top)
            cubicTo(right.x * 0.75f + middle * 0.25f, top, right.x, top + 0.25f * UNIT, right.x, eyeY)
            cubicTo(right.x, eyeY + low * 0.6f, chin.x + (right.x - middle) * 0.55f, chin.y, chin.x, chin.y)
            cubicTo(chin.x + (left.x - middle) * 0.55f, chin.y, left.x, eyeY + low * 0.6f, left.x, eyeY)
            cubicTo(left.x, top + 0.25f * UNIT, left.x * 0.75f + middle * 0.25f, top, middle, top)
            close()
        }
        canvas.drawPath(face, soft(Color.BLUE, 0.05f))
        // Everything on the face that is not skin.
        for (part in eyes + brows + listOf(on(shape.outerLips))) {
            canvas.drawPath(closed(part), soft(Color.BLACK, 0.04f).apply { xfermode = null })
        }

        fun oval(color: Int, x: Float, y: Float, w: Float, h: Float, blur: Float, turn: Float = 0f) {
            canvas.save()
            canvas.rotate(turn, x, y)
            canvas.drawOval(x - w * UNIT, y - h * UNIT, x + w * UNIT, y + h * UNIT, soft(color, blur))
            canvas.restore()
        }
        val bridge = (tip.y - eyeY) / UNIT
        oval(Color.RED, (middle + tip.x) / 2, eyeY + bridge * 0.45f * UNIT, 0.035f, bridge * 0.42f, 0.05f)
        oval(Color.RED, middle, top + 0.2f * UNIT, 0.3f, 0.09f, 0.12f)
        oval(Color.RED, chin.x, mouth.y + (chin.y - mouth.y) * 0.62f, 0.12f, 0.05f, 0.08f)
        eyes.forEachIndexed { i, eye ->
            val outwards = if (i == 0) -1f else 1f
            val e = FaceSpace.center(eye)
            val edge = if (i == 0) left else right
            val x = e.x + outwards * 0.14f * UNIT
            oval(Color.RED, x, eyeY + (tip.y - eyeY) * 0.58f, 0.17f, 0.045f, 0.08f, -outwards * 22f)
            // The hollow of the cheek and the line of the jaw.
            oval(
                Color.GREEN, edge.x - outwards * 0.2f * UNIT, tip.y + (mouth.y - tip.y) * 0.1f,
                0.3f, 0.06f, 0.2f, -outwards * 34f,
            )
            oval(
                Color.GREEN, chin.x + outwards * 0.62f * UNIT, mouth.y + (chin.y - mouth.y) * 0.45f,
                0.3f, 0.05f, 0.11f, -outwards * 48f,
            )
            val side = if (i == 0) noseLeft else noseRight
            oval(
                Color.GREEN, (middle + side.x) / 2 + outwards * 0.035f * UNIT,
                eyeY + bridge * 0.5f * UNIT, 0.02f, bridge * 0.34f, 0.045f,
            )
        }
    }

    /** The upper edge of the eye from left to right, corners included. */
    private fun upperLid(eye: List<PointF>): List<PointF> {
        val a = eye.minBy { it.x }
        val b = eye.maxBy { it.x }
        val slope = (b.y - a.y) / (b.x - a.x).coerceAtLeast(1e-3f)
        return eye.filter { it === a || it === b || it.y < a.y + (it.x - a.x) * slope }
            .sortedBy { it.x }
    }

    private fun closed(points: List<PointF>) = Path().apply {
        points.forEachIndexed { i, p -> if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }
        close()
    }

    /** [blur] is in face units. */
    private fun soft(color: Int, blur: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        maskFilter = BlurMaskFilter((blur * UNIT).coerceAtLeast(0.5f), BlurMaskFilter.Blur.NORMAL)
        xfermode = PorterDuffXfermode(PorterDuff.Mode.ADD)
    }
}
