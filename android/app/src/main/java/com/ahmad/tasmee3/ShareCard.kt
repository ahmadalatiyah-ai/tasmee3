package com.ahmad.tasmee3

import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.provider.MediaStore
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.widget.Toast
import androidx.core.content.FileProvider
import java.io.File
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * A narration as a picture to share: in the app's own look, the same in light and dark, sized
 * 1080 × 1350 for Instagram and WhatsApp. As ShareCard.swift draws it on the iPhone; measures
 * here are the iPhone's points, three pixels each.
 */
object ShareCard {
    private const val K = 3f
    private const val W = 360f
    private const val H = 450f
    private const val GOLD = 0xFFE9C46A.toInt()
    private const val INK = 0xFFF3F0E8.toInt()
    private const val SOFT = 0xFFB8D9CF.toInt()

    fun draw(context: Context, h: Hadith): Bitmap {
        val bmp = Bitmap.createBitmap((W * K).toInt(), (H * K).toInt(), Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.scale(K, K)
        val ground = Paint().apply { shader = LinearGradient(0f, 0f, 0f, H, 0xFF1B4038.toInt(), 0xFF0E1416.toInt(), Shader.TileMode.CLAMP) }
        c.drawRect(0f, 0f, W, H, ground)
        val frame = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f; color = GOLD; alpha = 115 }
        c.drawRoundRect(RectF(12.5f, 12.5f, W - 12.5f, H - 12.5f), 16f, 16f, frame)

        val amiri = Typeface.createFromAsset(context.assets, "fonts/Amiri-Regular.ttf")
        val amiriBold = Typeface.createFromAsset(context.assets, "fonts/Amiri-Bold.ttf")
        val width = (W - 68f).toInt()
        val by = layout(h.by, paint(15f, GOLD, Typeface.create(Typeface.DEFAULT, Typeface.BOLD)), width)
        val src = layout(h.src, paint(11f, SOFT, Typeface.DEFAULT), width)
        val n = h.text.split(" ").size
        var size = if (n <= 12) 31f else if (n <= 20) 27f else if (n <= 30) 24f else 21f
        // Room between the top padding and the mark at the bottom.
        val room = H - 40f - 80f
        var text: StaticLayout
        while (true) {
            text = layout(h.text, paint(size, INK, amiri), width, size * 0.3f)
            if (by.height + 18f + text.height + 22f + 12f + src.height <= room || size <= 16f) break
            size -= 1f
        }
        val block = by.height + 18f + text.height + 22f + 12f + src.height
        var y = 40f + (room - block) / 2
        fun put(l: StaticLayout) { c.save(); c.translate(34f, y); l.draw(c); c.restore(); y += l.height }
        put(by); y += 18f
        put(text); y += 20f
        c.drawRoundRect(RectF(W / 2 - 18f, y, W / 2 + 18f, y + 2f), 1f, 1f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = GOLD; alpha = 153 })
        y += 2f + 12f
        put(src)

        // The mark and the name, side by side at the bottom, the mark on the right.
        val name = paint(21f, INK, amiriBold)
        val nameW = name.measureText("تسميع")
        val total = 30f + 8f + nameW
        val left = (W - total) / 2
        val baseY = H - 30f - 15f
        logo(c, left + nameW + 8f + 15f, baseY, 30f)
        c.drawText("تسميع", left, baseY + 8f, name)
        return bmp
    }

    private fun paint(size: Float, color: Int, face: Typeface) =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = size; this.color = color; typeface = face }

    private fun layout(s: String, p: TextPaint, width: Int, extra: Float = 0f): StaticLayout =
        StaticLayout.Builder.obtain(s, 0, s.length, p, width)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setLineSpacing(extra, 1f)
            .setIncludePad(true)
            .build()

    /** The app's mark, as Logo in Look.kt: a voice inside the eight-pointed star. */
    private fun logo(c: Canvas, cx: Float, cy: Float, s: Float) {
        val outer = s * 0.46f
        val inner = outer * cos(PI / 4) / cos(PI / 8)
        val star = Path()
        for (i in 0 until 16) {
            val a = i * PI / 8
            val d = if (i % 2 == 0) outer.toDouble() else inner
            val x = cx + (d * cos(a)).toFloat()
            val y = cy + (d * sin(a)).toFloat()
            if (i == 0) star.moveTo(x, y) else star.lineTo(x, y)
        }
        star.close()
        c.drawPath(star, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = s * 0.045f; color = GOLD
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })
        val bars = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF7FD8BE.toInt() }
        val w = s * 0.06f
        listOf(0.16f, 0.30f, 0.44f, 0.30f, 0.16f).forEachIndexed { i, full ->
            val bh = s * full
            val x = cx + (i - 2) * s * 0.105f - w / 2
            c.drawRoundRect(RectF(x, cy - bh / 2, x + w, cy + bh / 2), w / 2, w / 2, bars)
        }
    }

    /** The system's share sheet: Instagram, WhatsApp, and the rest. */
    fun share(context: Context, h: Hadith) {
        val dir = File(context.cacheDir, "shared").apply { mkdirs() }
        val file = File(dir, "tasmee3.png")
        file.outputStream().use { draw(context, h).compress(Bitmap.CompressFormat.PNG, 100, it) }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.share", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            // Also as clip data, so the share sheet itself may read it for its preview.
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(send, "مشاركة الرواية").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /** Into the phone's pictures, without asking for any permission (Android 10 and later). */
    val canSave = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    fun save(context: Context, h: Hadith) {
        if (!canSave) return
        val ok = runCatching {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, "tasmee3-${System.currentTimeMillis()}.png")
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Tasmee3")
            }
            val uri = context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)!!
            context.contentResolver.openOutputStream(uri)!!.use { draw(context, h).compress(Bitmap.CompressFormat.PNG, 100, it) }
        }.isSuccess
        Toast.makeText(context, if (ok) "حُفظت الصورة في الصور" else "تعذّر حفظ الصورة", Toast.LENGTH_SHORT).show()
    }
}
