package com.example.lumora.camera

import android.app.Activity
import android.content.ContentValues
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.PorterDuff
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import android.widget.VideoView
import java.io.File

/**
 * Custom LUMORA luxury dark Cinema Video Player (Obsidian + Champagne Gold).
 * Replaces stock Android MediaController with sleek custom transport controls,
 * 0.5x/1x playback speed, mute toggle, and direct Gallery export.
 */
class LumoraVideoPlayerActivity : Activity() {
    private val uiHandler = Handler(Looper.getMainLooper())
    private var videoView: VideoView? = null
    private var mediaPlayer: MediaPlayer? = null
    private var overlayRoot: FrameLayout? = null
    private var playPauseBtn: ImageButton? = null
    private var seekBar: SeekBar? = null
    private var currentTimeTv: TextView? = null
    private var totalTimeTv: TextView? = null
    private var muteBtn: TextView? = null
    private var speedBtn: TextView? = null

    private var isPlaying = true
    private var isMuted = false
    private var isHalfSpeed = false
    private var overlayVisible = true
    private var userSeeking = false
    private var videoPath: String = ""

    private val progressRunnable = object : Runnable {
        override fun run() {
            val vv = videoView ?: return
            if (!userSeeking && vv.duration > 0) {
                val pos = vv.currentPosition
                seekBar?.progress = pos
                currentTimeTv?.text = formatMs(pos)
            }
            uiHandler.postDelayed(this, 100L)
        }
    }

