package app.clo

import androidx.core.graphics.ColorUtils
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** How sure the model is, 0 to 1, that each point belongs to the tapped piece. */
class Soft(val w: Int, val h: Int, val v: FloatArray) {
    /** Averaged down, so a thin strap still counts. */
    fun shrink(to: Grid) = FloatArray(to.w * to.h) { i ->
        val x = i % to.w; val y = i / to.w
        val x0 = x * w / to.w; val x1 = max(x0 + 1, (x + 1) * w / to.w); val y0 = y * h / to.h; val y1 = max(y0 + 1, (y + 1) * h / to.h)
        var sum = 0f
        for (yy in y0 until y1) for (xx in x0 until x1) sum += v[yy * w + xx]
        sum / ((x1 - x0) * (y1 - y0))
    }

    /** At any point, 0 to 1 across the picture. */
    fun at(x: Float, y: Float): Float {
        val fx = (x * w - 0.5f).coerceIn(0f, w - 1f); val fy = (y * h - 0.5f).coerceIn(0f, h - 1f)
        val x0 = fx.toInt(); val y0 = fy.toInt(); val x1 = min(x0 + 1, w - 1); val y1 = min(y0 + 1, h - 1); val dx = fx - x0; val dy = fy - y0
        return (v[y0 * w + x0] * (1 - dx) + v[y0 * w + x1] * dx) * (1 - dy) + (v[y1 * w + x0] * (1 - dx) + v[y1 * w + x1] * dx) * dy
    }
}

/** The size decisions are made at: small enough to be quick, large enough for one shoe. */
class Grid(val w: Int, val h: Int) {
    companion object {
        fun of(width: Int, height: Int, side: Int = 128) =
            if (height >= width) Grid(max(8, side * width / height), side) else Grid(side, max(8, side * height / width))
    }
}

class Mask(val w: Int, val h: Int, val on: BooleanArray = BooleanArray(w * h)) {
    val count by lazy { on.count { it } }
    val area get() = count.toDouble() / on.size

    /** The largest share of any side of the picture it runs along. */
    val edge: Double
        get() {
            val top = (0 until w).count { on[it] }; val bottom = (0 until w).count { on[(h - 1) * w + it] }
            val left = (0 until h).count { on[it * w] }; val right = (0 until h).count { on[it * w + w - 1] }
            return max(max(top, bottom).toDouble() / w, max(left, right).toDouble() / h)
        }

    val box: Box by lazy {
        var x0 = w; var x1 = 0; var y0 = h; var y1 = 0
        for (i in on.indices) if (on[i]) { val x = i % w; val y = i / w; x0 = min(x0, x); x1 = max(x1, x + 1); y0 = min(y0, y); y1 = max(y1, y + 1) }
        Box(x0.toDouble() / w, y0.toDouble() / h, x1.toDouble() / w, y1.toDouble() / h)
    }

    /** Only what is joined to this point. */
    fun part(x: Int, y: Int): Mask {
        val out = BooleanArray(on.size); val todo = IntArray(on.size); var n = 0
        fun visit(i: Int) { if (on[i] && !out[i]) { out[i] = true; todo[n++] = i } }
        visit(y * w + x)
        while (n > 0) {
            val i = todo[--n]; val cx = i % w
            if (cx > 0) visit(i - 1)
            if (cx < w - 1) visit(i + 1)
            if (i >= w) visit(i - w)
            if (i < on.size - w) visit(i + w)
        }
        return Mask(w, h, out)
    }

