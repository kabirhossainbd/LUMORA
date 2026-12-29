package com.example.lumora.camera

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * A move in pixels: x' = xx*x + xy*y + tx, y' = yx*x + yy*y + ty. Besides turning and scaling it
 * can lean and squeeze, which is what a face does when the head turns away.
 */
class Move(
    val xx: Float = 1f, val xy: Float = 0f, val yx: Float = 0f, val yy: Float = 1f,
    val tx: Float = 0f, val ty: Float = 0f,
) {
    fun x(x: Float, y: Float) = xx * x + xy * y + tx
    fun y(x: Float, y: Float) = yx * x + yy * y + ty

    /** First [other], then this one. */
    fun after(other: Move) = Move(
        xx * other.xx + xy * other.yx, xx * other.xy + xy * other.yy,
        yx * other.xx + yy * other.yx, yx * other.xy + yy * other.yy,
        x(other.tx, other.ty), y(other.tx, other.ty),
    )

    companion object {
        val NONE = Move()
    }
}

/** One small gray picture with ever smaller copies of itself. */
class GrayPicture(val width: Int, val height: Int) {
    class Level(val width: Int, val height: Int) {
        val pixels = FloatArray(width * height)
    }

    val levels = List(LEVELS) { Level(width shr it, height shr it) }
    private var colors = IntArray(0)

    /** Reads RGBA pixels, two by two, so [pixels] is twice as wide and high as this picture. */
    fun read(pixels: ByteBuffer) {
        val row = width * 2
        if (colors.size != row * height * 2) colors = IntArray(row * height * 2)
        pixels.order(ByteOrder.LITTLE_ENDIAN).asIntBuffer().get(colors)
        val out = levels[0].pixels
        for (y in 0 until height) {
            var at = y * 2 * row
            for (x in 0 until width) {
                // Four pixels at once: two channels fit side by side into one number.
                val p = colors[at]
                val q = colors[at + 1]
                val r = colors[at + row]
                val s = colors[at + row + 1]
                val redBlue = (p and RB) + (q and RB) + (r and RB) + (s and RB)
                val green = (p and G) + (q and G) + (r and G) + (s and G)
                out[y * width + x] = ((redBlue and 0xffff) + (redBlue ushr 16) + (green shr 7)) / 16f
                at += 2
            }
        }
        for (i in 1 until LEVELS) halve(levels[i - 1], levels[i])
    }

    private fun halve(from: Level, to: Level) {
        val w = from.width
        for (y in 0 until to.height) {
            var at = y * 2 * w
            for (x in 0 until to.width) {
                to.pixels[y * to.width + x] = (from.pixels[at] + from.pixels[at + 1] +
                    from.pixels[at + w] + from.pixels[at + w + 1]) / 4f
                at += 2
            }
        }
    }

    companion object {
        const val LEVELS = 3
        private const val RB = 0x00ff00ff
        private const val G = 0x0000ff00
    }
}

/**
 * Finds out how a face moved from one picture to the next. It is far quicker than searching for
 * the face again, so it can be done for every single picture: first the face as a whole is
 * looked for nearby, then each point is followed on its own, and what most points agree on counts.
 */
class FaceMotion {
    private val window = FloatArray(SIDE * SIDE)
    private val slopeX = FloatArray(SIDE * SIDE)
    private val slopeY = FloatArray(SIDE * SIDE)

    /** [points] are x,y pairs in [from]; [guess] is roughly where they went. */
    fun find(from: GrayPicture, to: GrayPicture, points: FloatArray, guess: Move): Move {
        val count = points.size / 2
        if (count < 4) return guess
        val start = shifted(from, to, points, guess)
        val moved = FloatArray(points.size)
        val trust = FloatArray(count)
        for (i in 0 until count) {
            val x = points[i * 2]
            val y = points[i * 2 + 1]
            follow(from, to, x, y, start.x(x, y), start.y(x, y), i, moved, trust)
        }
        return agree(points, moved, trust, start)
    }

