package app.clo

import java.time.LocalDate

private const val DAY = 86_400_000.0

/** What the stylist needs to know about a piece. */
data class Piece(val id: String, val category: Category, val warmth: Warmth, val closed: Boolean, val tones: List<Tone>, val lastWorn: Long?)

/** Pairs the person has an opinion on. */
class Taste(
    val blocked: Set<Pair> = emptySet(),
    /** Worn together in a saved look. */
    val liked: Set<Pair> = emptySet(),
) {
    constructor(clashes: List<Pair>, looks: List<Look>) : this(clashes.toSet(), looks.flatMap { Pair.all(it.itemIDs) }.toSet())
}

/**
 * Picks an outfit: a top and bottom or a dress, with shoes, and maybe a jacket and a bag.
 * Same day + same shuffle count = same outfit, so Today is stable across launches.
 */
object Stylist {
    class Result(
        /** Best first, each unlike the ones just before it. Shuffle walks down. */
        val outfits: List<Outfit>,
        /** Every outfit left has a pair the person blocked. */
        val onlyBlocked: Boolean = false,
    )

    class Picked(val outfit: Worn, val onlyBlocked: Boolean = false)

    private class Scored(val piece: Piece, val score: Double)
    private class Base(val pieces: List<Piece>, val score: Double) { val ids = pieces.map { it.id } }

    fun score(item: Piece, weather: Weather?, today: Long): Double {
        var s = 0.0
        if (weather != null && item.category != Category.Bag) {
            if (weather.isHot) s += when (item.warmth) { Warmth.Light -> 2.5; Warmth.Medium -> 0.5; Warmth.Warm -> -2.0 }
            else if (weather.isCool) s += when (item.warmth) { Warmth.Light -> -1.0; Warmth.Medium -> 0.5; Warmth.Warm -> 1.5 }
            if (weather.rainText != null && item.category == Category.Shoes) s += if (item.closed) 2.0 else -3.0
        }
        // Rotate: rest what was just worn, nudge what was skipped. Today's own wear doesn't count.
        val last = item.lastWorn
        if (last != null && last < today) {
            val days = (today - last) / DAY
            if (days < 3) s -= (3 - days) * 0.8 else if (days > 14) s += 0.5
        }
        return s
    }

    /** Best first. Pieces far below the best are dropped so Shuffle never offers a wool layer in 33°. */
    private fun ranked(pieces: List<Piece>, category: Category, weather: Weather?, day: String, today: Long, all: Boolean): List<Scored> {
        val scored = pieces.filter { it.category == category }
            .map { Scored(it, score(it, weather, today) + jitter(day, it.id)) }
            .sortedByDescending { it.score }
        val best = scored.firstOrNull()?.score ?: return emptyList()
        return if (all) scored else scored.filter { it.score >= best - 3 }
    }

