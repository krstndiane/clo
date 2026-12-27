package app.clo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.Rect
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.ByteBufferExtractor
import com.google.mediapipe.tasks.components.containers.NormalizedKeypoint
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.interactivesegmenter.InteractiveSegmenter
import com.google.mediapipe.tasks.vision.interactivesegmenter.InteractiveSegmenter.RegionOfInterest
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteOrder
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** On-device only: lifts each piece off its background and guesses tags for the person to correct. */
object Tagger {
    /** Pictures wait in the cache until the piece is added. */
    class Result(val original: File, val cutout: File?, val category: Category?, val color: String?)
    class Photo(/** The photo as one piece. */ val whole: Result, /** Each piece in it, when there are two or more. */ val parts: List<Result>)

    private class Piece(val taps: List<Splitter.Found>, val box: Box, val shoes: Boolean)

    // One photo at a time keeps memory low.
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    private val worker = Dispatchers.Default.limitedParallelism(1)
    fun folder(context: Context) = File(context.cacheDir, "drafts")

    /** Null when the file isn't a picture. Throws an IOException when there is no room to save what it finds. */
    suspend fun analyze(context: Context, source: File): Photo? = withContext(worker) {
        val photo = open(source, 2000) ?: return@withContext null
        val original = save(context, scaled(photo, 1000), Bitmap.CompressFormat.JPEG)
        val none = Photo(Result(original, null, null, mainColor(centre(photo).pixels(48, 48))), emptyList())
        guard {
            segmenter(context).use { model ->
                val small = scaled(photo, 768); val grid = Grid.of(small.width, small.height)
                val found = Splitter.find(grid, small.pixels(grid.w, grid.h)) { x, y -> model.tap(small, x, y) }
                if (found.isEmpty()) {
                    // The middle is still the best guess for one piece.
                    val soft = model.tap(small, 0.5f, 0.5f)
                    val mask = Mask(grid.w, grid.h, soft.shrink(grid).let { v -> BooleanArray(v.size) { v[it] > 0.5f } }).part(grid.w / 2, grid.h / 2)
                    if (mask.area !in 0.02..0.85 || mask.edge > 0.5) return@use none
                    return@use Photo(result(context, model, photo, Piece(listOf(Splitter.Found(mask, soft, 0.5f, 0.5f)), mask.box, false), original), emptyList())
                }
                val aspect = small.width.toDouble() / small.height
                val pieces = joinShoes(found, aspect).sortedWith { a, b -> if (kotlin.math.abs(a.box.midY - b.box.midY) > 0.15) a.box.midY.compareTo(b.box.midY) else a.box.midX.compareTo(b.box.midX) }
                if (pieces.size == 1) return@use Photo(result(context, model, photo, pieces[0], original), emptyList())
                val parts = pieces.map { result(context, model, photo, it, null) }
                val all = Piece(found, found.map { it.mask.box }.reduce(Box::union), false)
                Photo(result(context, null, photo, all, original), parts)
            }
        } ?: none.also { checkRoom(context) }
    }

    /** The piece under one point of the photo, chosen by the person. Null when nothing is there. Throws like `analyze`. */
    suspend fun tapped(context: Context, source: File, x: Float, y: Float): Result? = withContext(worker) {
        val photo = open(source, 2000) ?: return@withContext null
        guard {
            segmenter(context).use { model ->
                val small = scaled(photo, 768); val grid = Grid.of(small.width, small.height)
                val soft = model.tap(small, x, y); val v = soft.shrink(grid)
                val gx = (x * grid.w).toInt().coerceIn(0, grid.w - 1); val gy = (y * grid.h).toInt().coerceIn(0, grid.h - 1)
                val mask = Mask(grid.w, grid.h, BooleanArray(v.size) { v[it] > 0.5f }).part(gx, gy)
                if (mask.count == 0) return@use null
                result(context, model, photo, Piece(listOf(Splitter.Found(mask, soft, x, y)), mask.box, false), null)
            }
        } ?: null.also { checkRoom(context) }
    }