    /** Tries places around [guess] and takes the one where the face looks most alike. */
    private fun shifted(from: GrayPicture, to: GrayPicture, points: FloatArray, guess: Move): Move {
        val scale = 1f / (1 shl TOP)
        val a = from.levels[TOP]
        val b = to.levels[TOP]
        var left = Float.MAX_VALUE
        var top = Float.MAX_VALUE
        var right = -Float.MAX_VALUE
        var bottom = -Float.MAX_VALUE
        for (i in points.indices step 2) {
            left = min(left, points[i])
            right = max(right, points[i])
            top = min(top, points[i + 1])
            bottom = max(bottom, points[i + 1])
        }
        val cx = (left + right) / 2
        val cy = (top + bottom) / 2
        val gx = Math.round((guess.x(cx, cy) - cx) * scale)
        val gy = Math.round((guess.y(cx, cy) - cy) * scale)
        val x0 = (left * scale).toInt().coerceIn(0, a.width - 1)
        val x1 = (right * scale).toInt().coerceIn(0, a.width - 1)
        val y0 = (top * scale).toInt().coerceIn(0, a.height - 1)
        val y1 = (bottom * scale).toInt().coerceIn(0, a.height - 1)
        var best = Float.MAX_VALUE
        var bestX = 0
        var bestY = 0
        for (sy in -REACH..REACH) for (sx in -REACH..REACH) {
            val dx = gx + sx
            val dy = gy + sy
            var n = 0
            var sum = 0f
            var squares = 0f
            for (y in max(y0, -dy)..min(y1, b.height - 1 - dy)) {
                for (x in max(x0, -dx)..min(x1, b.width - 1 - dx)) {
                    val d = a.pixels[y * a.width + x] - b.pixels[(y + dy) * b.width + x + dx]
                    sum += d
                    squares += d * d
                    n++
                }
            }
            if (n * 3 < (x1 - x0 + 1) * (y1 - y0 + 1)) continue
            // Without the average, so a change of exposure does not count. Near is likelier than far.
            val score = ((squares - sum * sum / n) / n + 1f) * (1f + 0.004f * (sx * sx + sy * sy))
            if (score < best) {
                best = score
                bestX = sx
                bestY = sy
            }
        }
        val step = (1 shl TOP).toFloat()
        return Move(
            guess.xx, guess.xy, guess.yx, guess.yy, guess.tx + bestX * step, guess.ty + bestY * step,
        )
    }

    /** Lucas-Kanade: slides a small window until it matches, from the smallest picture up. */
    private fun follow(
        from: GrayPicture, to: GrayPicture, x: Float, y: Float, startX: Float, startY: Float,
        i: Int, moved: FloatArray, trust: FloatArray,
    ) {
        var goX = startX
        var goY = startY
        for (l in TOP downTo 0) {
            val scale = 1f / (1 shl l)
            val a = from.levels[l]
            val b = to.levels[l]
            // Middles of pixels, not their corners.
            val px = (x + 0.5f) * scale - 0.5f
            val py = (y + 0.5f) * scale - 0.5f
            var qx = (goX + 0.5f) * scale - 0.5f
            var qy = (goY + 0.5f) * scale - 0.5f
            if (!inside(a, px, py) || !inside(b, qx, qy)) return
            var xx = 0f
            var xy = 0f
            var yy = 0f
            var mean = 0f
            var k = 0
            for (v in -HALF..HALF) for (u in -HALF..HALF) {
                val sx = (at(a, px + u + 1, py + v) - at(a, px + u - 1, py + v)) / 2
                val sy = (at(a, px + u, py + v + 1) - at(a, px + u, py + v - 1)) / 2
                val c = at(a, px + u, py + v)
                window[k] = c
                slopeX[k] = sx
                slopeY[k] = sy
                mean += c
                xx += sx * sx
                xy += sx * sy
                yy += sy * sy
                k++
            }
            mean /= k
            val det = xx * yy - xy * xy
            val weakest = (xx + yy - sqrt((xx - yy) * (xx - yy) + 4 * xy * xy)) / 2 / k
            if (weakest < 0.4f) {
                // Nothing to hold on to here.
                if (l == 0) return
                continue
            }
            var left = 0f
            for (turn in 0 until TURNS) {
                var other = 0f
                k = 0
                for (v in -HALF..HALF) for (u in -HALF..HALF) other += at(b, qx + u, qy + v)
                other /= SIDE * SIDE
                var ex = 0f
                var ey = 0f
                left = 0f
                for (v in -HALF..HALF) for (u in -HALF..HALF) {
                    val d = (window[k] - mean) - (at(b, qx + u, qy + v) - other)
                    ex += d * slopeX[k]
                    ey += d * slopeY[k]
                    left += abs(d)
                    k++
                }
                val stepX = (yy * ex - xy * ey) / det
                val stepY = (xx * ey - xy * ex) / det
                qx += stepX
                qy += stepY
                if (!inside(b, qx, qy)) return
                if (stepX * stepX + stepY * stepY < 0.0009f) break
            }
            goX = (qx + 0.5f) / scale - 0.5f
            goY = (qy + 0.5f) / scale - 0.5f
            if (l == 0) {
                moved[i * 2] = goX
                moved[i * 2 + 1] = goY
                trust[i] = 1f / (1f + left / k / 4f)
            }
        }
    }