    private val autoHideRunnable = Runnable {
        if (isPlaying && overlayVisible) {
            setOverlayVisible(false)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        videoPath = intent.getStringExtra(EXTRA_VIDEO_PATH).orEmpty()
        val file = File(videoPath)
        if (videoPath.isEmpty() || !file.exists()) {
            finish()
            return
        }

        val dp = resources.displayMetrics.density
        fun px(v: Int): Int = (v * dp).toInt()

        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#080A0F"))
        }

        val vv = VideoView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
                Gravity.CENTER,
            )
            setVideoURI(Uri.fromFile(file))
            setOnPreparedListener { mp ->
                mediaPlayer = mp
                mp.isLooping = true
                seekBar?.max = mp.duration.coerceAtLeast(1)
                totalTimeTv?.text = formatMs(mp.duration)
                start()
                this@LumoraVideoPlayerActivity.isPlaying = true
                updatePlayIcon()
                scheduleAutoHide()
            }
            setOnErrorListener { _, _, _ ->
                Toast.makeText(this@LumoraVideoPlayerActivity, "Unable to play video", Toast.LENGTH_SHORT).show()
                finish()
                true
            }
        }
        videoView = vv
        root.addView(vv)

        // Tap anywhere on video to toggle controls
        val tapLayer = View(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            setOnClickListener {
                setOverlayVisible(!overlayVisible)
            }
        }
        root.addView(tapLayer)

        // Custom luxury overlay HUD
        val hud = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        overlayRoot = hud
        root.addView(hud)

        // Top Bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(16), px(40), px(16), px(16))
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(Color.parseColor("#CC080A0F"), Color.TRANSPARENT),
            )
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            )
        }

        val backBtn = ImageButton(this).apply {
            setImageResource(android.R.drawable.ic_media_previous)
            setColorFilter(Color.WHITE)
            background = pillBg("#88151A24", "#292D38", px(20))
            layoutParams = LinearLayout.LayoutParams(px(40), px(40))
            setOnClickListener { finish() }
        }

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(12), 0, px(12), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val titleTv = TextView(this).apply {
            text = "LUMORA CINEMA"
            setTextColor(Color.parseColor("#D6B779"))
            textSize = 11f
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.14f
        }
        val subTv = TextView(this).apply {
            text = file.name
            setTextColor(Color.parseColor("#D8DCE5"))
            textSize = 13f
            maxLines = 1
        }
        titleCol.addView(titleTv)
        titleCol.addView(subTv)

        val saveBtn = TextView(this).apply {
            text = "Save"
            setTextColor(Color.parseColor("#080A0F"))
            textSize = 12f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(px(16), px(8), px(16), px(8))
            background = pillBg("#D6B779", "#D6B779", px(18))
            setOnClickListener {
                saveVideoToGallery(file)
            }
        }

        topBar.addView(backBtn)
        topBar.addView(titleCol)
        topBar.addView(saveBtn)
        hud.addView(topBar)

        // Center Play/Pause Glass Button
        val centerPlay = ImageButton(this).apply {
            setImageResource(android.R.drawable.ic_media_pause)
            setColorFilter(Color.parseColor("#D6B779"))
            background = pillBg("#B3151A24", "#66D6B779", px(34))
            layoutParams = FrameLayout.LayoutParams(px(68), px(68), Gravity.CENTER)
            setOnClickListener {
                togglePlayPause()
                scheduleAutoHide()
            }
        }
        playPauseBtn = centerPlay
        hud.addView(centerPlay)

        // Bottom Transport & Control Card
        val bottomWrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(16), px(16), px(16), px(28))
            background = GradientDrawable(
                GradientDrawable.Orientation.BOTTOM_TOP,
                intArrayOf(Color.parseColor("#EB080A0F"), Color.TRANSPARENT),
            )
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        val timeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(4), 0, px(4), px(4))
        }
        val curTv = TextView(this).apply {
            text = "00:00"
            setTextColor(Color.WHITE)
            textSize = 12f
            typeface = Typeface.MONOSPACE
        }
        val spacer = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        }
        val totTv = TextView(this).apply {
            text = "00:00"
            setTextColor(Color.parseColor("#929BAA"))
            textSize = 12f
            typeface = Typeface.MONOSPACE
        }
        currentTimeTv = curTv
        totalTimeTv = totTv
        timeRow.addView(curTv)
        timeRow.addView(spacer)
        timeRow.addView(totTv)

        val sb = SeekBar(this).apply {
            progressTintList = ColorStateList.valueOf(Color.parseColor("#D6B779"))
            thumbTintList = ColorStateList.valueOf(Color.parseColor("#D6B779"))
            progressBackgroundTintList = ColorStateList.valueOf(Color.parseColor("#292D38"))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                thumb.setColorFilter(Color.parseColor("#D6B779"), PorterDuff.Mode.SRC_IN)
            }
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, progress: Int, fromUser: Boolean) {
                    if (fromUser) {
                        currentTimeTv?.text = formatMs(progress)
                        videoView?.seekTo(progress)
                    }
                }
                override fun onStartTrackingTouch(s: SeekBar?) {
                    userSeeking = true
                    uiHandler.removeCallbacks(autoHideRunnable)
                }
                override fun onStopTrackingTouch(s: SeekBar?) {
                    userSeeking = false
                    scheduleAutoHide()
                }
            })
        }
        seekBar = sb

        val pillsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, px(10), 0, 0)
        }

        val mBtn = TextView(this).apply {
            text = "Sound On"
            setTextColor(Color.parseColor("#D8DCE5"))
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(px(14), px(7), px(14), px(7))
            background = pillBg("#CC151A24", "#292D38", px(16))
            setOnClickListener {
                toggleMute()
                scheduleAutoHide()
            }
        }
        muteBtn = mBtn

        val spBtn = TextView(this).apply {
            text = "1.0x Speed"
            setTextColor(Color.parseColor("#D6B779"))
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            setPadding(px(14), px(7), px(14), px(7))
            background = pillBg("#CC151A24", "#55D6B779", px(16))
            val lp = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { marginStart = px(10) }
            layoutParams = lp
            setOnClickListener {
                toggleSpeed()
                scheduleAutoHide()
            }
        }
        speedBtn = spBtn

        pillsRow.addView(mBtn)
        pillsRow.addView(spBtn)

        bottomWrap.addView(timeRow)
        bottomWrap.addView(sb)
        bottomWrap.addView(pillsRow)
        hud.addView(bottomWrap)

        setContentView(root)
        uiHandler.post(progressRunnable)
    }

    override fun onDestroy() {
        uiHandler.removeCallbacksAndMessages(null)
        runCatching { videoView?.stopPlayback() }
        super.onDestroy()
    }

    private fun togglePlayPause() {
        val vv = videoView ?: return
        if (isPlaying) {
            vv.pause()
            isPlaying = false
        } else {
            vv.start()
            isPlaying = true
        }
        updatePlayIcon()
    }

    private fun updatePlayIcon() {
        playPauseBtn?.setImageResource(
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
        )
    }

    private fun toggleMute() {
        val mp = mediaPlayer ?: return
        isMuted = !isMuted
        val vol = if (isMuted) 0f else 1f
        mp.setVolume(vol, vol)
        muteBtn?.text = if (isMuted) "Muted" else "Sound On"
        muteBtn?.setTextColor(
            Color.parseColor(if (isMuted) "#FF5252" else "#D8DCE5"),
        )
    }

    private fun toggleSpeed() {
        val mp = mediaPlayer ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            isHalfSpeed = !isHalfSpeed
            val rate = if (isHalfSpeed) 0.5f else 1.0f
            runCatching {
                mp.playbackParams = mp.playbackParams.setSpeed(rate)
            }
            speedBtn?.text = if (isHalfSpeed) "0.5x Slow" else "1.0x Speed"
        }
    }

    private fun setOverlayVisible(visible: Boolean) {
        overlayVisible = visible
        overlayRoot?.animate()
            ?.alpha(if (visible) 1f else 0f)
            ?.setDuration(180)
            ?.withEndAction {
                overlayRoot?.visibility = if (visible) View.VISIBLE else View.GONE
            }
            ?.start()
        if (visible) {
            overlayRoot?.visibility = View.VISIBLE
            scheduleAutoHide()
        }
    }

    private fun scheduleAutoHide() {
        uiHandler.removeCallbacks(autoHideRunnable)
        if (isPlaying) {
            uiHandler.postDelayed(autoHideRunnable, 3000L)
        }
    }

    private fun saveVideoToGallery(file: File) {
        Thread {
            runCatching {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                    put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DCIM}/LUMORA")
                    }
                }
                val uri = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                    ?: error("MediaStore insert failed")
                contentResolver.openOutputStream(uri)?.use { out ->
                    file.inputStream().use { input -> input.copyTo(out) }
                }
            }.onSuccess {
                uiHandler.post {
                    Toast.makeText(this, "Saved to Gallery", Toast.LENGTH_SHORT).show()
                }
            }.onFailure {
                uiHandler.post {
                    Toast.makeText(this, "Save failed", Toast.LENGTH_SHORT).show()
                }
            }
        }.start()
    }

    private fun pillBg(fillHex: String, strokeHex: String, radiusPx: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusPx.toFloat()
            setColor(Color.parseColor(fillHex))
            setStroke((1.2f * resources.displayMetrics.density).toInt(), Color.parseColor(strokeHex))
        }
    }

    private fun formatMs(ms: Int): String {
        val totalSec = (ms / 1000).coerceAtLeast(0)
        val m = (totalSec / 60).toString().padStart(2, '0')
        val s = (totalSec % 60).toString().padStart(2, '0')
        return "$m:$s"
    }

    companion object {
        const val EXTRA_VIDEO_PATH = "video_path"
    }
}