    /** A full phone fails in many words, so ask it directly. */
    fun hasRoom(context: Context) = File(folder(context), "room").let { f ->
        try { Closet.write(f, ByteArray(512 * 1024)); f.delete(); true } catch (_: IOException) { false }
    }

    /** The model also fails on a full phone, and calls it something else. */
    private fun checkRoom(context: Context) { if (!hasRoom(context)) throw IOException("No room") }

    /** A photo is never lost to a phone that can't run the model. */
    private fun <T> guard(work: () -> T): T? = try { work() } catch (e: IOException) { throw e } catch (e: Exception) { null } catch (e: LinkageError) { null } catch (e: OutOfMemoryError) { null }

    private fun joinShoes(found: List<Splitter.Found>, aspect: Double): List<Piece> {
        val shapes = found.map { Shape(it.mask.area, it.mask.box) }
        val narrow = found.indices.filter { shapes[it].isNarrow(aspect) }
        val pairs = Splitter.pairs(narrow.map { shapes[it] }).map { (a, b) -> narrow[a] to narrow[b] }
        val used = pairs.flatMap { listOf(it.first, it.second) }
        return pairs.map { (a, b) -> Piece(listOf(found[a], found[b]), shapes[a].box.union(shapes[b].box), true) } +
            found.indices.filter { it !in used }.map { Piece(listOf(found[it]), shapes[it].box, false) }
    }

    /** @param model looks again up close for a cleaner rim. Null keeps the first look. */
    private fun result(context: Context, model: InteractiveSegmenter?, photo: Bitmap, piece: Piece, original: File?): Result {
        val b = piece.box.around(0.12)
        val area = Rect((b.x0 * photo.width).toInt(), (b.y0 * photo.height).toInt(), (b.x1 * photo.width).roundToInt(), (b.y1 * photo.height).roundToInt())
        val crop = scaled(Bitmap.createBitmap(photo, area.left, area.top, area.width(), area.height()), 1000)
        val w = crop.width; val h = crop.height; val px = crop.pixels(w, h)
        val alpha = FloatArray(px.size)
        var shoes = piece.shoes
        for (t in piece.taps) {
            // Only the shape that was tapped, with a little room for its soft rim.
            val own = t.mask.grow(2)
            val first = FloatArray(px.size) { i ->
                val x = (b.x0 + (i % w + 0.5) / w * b.width).toFloat(); val y = (b.y0 + (i / w + 0.5) / h * b.height).toFloat()
                if (own.on[(y * own.h).toInt().coerceAtMost(own.h - 1) * own.w + (x * own.w).toInt().coerceAtMost(own.w - 1)]) t.soft.at(x, y) else 0f
            }
            val looks = mutableListOf<FloatArray>()
            var best = first
            var x = ((t.x - b.x0) / b.width).toFloat(); var y = ((t.y - b.y0) / b.height).toFloat()
            // Two shoes count as one piece from afar and two up close, so what a closer look leaves out gets a look of its own.
            while (model != null && looks.size < 3) {
                val look = closer(model, crop, x, y) ?: break
                // The other shoe comes whole. The same piece again only fills in what the look from afar covered.
                val sure = look.count { it > 0.5f }; val again = look.indices.count { i -> look[i] > 0.5f && looks.any { it[i] > 0.5f } }
                looks += if (again < sure * 0.1) look else FloatArray(px.size) { if (first[it] > 0.3f) look[it] else 0f }
                val seen = FloatArray(px.size) { i -> looks.maxOf { it[i] } }
                val lost = lost(px, first, seen, w, h)
                if (lost == null) { best = seen; break }
                x = lost.first; y = lost.second
            }
            if (looks.size == 2 && best !== first && areShoes(looks[0], looks[1], w, h)) shoes = true
            for (i in alpha.indices) alpha[i] = max(alpha[i], best[i])
        }
        fillPinholes(alpha, w, h)
        for (i in px.indices) px[i] = px[i] and 0xFFFFFF or (((alpha[i] - 0.5f) / 0.35f).coerceIn(0f, 1f) * 255).toInt().shl(24)
        val box = opaque(px, w, h) ?: return Result(original ?: save(context, crop, Bitmap.CompressFormat.JPEG), null, null, null)
        val cut = Bitmap.createBitmap(px, w, h, Bitmap.Config.ARGB_8888).let { Bitmap.createBitmap(it, box.left, box.top, box.width(), box.height()) }
        val outline = Outline.of(cut.height.toDouble() / cut.width, cut.pixels(100, 100).let { p -> BooleanArray(p.size) { p[it] ushr 24 > 127 } })
        return Result(
            original ?: save(context, crop, Bitmap.CompressFormat.JPEG), save(context, cut, Bitmap.CompressFormat.PNG),
            if (shoes) Category.Shoes else if (piece.taps.size > 1) null else outline.kind, mainColor(cut.pixels(48, 48)),
        )
    }