    /** The move that most points agree on; points that went elsewhere lose their say. */
    private fun agree(points: FloatArray, moved: FloatArray, trust: FloatArray, start: Move): Move {
        val count = trust.size
        val say = trust.copyOf()
        var move = start
        for (round in 0 until 6) {
            // At first only points that stayed near the first guess are believed.
            if (round > 0) {
                val width = if (round < 3) 4f else 1.5f
                for (i in 0 until count) {
                    val dx = move.x(points[i * 2], points[i * 2 + 1]) - moved[i * 2]
                    val dy = move.y(points[i * 2], points[i * 2 + 1]) - moved[i * 2 + 1]
                    val t = (dx * dx + dy * dy) / (width * width * 9)
                    say[i] = if (t < 1f) trust[i] * (1 - t) * (1 - t) else 0f
                }
            } else {
                for (i in 0 until count) {
                    val dx = start.x(points[i * 2], points[i * 2 + 1]) - moved[i * 2]
                    val dy = start.y(points[i * 2], points[i * 2 + 1]) - moved[i * 2 + 1]
                    say[i] = trust[i] / (1f + (dx * dx + dy * dy) / 16f)
                }
            }
            var w = 0f
            var px = 0f
            var py = 0f
            var qx = 0f
            var qy = 0f
            var believed = 0
            for (i in 0 until count) {
                val s = say[i]
                if (s > 0.05f) believed++
                w += s
                px += s * points[i * 2]
                py += s * points[i * 2 + 1]
                qx += s * moved[i * 2]
                qy += s * moved[i * 2 + 1]
            }
            if (believed < 5) return if (round == 0) start else move
            px /= w
            py /= w
            qx /= w
            qy /= w
            var spread = 0f
            var dot = 0f
            var cross = 0f
            for (i in 0 until count) {
                val ax = points[i * 2] - px
                val ay = points[i * 2 + 1] - py
                val bx = moved[i * 2] - qx
                val by = moved[i * 2 + 1] - qy
                spread += say[i] * (ax * ax + ay * ay)
                dot += say[i] * (ax * bx + ay * by)
                cross += say[i] * (ax * by - ay * bx)
            }
            if (spread < 1f) return move
            // A head cannot grow or turn much from one picture to the next.
            val a = (dot / spread).coerceIn(0.8f, 1.25f)
            val b = (cross / spread).coerceIn(-0.3f, 0.3f)
            move = Move(a, -b, b, a, qx - (a * px - b * py), qy - (b * px + a * py))
        }
        return leaned(points, moved, say, move)
    }

    /**
     * Adds to [move] what turning and scaling cannot explain: the mouth and the eyes shift against
     * each other when the head turns. Held back a little, because it needs all points at once.
     */
    private fun leaned(points: FloatArray, moved: FloatArray, say: FloatArray, move: Move): Move {
        var w = 0f
        val middle = FloatArray(4)
        for (i in say.indices) {
            val x = points[i * 2]
            val y = points[i * 2 + 1]
            w += say[i]
            middle[0] += say[i] * x
            middle[1] += say[i] * y
            middle[2] += say[i] * (moved[i * 2] - move.x(x, y))
            middle[3] += say[i] * (moved[i * 2 + 1] - move.y(x, y))
        }
        if (w < 1f) return move
        for (i in middle.indices) middle[i] /= w
        var xx = 0f
        var xy = 0f
        var yy = 0f
        val by = FloatArray(4)
        for (i in say.indices) {
            val x = points[i * 2] - middle[0]
            val y = points[i * 2 + 1] - middle[1]
            val dx = moved[i * 2] - move.x(points[i * 2], points[i * 2 + 1]) - middle[2]
            val dy = moved[i * 2 + 1] - move.y(points[i * 2], points[i * 2 + 1]) - middle[3]
            xx += say[i] * x * x
            xy += say[i] * x * y
            yy += say[i] * y * y
            by[0] += say[i] * dx * x
            by[1] += say[i] * dx * y
            by[2] += say[i] * dy * x
            by[3] += say[i] * dy * y
        }
        val hold = 0.06f * (xx + yy) + 1f
        xx += hold
        yy += hold
        val det = xx * yy - xy * xy
        fun lean(p: Float, q: Float) = ((p * yy - q * xy) / det).coerceIn(-0.2f, 0.2f)
        fun lift(p: Float, q: Float) = ((q * xx - p * xy) / det).coerceIn(-0.2f, 0.2f)
        val a = lean(by[0], by[1])
        val b = lift(by[0], by[1])
        val c = lean(by[2], by[3])
        val d = lift(by[2], by[3])
        return Move(
            move.xx + a, move.xy + b, move.yx + c, move.yy + d,
            move.tx + middle[2] - a * middle[0] - b * middle[1],
            move.ty + middle[3] - c * middle[0] - d * middle[1],
        )
    }

