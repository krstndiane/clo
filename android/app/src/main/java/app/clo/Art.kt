package app.clo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BlurMaskFilter
import android.graphics.Paint
import android.util.LruCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toAndroidRectF
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.clo.kit.CloColor
import app.clo.kit.lightStrip
import app.clo.kit.wood
import java.io.File
import kotlin.math.max
import kotlin.math.min

/** A piece ready to draw, with its soft shadow worked out once. */
class Cutout(val image: Bitmap) {
    private val blur = max(1f, max(image.width, image.height) / 34f)
    private val at = IntArray(2)
    private val shadow: Bitmap = image.extractAlpha(Paint().apply { maskFilter = BlurMaskFilter(blur, BlurMaskFilter.Blur.NORMAL) }, at)
    val bytes get() = image.byteCount + shadow.byteCount

    /** Scaled to fit `box`, resting where the bias says: -1 is top or left, 1 is bottom or right. */
    fun draw(scope: DrawScope, box: Rect, biasX: Float = 0f, biasY: Float = 0f) = scope.drawIntoCanvas { c ->
        val s = min(box.width / image.width, box.height / image.height)
        if (s <= 0) return@drawIntoCanvas
        val w = image.width * s; val h = image.height * s
        val x = box.left + (box.width - w) * (biasX + 1) / 2; val y = box.top + (box.height - h) * (biasY + 1) / 2
        val sx = x + at[0] * s; val sy = y + (at[1] + blur) * s
        c.nativeCanvas.drawBitmap(shadow, null, Rect(sx, sy, sx + shadow.width * s, sy + shadow.height * s).toAndroidRectF(), shade)
        c.nativeCanvas.drawBitmap(image, null, Rect(x, y, x + w, y + h).toAndroidRectF(), smooth)
    }

    companion object {
        private val smooth = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        private val shade = Paint(Paint.FILTER_BITMAP_FLAG).apply { color = android.graphics.Color.argb(80, 0, 0, 0) }

        private val cache = object : LruCache<String, Cutout>((Runtime.getRuntime().maxMemory() / 6).toInt()) {
            override fun sizeOf(key: String, value: Cutout) = value.bytes
        }

        /** Shelves and small looks load at half size, so a full closet fits in a small phone's memory. */
        fun cached(file: File, small: Boolean): Cutout? = cache["${file.name}$small"]

        fun load(file: File, small: Boolean): Cutout? = cached(file, small) ?: try {
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, o)
            val side = max(o.outWidth, o.outHeight)
            o.inSampleSize = if (small && side > 640) 2 else 1
            o.inJustDecodeBounds = false
            BitmapFactory.decodeFile(file.path, o)?.let(::Cutout)?.also { cache.put("${file.name}$small", it) }
        } catch (_: OutOfMemoryError) {
            cache.evictAll()
            null
        }
    }
}

/** An outfit laid out small. A jacket hangs behind on the left, shoes sit bottom right and a bag bottom left. */
fun DrawScope.look(pieces: Map<Category, Cutout>, area: Rect = Rect(Offset.Zero, size)) {
    val w = area.width; val h = area.height
    fun box(x: Float, y: Float, width: Float, height: Float) = Rect(area.left + x * w, area.top + y * h, area.left + (x + width) * w, area.top + (y + height) * h)
    val jacket = pieces[Category.Jacket]
    jacket?.draw(this, box(0f, 0.1f, 0.52f, 0.5f), biasY = -1f)
    val left = if (jacket == null) 0.08f else 0.24f; val wide = if (jacket == null) 0.84f else 0.74f
    val dress = pieces[Category.Dress]; val top = pieces[Category.Top]; val bottom = pieces[Category.Bottom]
    when {
        dress != null -> dress.draw(this, box(left, 0.09f, wide, 0.86f))
        top != null && bottom != null -> {
            bottom.draw(this, box(left, 0.505f, wide, 0.445f), biasY = -1f)
            top.draw(this, box(left, 0.09f, wide, 0.445f), biasY = 1f)
        }
        else -> (top ?: bottom)?.draw(this, box(left, 0.09f, wide, 0.86f), biasY = if (top != null) 1f else -1f)
    }
    pieces[Category.Shoes]?.draw(this, box(0.54f, 0.78f, 0.4f, 0.18f), 1f, 1f)
    pieces[Category.Bag]?.draw(this, box(0.05f, 0.7f, 0.3f, 0.26f), -1f, 1f)
}

/** Pictures made off the screen: the widget, the reminder and sharing. */
object Picture {
    fun of(width: Int, height: Int, scale: Float, draw: DrawScope.() -> Unit): Bitmap {
        val bitmap = Bitmap.createBitmap((width * scale).toInt(), (height * scale).toInt(), Bitmap.Config.ARGB_8888)
        CanvasDrawScope().draw(Density(scale), LayoutDirection.Ltr, Canvas(bitmap.asImageBitmap()), Size(bitmap.width.toFloat(), bitmap.height.toFloat()), draw)
        return bitmap
    }

    fun cutouts(closet: Closet, pieces: List<Item>) =
        pieces.reversed().mapNotNull { p -> Cutout.load(File(closet.pictures, p.image), small = true)?.let { p.category to it } }.toMap()

    /** 4:5 image of a look on wood. */
    fun share(context: Context, closet: Closet, pieces: List<Item>): Bitmap = of(400, 500, 2.7f) {
        wood()
        lightStrip()
        look(cutouts(closet, pieces), Rect(20.dp.toPx(), 0f, size.width - 20.dp.toPx(), size.height))
        drawIntoCanvas {
            it.nativeCanvas.drawText("CLO", 14.dp.toPx(), size.height - 16.dp.toPx(), Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = context.resources.getFont(R.font.dm_sans)
                fontVariationSettings = "'wght' 300"
                textSize = 14.dp.toPx()
                letterSpacing = 0.43f
                color = CloColor.Walnut.toArgb()
            })
        }
    }
}

/** A finished picture, whole and centred in `box`. */
fun DrawScope.drawFit(picture: Bitmap, box: Rect) = drawIntoCanvas {
    val s = min(box.width / picture.width, box.height / picture.height)
    val w = picture.width * s; val h = picture.height * s
    val x = box.left + (box.width - w) / 2; val y = box.top + (box.height - h) / 2
    it.nativeCanvas.drawBitmap(picture, null, Rect(x, y, x + w, y + h).toAndroidRectF(), Paint(Paint.FILTER_BITMAP_FLAG))
}