    /** @param wide looks past the front of each rack, for when skipped pairs rule everything else out. */
    fun suggest(
        pieces: List<Piece>, weather: Weather?, choice: Choice = Choice(), date: LocalDate, today: LocalDate = date,
        taste: Taste = Taste(), wide: Boolean = false, most: Int = 40,
    ): Result {
        val fixed = choice.fixed; val day = date.toString(); val start = today.millis
        fun row(c: Category): List<Scored> {
            pieces.find { it.id == fixed[c] && it.category == c }?.let { return listOf(Scored(it, 0.0)) }
            // 8 tops, 8 bottoms and 8 shoes is 512 outfits. 20 of each is 8,000, only when needed.
            val r = ranked(pieces, c, weather, day, start, all = wide)
            if (!wide) return r.take(8)
            // Least skipped first, or 20 skipped tops could hide the one that works.
            return r.sortedBy { o -> taste.blocked.count { it.has(o.piece.id) } }.take(20)
        }
        val tops = row(Category.Top); val bottoms = row(Category.Bottom); val dresses = row(Category.Dress); val shoes = row(Category.Shoes)

        val clothes = mutableListOf<Base>()
        if (Category.Dress !in fixed) for (t in tops) for (b in bottoms) {
            clothes += Base(listOf(t.piece, b.piece), t.score + b.score + sit(t.piece, b.piece, taste))
        }
        // A dress does the work of two pieces, so it counts twice.
        if (Category.Top !in fixed && Category.Bottom !in fixed) for (d in dresses) clothes += Base(listOf(d.piece), d.score * 2 + 0.25)
        // Half an outfit is better than none while the closet is filling up.
        if (clothes.isEmpty()) for (p in tops + bottoms) clothes += Base(listOf(p.piece), p.score)

        var all: List<Base> = if (clothes.isEmpty() || shoes.isEmpty()) clothes + shoes.map { Base(listOf(it.piece), it.score) }
        else clothes.flatMap { c ->
            shoes.map { s ->
                // Shoes matter less than the clothes to each other.
                val match = c.pieces.sumOf { sit(it, s.piece, taste) } / c.pieces.size * 0.6
                Base(c.pieces + s.piece, c.score + s.score + match)
            }
        }
        if (all.isEmpty()) return Result(emptyList())

        var onlyBlocked = false
        if (taste.blocked.isNotEmpty()) {
            // A jacket or bag the person chose counts too.
            val chosen = Category.extras.mapNotNull { fixed[it] }
            val fine = all.filter { o -> Pair.all(o.ids + chosen).none { it in taste.blocked } }
            if (fine.isNotEmpty()) all = fine
            else if (!wide) return suggest(pieces, weather, choice, date, today, taste, wide = true, most = most)
            else onlyBlocked = true
        }

        // Each next outfit gives up a little score to look different from the last three.
        val left = all.sortedByDescending { it.score }.take(600).toMutableList()
        val order = mutableListOf<Base>()
        val held = fixed.values.toSet()
        while (order.size < most && left.isNotEmpty()) {
            val recent = order.takeLast(3).flatMap { it.ids }.filter { it !in held }
            val best = left.maxBy { o -> o.score - recent.count { it in o.ids } * 1.2 }
            left -= best
            order += best
        }
        val extras = Category.extras.associateWith(::row)
        return Result(order.map { base ->
            val worn = base.pieces.toMutableList()
            for ((c, options) in extras) extra(c, options, worn, weather, choice, taste)?.let { worn += it }
            worn.associate { it.category to it.id }
        }, onlyBlocked)
    }

    /** A bag whenever there is one. A jacket only when it's cool, or when the person asks. */
    private fun extra(c: Category, options: List<Scored>, worn: List<Piece>, weather: Weather?, choice: Choice, taste: Taste): Piece? {
        if (c in choice.without) return null
        if (c in choice.fixed) return options.firstOrNull()?.piece
        if (c == Category.Jacket && weather?.isCool != true) return null
        return options.filter { o -> worn.none { Pair.of(it.id, o.piece.id) in taste.blocked } }
            .maxByOrNull { o -> o.score + worn.sumOf { sit(it, o.piece, taste) } / worn.size.coerceAtLeast(1) }?.piece
    }

    /** How two pieces sit together: their colours, plus a nudge if they share a saved look. */
    private fun sit(a: Piece, b: Piece, taste: Taste) = Tone.match(a.tones, b.tones) + if (Pair.of(a.id, b.id) in taste.liked) 0.4 else 0.0

    /** Pieces the day's dress code lets you wear. */
    fun allowed(items: List<Item>, code: DressCode) =
        if (code == DressCode.Campus) items.filter { it.campusOK && (it.category != Category.Shoes || it.closed) } else items