    private fun inside(l: GrayPicture.Level, x: Float, y: Float) =
        x >= MARGIN && y >= MARGIN && x < l.width - MARGIN - 1 && y < l.height - MARGIN - 1

    private fun at(l: GrayPicture.Level, x: Float, y: Float): Float {
        val ix = x.toInt()
        val iy = y.toInt()
        val fx = x - ix
        val fy = y - iy
        val i = iy * l.width + ix
        val p = l.pixels
        val upper = p[i] + (p[i + 1] - p[i]) * fx
        val lower = p[i + l.width] + (p[i + l.width + 1] - p[i + l.width]) * fx
        return upper + (lower - upper) * fy
    }

    private companion object {
        const val TOP = GrayPicture.LEVELS - 1

        /** In pixels of the smallest picture, so a face may jump by a fifth of the width. */
        const val REACH = 7
        const val HALF = 3
        const val SIDE = HALF * 2 + 1
        const val MARGIN = HALF + 1f
        const val TURNS = 8
    }
}

/**
 * Keeps faces in place in every picture. The search takes longer than one picture lasts, so its
 * answer is always about an earlier one: the motion since then is added, and motion alone
 * carries the face until the next answer.
 */
class FaceFollower(private val tracker: FaceTracker, width: Int, height: Int) {
    private val pool = List(5) { GrayPicture(width / 2, height / 2) }
    private val motion = FaceMotion()
    private var previous: GrayPicture? = null
    private var shown = FaceFrame.NONE
    private var points: List<FloatArray> = emptyList()

    /** For each face: from the picture it was found in to now, and from the last search to now. */
    private var moves: List<Move> = emptyList()
    private var sinceSearch: List<Move> = emptyList()

    /** [pixels] are twice the size of the gray pictures, RGBA, first row on top. */
    fun update(pixels: ByteBuffer, width: Int, height: Int): FaceFrame {
        val answer = tracker.latest
        val searched = answer.picture
        val now = pool.first { it !== previous && it !== searched && it !== tracker.searching }
        now.read(pixels)
        val before = previous
        if (answer !== shown) {
            val old = shown.shapes.mapIndexed { i, shape -> shape.chin to i }
            points = answer.shapes.map { it.trackPoints(now.width, now.height) }
            moves = answer.shapes.mapIndexed { i, shape ->
                val near = old.minByOrNull { (chin, _) -> abs(chin.x - shape.chin.x) + abs(chin.y - shape.chin.y) }
                val guess = near?.let { sinceSearch.getOrNull(it.second) } ?: Move.NONE
                if (searched == null) Move.NONE else motion.find(searched, now, points[i], guess)
            }
            sinceSearch = moves
            shown = answer
        } else if (before != null && moves.isNotEmpty()) {
            val steps = moves.mapIndexed { i, move ->
                val here = FloatArray(points[i].size)
                for (k in here.indices step 2) {
                    here[k] = move.x(points[i][k], points[i][k + 1])
                    here[k + 1] = move.y(points[i][k], points[i][k + 1])
                }
                motion.find(before, now, here, Move.NONE)
            }
            moves = moves.mapIndexed { i, move -> steps[i].after(move) }
            sinceSearch = sinceSearch.mapIndexed { i, move -> steps[i].after(move) }
        }
        previous = now
        val placed = shown.moved(moves, now.width, now.height)
        if (tracker.isIdle && tracker.latest === answer) {
            val expected = shown.shapes.mapIndexed { i, shape -> shape.moved(moves[i], now.width, now.height) }
            tracker.submit(pixels, width, height, now, expected)
            sinceSearch = moves.map { Move.NONE }
        }
        return placed
    }

    fun close() = tracker.close()
}
