package dev.tvdash.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.view.SurfaceHolder
import android.view.SurfaceView
import java.io.File

/**
 * Full-screen background photo drawn at the panel's real resolution (4K on a 4K TV).
 *
 * Android TVs run their interface, and so the WebView, at 1920×1080 and the TV scales it up,
 * which makes photos look soft. This surface sits behind the (transparent) WebView and has its
 * own 3840×2160 buffer, so photos keep their full detail. Changing photo cross-fades.
 */
class PhotoSurface(context: Context) : SurfaceView(context), SurfaceHolder.Callback {

    private val thread = HandlerThread("photo").apply { start() }
    private val worker = Handler(thread.looper)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
    private val bgColor = Color.parseColor("#0B0F1A")

    private var ready = false
    private var bufW = 1920
    private var bufH = 1080
    private var current: Bitmap? = null
    private var wanted: File? = null

    init {
        holder.addCallback(this)
        val (w, h) = panelSize()
        bufW = w; bufH = h
        holder.setFixedSize(w, h)
    }

    /** The panel's real size (the display mode), not the scaled-down interface size. */
    private fun panelSize(): Pair<Int, Int> {
        val d = display ?: (context.getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager).defaultDisplay
        val m = d.mode
        val w = maxOf(m.physicalWidth, m.physicalHeight)
        val h = minOf(m.physicalWidth, m.physicalHeight)
        return if (w >= 1920) w to h else 1920 to 1080
    }

    /** Shows [file] (cross-fade), or clears to the background colour when null. */
    fun show(file: File?) {
        wanted = file
        worker.removeCallbacksAndMessages(null)
        worker.post { render(file) }
    }

    fun release() {
        worker.removeCallbacksAndMessages(null)
        thread.quitSafely()
    }

    private fun render(file: File?) {
        if (!ready) return
        val next = file?.let { decode(it) }
        if (wanted != file) { next?.recycle(); return }
        val prev = current
        val start = SystemClock.uptimeMillis()
        val dur = 1400L
        while (true) {
            val t = ((SystemClock.uptimeMillis() - start).toFloat() / dur).coerceIn(0f, 1f)
            val a = t * t * (3 - 2 * t)  // ease in-out
            if (!drawFrame(prev, next, a)) break
            if (t >= 1f || wanted != file) break
        }
        current = next
        if (prev != null && prev !== next) prev.recycle()
    }

    private fun drawFrame(prev: Bitmap?, next: Bitmap?, a: Float): Boolean {
        val c: Canvas = try {
            if (Build.VERSION.SDK_INT >= 26) holder.lockHardwareCanvas() else holder.lockCanvas()
        } catch (_: Exception) { null } ?: return false
        try {
            c.drawColor(bgColor)
            if (prev != null) { paint.alpha = 255; drawCover(c, prev) }
            if (next != null) { paint.alpha = (a * 255).toInt(); drawCover(c, next) }
            else if (prev != null) { c.drawColor(Color.argb((a * 255).toInt(), 11, 15, 26)) }
        } finally {
            holder.unlockCanvasAndPost(c)
        }
        return true
    }

    /** Draws [b] filling the whole screen, cropping the edges like CSS background-size: cover. */
    private fun drawCover(c: Canvas, b: Bitmap) {
        val s = maxOf(bufW.toFloat() / b.width, bufH.toFloat() / b.height)
        val cw = (bufW / s).toInt(); val ch = (bufH / s).toInt()
        val x = (b.width - cw) / 2; val y = (b.height - ch) / 2
        c.drawBitmap(b, Rect(x, y, x + cw, y + ch), Rect(0, 0, bufW, bufH), paint)
    }

    /** Decodes the photo no larger than needed to cover the screen. */
    private fun decode(f: File): Bitmap? = try {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        var sample = 1
        while (o.outWidth / (sample * 2) >= bufW && o.outHeight / (sample * 2) >= bufH) sample *= 2
        BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (_: Throwable) { null }

    override fun surfaceCreated(holder: SurfaceHolder) {
        ready = true
        val f = wanted
        worker.post { current = null; render(f) }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        bufW = width; bufH = height
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        ready = false
    }
}