    /** Steps to the nearest point that is off. Outside the picture counts as off. */
    fun depth(): IntArray {
        val d = IntArray(on.size)
        fun at(x: Int, y: Int) = if (x < 0 || y < 0 || x >= w || y >= h) 0 else d[y * w + x]
        for (y in 0 until h) for (x in 0 until w) if (on[y * w + x]) {
            d[y * w + x] = min(min(at(x - 1, y) + 3, at(x, y - 1) + 3), min(at(x - 1, y - 1) + 4, at(x + 1, y - 1) + 4))
        }
        for (y in h - 1 downTo 0) for (x in w - 1 downTo 0) if (on[y * w + x]) {
            d[y * w + x] = min(d[y * w + x], min(min(at(x + 1, y) + 3, at(x, y + 1) + 3), min(at(x + 1, y + 1) + 4, at(x - 1, y + 1) + 4)))
        }
        return IntArray(d.size) { d[it] / 3 }
    }

    fun grow(by: Int): Mask {
        val far = Mask(w, h, BooleanArray(on.size) { !on[it] })
        // Off the picture isn't part of the piece.
        val d = far.depthInside()
        return Mask(w, h, BooleanArray(on.size) { d[it] <= by })
    }

    private fun depthInside(): IntArray {
        val wide = Mask(w + 2 * PAD, h + 2 * PAD, BooleanArray((w + 2 * PAD) * (h + 2 * PAD)) { true })
        for (y in 0 until h) for (x in 0 until w) wide.on[(y + PAD) * wide.w + x + PAD] = on[y * w + x]
        val d = wide.depth()
        return IntArray(on.size) { d[(it / w + PAD) * wide.w + it % w + PAD] }
    }

    fun overlap(o: Mask) = on.indices.count { on[it] && o.on[it] }
    fun alike(o: Mask): Double { val both = overlap(o); return both.toDouble() / max(1, count + o.count - both) }

    private companion object { const val PAD = 12 }
}

/** 0 to 1 from the top left. */
data class Box(val x0: Double, val y0: Double, val x1: Double, val y1: Double) {
    val width get() = x1 - x0
    val height get() = y1 - y0
    val midX get() = (x0 + x1) / 2
    val midY get() = (y0 + y1) / 2
    fun union(o: Box) = Box(min(x0, o.x0), min(y0, o.y0), max(x1, o.x1), max(y1, o.y1))
    fun around(share: Double): Box {
        val dx = width * share + 0.02; val dy = height * share + 0.02
        return Box(max(0.0, x0 - dx), max(0.0, y0 - dy), min(1.0, x1 + dx), min(1.0, y1 + dy))
    }
}

/**
 * Finds each piece in a photo of several laid out together. The model only answers "what is under this point?",
 * so CLO chooses the points: whatever looks unlike the background, then the largest empty spaces.
 * An answer counts when a second tap in its middle gives the same shape, and its rim is a real edge.
 */
object Splitter {
    class Found(val mask: Mask, val soft: Soft, /** Its middle, 0 to 1. */ val x: Float, val y: Float)