    private fun closer(model: InteractiveSegmenter, crop: Bitmap, x: Float, y: Float): FloatArray? {
        val soft = model.tap(crop, x, y)
        if (soft.at(x, y) <= 0.5f) return null
        val own = Mask(soft.w, soft.h, BooleanArray(soft.v.size) { soft.v[it] > 0.3f }).part((x * soft.w).toInt().coerceIn(0, soft.w - 1), (y * soft.h).toInt().coerceIn(0, soft.h - 1))
        return FloatArray(soft.v.size) { if (own.on[it]) soft.v[it] else 0f }
    }

    /** The inside of a shoe can read as floor. A bag's handles leave a larger hole, which stays. */
    private fun fillPinholes(alpha: FloatArray, w: Int, h: Int) {
        val g = Grid.of(w, h, 160); val v = Soft(w, h, alpha).shrink(g)
        val gaps = Mask(g.w, g.h, BooleanArray(v.size) { v[it] <= 0.85f }); val small = (v.size - gaps.count) * 0.04
        val seen = Mask(g.w, g.h); val holes = Mask(g.w, g.h)
        for (i in v.indices) if (gaps.on[i] && !seen.on[i]) {
            val hole = gaps.part(i % g.w, i / g.w)
            val fill = hole.edge == 0.0 && hole.count < small
            hole.on.forEachIndexed { j, on -> if (on) { seen.on[j] = true; if (fill) holes.on[j] = true } }
        }
        if (holes.on.none { it }) return
        val wide = holes.grow(2)
        for (i in alpha.indices) if (wide.on[(i / w * g.h / h) * g.w + i % w * g.w / w]) alpha[i] = 1f
    }

    /** The middle of what a closer look left out, if that looks like the piece and not like the floor. */
    private fun lost(px: IntArray, first: FloatArray, seen: FloatArray, w: Int, h: Int): kotlin.Pair<Float, Float>? {
        val sums = Array(3) { DoubleArray(4) }
        for (i in px.indices) {
            val k = if (first[i] > 0.8f && seen[i] < 0.3f) 0 else if (seen[i] > 0.8f) 1 else if (first[i] < 0.1f && seen[i] < 0.1f) 2 else continue
            sums[k][0] += (px[i] shr 16 and 255).toDouble(); sums[k][1] += (px[i] shr 8 and 255).toDouble(); sums[k][2] += (px[i] and 255).toDouble(); sums[k][3] += 1.0
        }
        val (gone, kept, floor) = sums
        if (gone[3] < 0.06 * (kept[3] + 1) || kept[3] == 0.0 || floor[3] == 0.0) return null
        fun away(a: DoubleArray, b: DoubleArray) = (0..2).sumOf { val d = a[it] / a[3] - b[it] / b[3]; d * d }
        if (away(gone, kept) >= away(gone, floor)) return null
        val g = Grid.of(w, h)
        val left = Mask(g.w, g.h, BooleanArray(g.w * g.h) { val i = (it / g.w * h / g.h) * w + it % g.w * w / g.w; first[i] > 0.8f && seen[i] < 0.3f })
        val d = left.depth(); val middle = d.indices.maxBy { d[it] }
        return if (d[middle] < 2) null else (middle % g.w + 0.5f) / g.w to (middle / g.w + 0.5f) / g.h
    }