    fun pick(
        items: List<Item>, weather: Weather?, choice: Choice = Choice(), shuffle: Int = 0, date: LocalDate,
        today: LocalDate = LocalDate.now(), code: DressCode = DressCode.Free, taste: Taste = Taste(),
    ): Picked {
        if (code == DressCode.Uniform) return Picked(emptyMap())
        val mine = allowed(items, code).associateBy { it.id }
        val r = suggest(mine.values.map { it.piece }, weather, choice, date, today, taste)
        if (r.outfits.isEmpty()) return Picked(emptyMap())
        return Picked(r.outfits[shuffle % r.outfits.size].mapValues { mine.getValue(it.value) }, r.onlyBlocked)
    }

    /**
     * Why this outfit works. It never argues with CLO's own pick.
     * @param options what could be worn instead
     * @param picked the person chose the top or dress, not CLO
     * @param onScreen the weather is already showing next to this line. In the reminder it isn't.
     */
    fun reason(
        outfit: Worn, weather: Weather?, today: LocalDate, code: DressCode = DressCode.Free, onlyBlocked: Boolean = false,
        options: List<Item> = emptyList(), picked: Boolean = false, onScreen: Boolean = false,
    ): String {
        if (onlyBlocked) return "Only pairs you skipped are left."
        val campus = code == DressCode.Campus
        val end = if (campus) ", OK for campus." else "."; val tail = if (campus) " OK for campus." else ""
        // Today has room for how it feels. The reminder is read without the clothes next to it.
        val feels = if (onScreen && weather != null) "${weather.feelsText}. " else ""
        val main = outfit[Category.Dress] ?: outfit[Category.Top]
        val word = if (Category.Dress in outfit) "dress" else "top"
        if (weather != null) {
            weather.rainText?.let {
                val closed = outfit[Category.Shoes]?.closed == true
                if (!onScreen) return if (closed) "$it. Closed shoes may help." else "$it. Bring an umbrella."
                return "${weather.feelsText} with ${it.lowerFirst}" + (if (closed) ", so closed shoes." else ". Bring an umbrella.") + tail
            }
            if (weather.isHot && main != null) {
                if (main.warmth == Warmth.Light) return if (onScreen) "${feels}This $word is light${if (campus) " and OK for campus" else " enough for the heat"}." else "Light $word for the heat$end"
                if (options.none { it.category == main.category && it.warmth < main.warmth }) return if (onScreen) "${feels}This is your lightest $word$end" else "Your lightest $word for the heat$end"
                if (picked) return "${feels}This $word may be too warm."
            }
            if (weather.isCool && (Category.Jacket in outfit || main?.warmth == Warmth.Warm)) return if (onScreen) "${weather.feelsText}, so a warm layer.$tail" else "Warm layer for a cool day$end"
        }
        if (code == DressCode.Campus) return if (onScreen) "${feels}All OK for campus." else "Campus rules today. Closed shoes, campus-OK pieces."
        // In order, so the reminder and Today name the same piece.
        Category.entries.mapNotNull { outfit[it] }.find { p -> p.lastWorn?.let { today.millis - it > 14 * DAY } ?: false }
            ?.let { return "${feels}You haven't worn the ${it.name.lowerFirst} in a while." }
        val a = main?.tones?.firstOrNull(); val b = (outfit[Category.Bottom] ?: outfit[Category.Shoes])?.tones?.firstOrNull()
        if (a != null && b != null && a != b && Tone.match(listOf(a), listOf(b)) >= 0.25) return "$feels${a.name} and ${b.name.lowercase()} go well together."
        return if (onScreen) "${feels}Here is an idea for you." else "Here is an idea for today."
    }

    /** Small per-day tiebreak so the base outfit changes day to day. */
    fun jitter(day: String, id: String): Double {
        var z = fnv1a(day + id) + 0x9E3779B97F4A7C15uL
        z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
        z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
        z = z xor (z shr 31)
        return (z shr 11).toDouble() / (1L shl 53).toDouble() * 0.6
    }

    fun fnv1a(s: String): ULong = s.encodeToByteArray().fold(0xcbf29ce484222325uL) { h, b -> (h xor b.toUByte().toULong()) * 0x100000001b3uL }
}