    /** @param pixels the photo at grid size, ARGB. @param tap asks the model about a point, 0 to 1. */
    fun find(grid: Grid, pixels: IntArray, budget: Int = 30, tap: (Float, Float) -> Soft): List<Found> {
        val w = grid.w; val h = grid.h; val short = min(w, h)
        val lab = Array(pixels.size) { i -> DoubleArray(3).also { p -> pixels[i].let { ColorUtils.RGBToLAB(it shr 16 and 255, it shr 8 and 255, it and 255, p) } } }
        val done = Mask(w, h); val taken = Mask(w, h)
        val found = mutableListOf<Found>()
        var taps = 0; var turn = 0
        var back: DoubleArray? = null

        fun mark(m: Mask, cx: Int, cy: Int, r: Int) {
            for (y in max(0, cy - r)..min(h - 1, cy + r)) for (x in max(0, cx - r)..min(w - 1, cx + r)) if ((x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r) m.on[y * w + x] = true
        }

        class Answer(val found: Found, val score: Double)
        /** Null when nothing joined to the point came back. */
        fun ask(x: Int, y: Int): Answer? {
            taps++
            val fx = (x + 0.5f) / w; val fy = (y + 0.5f) / h
            val soft = tap(fx, fy); val v = soft.shrink(grid)
            if (v[y * w + x] <= 0.5f) return null
            val mask = Mask(w, h, BooleanArray(v.size) { v[it] > 0.5f }).part(x, y)
            return Answer(Found(mask, soft, fx, fy), if (mask.edge > 0.12) 0.0 else crisp(mask, v, lab))
        }
        fun Answer.fits() = this.found.mask.edge <= 0.12 && this.found.mask.area in 0.004..0.7 && score > 0.65

        while (taps < budget) {
            var x = w / 2; var y = h / 2
            if (taps > 0) {
                turn++
                val open = Mask(w, h, BooleanArray(w * h) { !taken.on[it] }).depth()
                val space = open.indices.maxBy { open[it] }
                back = background(w, h, lab, done) ?: back
                val odd = unlike(w, h, lab, done, back)
                val best = odd.indices.maxBy { odd[it] }
                val room = open[space] > short / 14
                val at = if (room && (turn % 3 == 0 || odd[best] < 8)) space else if (odd[best] >= 8) best else break
                x = at % w; y = at / w
            }
            var answer = ask(x, y)
            // Floor and walls run off the photo. No need to ask about them again.
            if (answer != null && answer.found.mask.edge > 0.12) answer.found.mask.on.forEachIndexed { i, on -> if (on) done.on[i] = true }
            var sure = false
            for (attempt in 0 until 2) {
                val a = answer?.takeIf { it.fits() } ?: break
                val d = a.found.mask.depth(); val middle = d.indices.maxBy { d[it] }
                val again = ask(middle % w, middle / w)
                answer = again
                if (again != null && again.fits() && again.found.mask.alike(a.found.mask) >= 0.8) { sure = true; break }
            }
            val f = answer?.found
            if (sure && f != null && found.none { it.mask.overlap(f.mask) > 0.4 * min(it.mask.count, f.mask.count) }) {
                found += f
                f.mask.grow(3).on.forEachIndexed { i, on -> if (on) { done.on[i] = true; taken.on[i] = true } }
            }
            mark(done, x, y, 5)
            mark(taken, x, y, max(3, short / 14))
        }
        val largest = found.maxOfOrNull { it.mask.area } ?: return emptyList()
        return found.filter { it.mask.area > largest * 0.06 }
    }

    /** The usual colour around the edge of the photo. Null once that is all settled. */
    private fun background(w: Int, h: Int, lab: Array<DoubleArray>, done: Mask): DoubleArray? {
        val ring = lab.indices.filter { i -> !done.on[i] && (i % w < w / 8 || i % w >= w - w / 8 || i / w < h / 8 || i / w >= h - h / 8) }
        return if (ring.size < 20) null else DoubleArray(3) { c -> ring.map { lab[it][c] }.sorted()[ring.size / 2] }
    }

    /** How far each point is from the background, away from what is already settled. */
    private fun unlike(w: Int, h: Int, lab: Array<DoubleArray>, done: Mask, back: DoubleArray?): DoubleArray {
        val out = DoubleArray(lab.size)
        if (back == null) return out
        val far = DoubleArray(lab.size) { away(lab[it], back) }
        // The least within two steps, so rims and specks don't win.
        for (y in 3 until h - 3) for (x in 3 until w - 3) if (!done.on[y * w + x]) {
            var least = Double.MAX_VALUE
            for (dy in -2..2) for (dx in -2..2) least = min(least, far[(y + dy) * w + x + dx])
            out[y * w + x] = least
        }
        return out
    }

    private fun away(a: DoubleArray, b: DoubleArray) = sqrt((0..2).sumOf { (a[it] - b[it]) * (a[it] - b[it]) })

    /** Near 1 for a piece: the model is sure right up to the rim, and the colour changes there. Bare floor scores far less. */
    private fun crisp(m: Mask, v: FloatArray, lab: Array<DoubleArray>): Double {
        val near = m.grow(2).on
        val sure = v.indices.count { near[it] && v[it] > 0.8f }.toDouble() / max(1, v.indices.count { near[it] && v[it] > 0.2f })
        val depth = m.depth(); val around = m.grow(1).on
        var rim = 0; var weak = 0
        for (i in m.on.indices) if (m.on[i] && depth[i] == 1) {
            val inside = DoubleArray(3); val outside = DoubleArray(3); var a = 0; var b = 0
            for (y in max(0, i / m.w - 2)..min(m.h - 1, i / m.w + 2)) for (x in max(0, i % m.w - 2)..min(m.w - 1, i % m.w + 2)) {
                val j = y * m.w + x
                if (depth[j] > 1) { a++; for (c in 0..2) inside[c] += lab[j][c] } else if (!around[j]) { b++; for (c in 0..2) outside[c] += lab[j][c] }
            }
            if (a == 0 || b == 0) continue
            for (c in 0..2) { inside[c] /= a.toDouble(); outside[c] /= b.toDouble() }
            rim++
            if (away(inside, outside) < 5) weak++
        }
        return sure - if (rim == 0) 1.0 else weak.toDouble() / rim
    }

    /** Shoes back in pairs: each long and small, close in size, and nearer than one shoe apart. Nearest first. */
    fun pairs(shapes: List<Shape>): List<kotlin.Pair<Int, Int>> {
        val options = shapes.indices.flatMap { i -> (i + 1 until shapes.size).map { i to it } }.mapNotNull { (i, j) ->
            val a = shapes[i]; val b = shapes[j]
            val size = min(a.area, b.area) / max(a.area, b.area)
            val gap = max(max(max(a.box.x0, b.box.x0) - min(a.box.x1, b.box.x1), max(a.box.y0, b.box.y0) - min(a.box.y1, b.box.y1)), 0.0)
            val reach = min(max(a.box.width, a.box.height), max(b.box.width, b.box.height))
            if (size > 0.55 && gap < reach) Triple(gap, i, j) else null
        }
        val used = mutableSetOf<Int>()
        return options.sortedBy { it.first }.mapNotNull { (_, i, j) -> if (i in used || j in used) null else { used += i; used += j; i to j } }
    }
}

/** Area and box of one piece, as shares of the photo. */
class Shape(val area: Double, val box: Box) {
    /** A single shoe from above is at least twice as long as it is wide. */
    fun isNarrow(aspect: Double): Boolean {
        val w = box.width * aspect; val h = box.height
        return max(w, h) > min(w, h) * 1.9 && area < 0.08
    }
}

/** How wide a cutout is at each height, for telling a skirt from a shirt. */
class Outline(
    /** Height over width. */
    val tall: Double,
    /** Covered share of the width, top to bottom, in 20 bands. */
    val fill: List<Double>,
    /** Share of the lower half whose middle is empty: the gap between two legs. */
    val legs: Double,
    /** The same for the upper half: a bag's handles, or two shoes side by side. */
    val loop: Double = 0.0,
) {
    /** Null when it isn't clear, so the person is asked. */
    val kind: Category?
        get() {
            val start = fill[1]; val waist = fill.subList(1, 5).average(); val hem = fill.subList(15, 19).average()
            // Android has no system classifier for shoes and bags, so their shape has to say it.
            if (loop > 0.9 && legs > 0.9 || tall > 2.4 || tall < 0.42) return Category.Shoes
            if (loop > 0.5 && waist < 0.35) return Category.Bag
            // Two handles, then straight sides. Nothing worn is that square.
            val body = fill.subList(8, 17)
            if (start < 0.25 && body.min() > body.max() * 0.85) return Category.Bag
            // Long sleeves can hang past a hem and look like a short gap, but never on something tall.
            if (legs > 0.5 || legs > 0.2 && tall > 1.25) return Category.Bottom
            // As wide at the waistband as at the hem, and long: trousers folded in half, or a long skirt.
            if (start > hem * 0.6 && tall > 1.45) return Category.Bottom
            val widens = waist < hem * 0.75
            // A waistband is as wide as the hips right away. Straps and shoulders aren't.
            if (widens && start > waist * 0.8 && tall < 1.6) return Category.Bottom
            // A hood is narrow for longer than a collar, and wider than straps.
            if (widens && waist < 0.45 && start > waist * 0.6 && tall < 1.4) return Category.Jacket
            if (widens && start < waist * 0.8 && tall > 1.15) return Category.Dress
            if (tall > 1.6) return Category.Dress
            return if (tall < 1.35) Category.Top else null
        }

    companion object {
        /** @param covered 100 by 100, stretched to the cutout. */
        fun of(tall: Double, covered: BooleanArray): Outline {
            fun gap(y: Int): Boolean {
                val on = (0 until 100).filter { covered[y * 100 + it] }
                if (on.isEmpty() || on.last() - on.first() <= 30) return false
                val middle = (on.first() + on.last()) / 2
                return (middle - 6..middle + 6).any { !covered[y * 100 + it] }
            }
            return Outline(
                tall, (0 until 20).map { band -> (band * 500 until band * 500 + 500).count { covered[it] } / 500.0 },
                (50 until 95).count(::gap) / 45.0, (5 until 50).count(::gap) / 45.0,
            )
        }
    }
}

/** Tuned on iOS with 28 cutouts from phone-style and flat photos. Every name is one `Tone` knows. */
fun colorName(r: Double, g: Double, b: Double): String {
    val v = max(r, max(g, b)); val d = v - min(r, min(g, b)); val s = if (v == 0.0) 0.0 else d / v
    var h = 0.0
    if (d > 0) h = if (v == r) 60 * (((g - b) / d) % 6) else if (v == g) 60 * ((b - r) / d + 2) else 60 * ((r - g) / d + 4)
    if (h < 0) h += 360
    // Dark blues hold on to their colour longer than other darks.
    if (v < 0.14 || v < 0.32 && s < (if (h >= 195 && h < 265) 0.13 else 0.24)) return "Black"
    if (v > 0.85 && s > 0.04 && s < 0.3 && h >= 20 && h < 70) return "Cream"
    if (s < 0.1 || s < 0.16 && v > 0.42 && h >= 180 && h < 290) return if (v > 0.74) "White" else if (v > 0.42) "Grey" else "Charcoal"
    if (h >= 50 && h < 100 && s < 0.36 && v > 0.36 && v < 0.78) return "Sage"
    if (h >= 15 && h < 70 && s < 0.3 && v > 0.55) return if (v > 0.8) "Cream" else if (s > 0.13) "Beige" else "Grey"
    return when {
        h < 12 || h >= 345 -> if (s < 0.45 && v > 0.6) "Pink" else if (v < 0.42) "Burgundy" else "Red"
        h < 36 -> if (v < 0.58) "Brown" else if (s < 0.42) "Beige" else "Orange"
        h < 65 -> if (s < 0.42 && v > 0.55) "Beige" else if (v < 0.5) "Olive" else "Yellow"
        h < 165 -> if (s < 0.3 && v > 0.45) "Sage" else if (v < 0.42) "Dark green" else "Green"
        h < 195 -> "Teal"
        h < 255 -> if (v < 0.36) "Navy" else if (v < 0.48) "Indigo" else "Blue"
        h < 300 -> "Purple"
        else -> "Pink"
    }
}

/** The colour most of the piece is. An average would call a black shoe with a white sole olive. */
fun mainColor(pixels: IntArray): String? = pixels.filter { it ushr 24 > 230 }
    .groupingBy { colorName((it shr 16 and 255) / 255.0, (it shr 8 and 255) / 255.0, (it and 255) / 255.0) }.eachCount()
    .entries.sortedBy { it.key }.maxByOrNull { it.value }?.key
