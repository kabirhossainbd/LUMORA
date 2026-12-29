package com.example.lumora.camera

import android.util.Range

/**
 * Keeps the live picture fluent without making it dark. Left alone, many cameras hold each
 * picture for 80 ms or more in a normal room: about 12 pictures a second. Forced to 30, the same
 * cameras refuse to raise their sensitivity enough (whatever their maximum says) and the picture
 * comes out up to five times too dark. So 30 is used only where the light allows it.
 */
class PreviewFrameRate(available: List<Range<Int>>) {
    /** From fastest to slowest; the last ones give the camera the most light. */
    val steps: List<Range<Int>> = run {
        val usable = available.filter { it.lower >= 15 && it.upper <= 30 }
        val fast = usable.filter { it.upper >= 28 }.maxByOrNull { it.lower }
        val steady = usable.filter { it.lower in 21..27 }.maxByOrNull { it.lower }
            ?: usable.filter { it != fast && it.upper >= 24 }.maxByOrNull { it.lower }
        val slow = usable.filter { it.upper <= 20 }.maxWithOrNull(compareBy({ it.upper }, { it.lower }))
        listOfNotNull(fast, steady, slow).distinct()
    }

    // Starting below the top means a dim room never opens with a dark picture.
    private var index = minOf(1, steps.size - 1)
    private var frames = 0

    /** The light reached one step up, while the slower step is on trial. */
    private var trialFrom = 0f

    /** Up to this much light the slower step is known to bring nothing. */
    private var pointlessUpTo = 0f

    val current: Range<Int>? get() = steps.getOrNull(index)

    /** Takes in one picture's settings; true when [current] changed. */
    fun onPicture(iso: Int, exposureNs: Long): Boolean {
        val range = current ?: return false
        if (++frames < SETTLE_FRAMES) return false
        val light = iso * (exposureNs / 1_000_000f)
        val atLimit = exposureNs >= 0.88e9f / range.upper
        val faster = steps.getOrNull(index - 1)
        return when {
            trialFrom > 0f -> {
                val better = light > trialFrom * 1.25f
                if (!better) pointlessUpTo = trialFrom * 1.3f
                trialFrom = 0f
                if (better) false else go(index - 1)
            }
            // The camera itself chose an exposure that fits between faster pictures.
            faster != null && exposureNs < 0.8e9f / faster.upper -> go(index - 1)
            atLimit && index < steps.size - 1 && light > pointlessUpTo -> {
                // From the top step the next one is always worth it. Further down it is a trial.
                if (index > 0) trialFrom = light
                go(index + 1)
            }
            else -> false
        }
    }

    private fun go(to: Int): Boolean {
        index = to
        frames = 0
        return true
    }

    private companion object {
        /** Long enough for the automatic exposure to come to rest after a change. */
        const val SETTLE_FRAMES = 24
    }
}