    /** Two long shapes of one size that don't touch. */
    private fun areShoes(a: FloatArray, b: FloatArray, w: Int, h: Int): Boolean {
        val (one, two) = listOf(a, b).map { v -> Mask(w, h, BooleanArray(v.size) { v[it] > 0.5f }) }
        fun long(m: Mask): Boolean { val x = m.box.width * w; val y = m.box.height * h; return max(x, y) > min(x, y) * 1.7 }
        val less = min(one.count, two.count)
        return less > 0.55 * max(one.count, two.count) && one.overlap(two) < 0.1 * less && long(one) && long(two)
    }

    private fun segmenter(context: Context) = InteractiveSegmenter.createFromOptions(
        context, InteractiveSegmenter.InteractiveSegmenterOptions.builder().setBaseOptions(BaseOptions.builder().setModelAssetPath("magic_touch.tflite").build())
            .setOutputConfidenceMasks(true).setOutputCategoryMask(false).build(),
    )

    private fun InteractiveSegmenter.tap(image: Bitmap, x: Float, y: Float): Soft {
        // 0.10.x takes pixels here, whatever the class is called.
        val r = segment(BitmapImageBuilder(image).build(), RegionOfInterest.create(NormalizedKeypoint.create(x * image.width, y * image.height)))
        val mask = r.confidenceMasks().get()[0]
        val values = FloatArray(mask.width * mask.height)
        ByteBufferExtractor.extract(mask).order(ByteOrder.nativeOrder()).asFloatBuffer().get(values)
        return Soft(mask.width, mask.height, values).also { mask.close() }
    }

    // Pictures

    /** Turned the right way up, and no larger than it needs to be. */
    fun open(file: File, side: Int): Bitmap? = try {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { d, info, _ ->
            val s = min(1f, side.toFloat() / max(info.size.width, info.size.height))
            d.setTargetSize(max(1, (info.size.width * s).toInt()), max(1, (info.size.height * s).toInt()))
            d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }.let { if (it.config == Bitmap.Config.ARGB_8888) it else it.copy(Bitmap.Config.ARGB_8888, false) }
    } catch (_: IOException) { null }

    private fun scaled(b: Bitmap, side: Int): Bitmap {
        val s = side.toFloat() / max(b.width, b.height)
        return if (s >= 1) b else Bitmap.createScaledBitmap(b, max(1, (b.width * s).roundToInt()), max(1, (b.height * s).roundToInt()), true)
    }

    private fun centre(b: Bitmap) = Bitmap.createBitmap(b, b.width * 35 / 100, b.height * 35 / 100, max(1, b.width * 3 / 10), max(1, b.height * 3 / 10))

    /** Halved until close, so fine patterns average out instead of speckling. */
    fun Bitmap.pixels(w: Int, h: Int): IntArray {
        var b = this
        while (b.width > w * 2 && b.height > h * 2) b = Bitmap.createScaledBitmap(b, b.width / 2, b.height / 2, true)
        if (b.width != w || b.height != h) b = Bitmap.createScaledBitmap(b, w, h, true)
        return IntArray(w * h).also { b.getPixels(it, 0, w, 0, 0, w, h) }
    }

    private fun opaque(px: IntArray, w: Int, h: Int): Rect? {
        val r = Rect(w, h, 0, 0)
        for (i in px.indices) if (px[i] ushr 24 > 60) { r.left = min(r.left, i % w); r.right = max(r.right, i % w + 1); r.top = min(r.top, i / w); r.bottom = max(r.bottom, i / w + 1) }
        return r.takeIf { it.width() > 4 && it.height() > 4 }
    }

    private fun save(context: Context, b: Bitmap, format: Bitmap.CompressFormat): File {
        val bytes = ByteArrayOutputStream()
        b.compress(format, 88, bytes)
        val file = File(folder(context), "${UUID.randomUUID()}.${if (format == Bitmap.CompressFormat.PNG) "png" else "jpg"}")
        Closet.write(file, bytes.toByteArray())
        return file
    }
}
