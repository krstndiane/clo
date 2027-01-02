package app.clo

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.UUID

/** In the order an outfit is read out. `raw` is stored, so never rename it. */
enum class Category(val raw: String, val singular: String) {
    Top("Tops", "Top"), Bottom("Bottoms", "Bottom"), Dress("Dresses", "Dress"),
    Jacket("Jackets", "Jacket"), Shoes("Shoes", "Shoes"), Bag("Bags", "Bag");

    /** "Add a top", "Add shoes". */
    val addPhrase get() = if (this == Shoes) "shoes" else "a ${singular.lowercase()}"
    /** On a hanger, not on a shelf. */
    val hangs get() = this != Shoes && this != Bag
    /** A new piece's warmth until the person says. Most tops here are for the heat. */
    val usualWarmth get() = when (this) { Top, Dress -> Warmth.Light; Jacket -> Warmth.Warm; else -> Warmth.Medium }
    /** What can't be worn with this: a dress replaces a top and a bottom. */
    val replaces: List<Category>
        get() = when (this) { Dress -> listOf(Top, Bottom); Top, Bottom -> listOf(Dress); else -> emptyList() }

    companion object {
        /** What a first outfit needs. */
        val core = listOf(Top, Bottom, Shoes)
        /** Go with an outfit but never make one. */
        val extras = listOf(Jacket, Bag)
        fun of(raw: String) = entries.find { it.raw == raw }
    }
}

enum class Warmth(val raw: String) {
    Light("Light"), Medium("Medium"), Warm("Warm layer");
    companion object { fun of(raw: String) = entries.find { it.raw == raw } }
}

typealias Outfit = Map<Category, String>
typealias Worn = Map<Category, Item>

data class Item(
    val name: String,
    val category: Category,
    val color: String = "",
    val warmth: Warmth = Warmth.Medium,
    /** Shoes only: closed shoes are the rain-safe pick. */
    val closed: Boolean = true,
    /** File name in the closet's picture folder. */
    val image: String = "",
    val id: String = UUID.randomUUID().toString(),
    val added: Long = System.currentTimeMillis(),
    val lastWorn: Long? = null,
    val wornCount: Int = 0,
    /** False for pieces campus rules don't allow (shorts, slippers, sleeveless). */
    val campusOK: Boolean = true,
    /** CLO's own piece, not the person's. Never counts in a recap. */
    val sample: Boolean = false,
    /** What the account calls this picture: a photo's name, or one of CLO's pieces. Null until the first backup. */
    val photoName: String? = null,
) {
    val tones get() = Tone.parse(color)
    val piece get() = Piece(id, category, warmth, closed, tones, lastWorn)
}

/** IDs, not items: a deleted piece just drops out of the look. */
data class Look(val itemIDs: List<String>, val saved: Long = System.currentTimeMillis(), val id: String = UUID.randomUUID().toString()) {
    fun pieces(items: List<Item>) = items.pick(itemIDs).sortedBy { it.category }
}

/** An outfit planned for a future day. */
data class Plan(val day: LocalDate, val itemIDs: List<String>) {
    fun pieces(items: List<Item>) = items.pick(itemIDs)
}

/**
 * An outfit worn on a day. The recap is built from these: a piece only knows its last day and its count.
 * A deleted piece drops out, the day stays.
 */
data class Wear(val day: LocalDate, val itemIDs: List<String>, val rained: Boolean = false)

fun List<Item>.pick(ids: List<String>) = ids.mapNotNull { id -> find { it.id == id } }

/** Two pieces the person doesn't want suggested together. Sorted, so a pair is the same either way round. */
@ConsistentCopyVisibility
data class Pair private constructor(val a: String, val b: String) {
    fun has(id: String) = a == id || b == id
    fun other(id: String) = if (a == id) b else a

    companion object {
        fun of(x: String, y: String) = if (x < y) Pair(x, y) else Pair(y, x)
        fun all(ids: List<String>) = ids.flatMapIndexed { i, a -> ids.drop(i + 1).map { of(a, it) } }
    }
}

/** Campus dress code for each weekday, stored as 7 letters starting Sunday: F free, C campus rules, U uniform. */
enum class DressCode(val raw: Char, val title: String, val short: String) {
    Free('F', "Wear anything", "Free"), Campus('C', "Campus rules", "Campus"), Uniform('U', "Uniform", "Uniform");

    companion object {
        const val STANDARD = "FFFFFFF"
        const val CAMPUS_DETAIL = "Closed shoes, and only pieces marked OK for campus."
        fun at(weekday: Int, raw: String) = entries.find { it.raw == raw.getOrNull(weekday) } ?: Free
        fun of(date: LocalDate, raw: String) = at(date.dayOfWeek.value % 7, raw)
        fun set(code: DressCode, weekday: Int, raw: String) =
            (if (raw.length == 7) raw else STANDARD).replaceRange(weekday, weekday + 1, code.raw.toString())
    }
}

/**
 * What the person settled for today. Everything else is CLO's suggestion.
 * The only place that decides what can be worn together, so a dress never sits beside a top.
 */
@ConsistentCopyVisibility
data class Choice private constructor(
    /** Held through Shuffle. */
    val kept: Outfit,
    /** Showing now, let go by Shuffle. */
    val picks: Outfit,
    /** "No jacket", "No bag". Only when the person said so. */
    val without: Set<Category>,
) {
    constructor() : this(emptyMap(), emptyMap(), emptySet())

    val fixed: Outfit get() = picks + kept

    /** Shows a piece. A kept row stays kept, now holding the new piece. */
    fun pick(c: Category, id: String): Choice = makeRoom(c).run {
        if (c in kept || c in Category.extras) copy(kept = kept + (c to id)) else copy(picks = picks + (c to id))
    }

    fun keep(c: Category, id: String): Choice = makeRoom(c).run { copy(kept = kept + (c to id), picks = picks - c) }

    /** Lets go without changing what shows. */
    fun release(c: Category): Choice = kept[c]?.let { copy(kept = kept - c, picks = picks + (c to it)) } ?: this

    fun leaveOut(c: Category) = copy(kept = kept - c, picks = picks - c, without = without + c)

    /** Forgets one row so CLO suggests it again. The other picked rows stay as they are. */
    fun drop(c: Category, orPicked: List<Category>) = copy(kept = kept - c, picks = picks - orPicked.toSet())

    /** Holds exactly this outfit. Rows that are kept stay kept. */
    fun show(ids: Outfit) = copy(kept = ids.filterKeys { it in kept }, picks = ids.filterKeys { it !in kept })

    /** Undo: this outfit, and what had been left out with it. */
    fun restore(ids: Outfit, without: Set<Category>) = show(ids).copy(without = without)

    fun shuffle() = copy(picks = emptyMap())

    /** Drops pieces that were deleted, moved to another category or aren't allowed today. */
    fun only(allowed: List<Item>): Choice {
        fun ok(e: Map.Entry<Category, String>) = allowed.any { it.id == e.value && it.category == e.key }
        return copy(kept = kept.filter(::ok), picks = picks.filter(::ok))
    }

    private fun makeRoom(c: Category) = copy(kept = kept - c.replaces.toSet(), picks = picks - c.replaces.toSet(), without = without - c)

    /** Stored as "Tops=id,Shoes=id|Bottoms=id|Bags": kept, picks, without. */
    val raw: String
        get() {
            fun write(d: Outfit) = Category.entries.mapNotNull { c -> d[c]?.let { "${c.raw}=$it" } }.joinToString(",")
            return listOf(write(kept), write(picks), Category.entries.filter { it in without }.joinToString(",") { it.raw }).joinToString("|")
        }

    companion object {
        /** Starts a day from kept pieces. */
        fun keeping(ids: Outfit) = Category.entries.fold(Choice()) { c, k -> ids[k]?.let { c.keep(k, it) } ?: c }
        fun showing(ids: Outfit) = Choice().show(ids)
        /** Exactly these pieces, all kept: a plan or a saved look has no jacket because the person chose none. */
        fun wearing(pieces: List<Item>): Choice {
            val c = pieces.reversed().fold(Choice()) { c, p -> c.keep(p.category, p.id) }
            return c.copy(without = Category.extras.filter { it !in c.kept }.toSet())
        }

        fun of(raw: String): Choice? {
            val parts = raw.split("|")
            if (parts.size != 3) return null
            fun read(s: String) = s.split(",").mapNotNull { pair ->
                val kv = pair.split("=")
                if (kv.size == 2) Category.of(kv[0])?.let { it to kv[1] } else null
            }.toMap()
            return Choice(read(parts[0]), read(parts[1]), parts[2].split(",").mapNotNull(Category::of).toSet())
        }
    }
}

class LookStatus(val text: String, val planned: Boolean = false)

/** What to say under a look: the next plan, else the last day all of it was worn, else when it was saved. */
fun lookStatus(look: Look, pieces: List<Item>, plans: List<Plan>, today: LocalDate = LocalDate.now()): LookStatus {
    val next = plans.filter { it.day >= today && it.itemIDs.toSet() == look.itemIDs.toSet() }.minOfOrNull { it.day }
    val worn = pieces.mapNotNull { it.lastWorn?.localDate }
    return when {
        next != null -> LookStatus("Planned " + if (next == today) "today" else next.format("EEE"), planned = true)
        worn.isNotEmpty() && worn.size == pieces.size && worn.distinct().size == 1 -> LookStatus("Worn ${worn[0].ago(today)}")
        else -> LookStatus("Saved ${look.saved.localDate.format("MMM d")}")
    }
}

// Days are where the person is. UTC would still be yesterday in Manila until 8 AM.
val LocalDate.millis get() = atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
/** For a piece put on some time that day. */
val LocalDate.noon get() = atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
val Long.localDate: LocalDate get() = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()).toLocalDate()

/** The app speaks English, so its dates do too. */
fun LocalDate.format(pattern: String): String = format(DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH))

/** "today", "yesterday", "3 days ago". Counts calendar days, not hours. */
fun LocalDate.ago(today: LocalDate = LocalDate.now()) = when (val days = ChronoUnit.DAYS.between(this, today)) {
    0L -> "today"
    1L -> "yesterday"
    else -> "$days days ago"
}

fun count(n: Int, one: String, many: String = one + "s") = "$n ${if (n == 1) one else many}"

val String.lowerFirst get() = replaceFirstChar { it.lowercaseChar() }

fun names(pieces: List<Item>) = pieces.mapIndexed { i, p -> if (i == 0) p.name else p.name.lowerFirst }.joinToString(", ")

/** "Blue oxford and wide denim". Shoes and bags are left out to keep it short. */
fun shortName(pieces: List<Item>) =
    pieces.filter { it.category.hangs }.take(2).mapIndexed { i, p -> if (i == 0) p.name else p.name.lowerFirst }.joinToString(" and ")

/** AI-generated. The first nine are the website's pieces, and the starter set in onboarding. */
/** @param asset what a backup calls it, the same on every phone. */
class Sample(val art: Int, val asset: String, val name: String, val category: Category, val color: String, val warmth: Warmth) {
    companion object {
        val pieces = listOf(
            Sample(R.drawable.sample_oxford, "sample-oxford", "Blue oxford", Category.Top, "Blue", Warmth.Light),
            Sample(R.drawable.sample_knit, "sample-knit", "Striped knit", Category.Top, "Cream, black", Warmth.Medium),
            Sample(R.drawable.sample_red, "sample-red", "Red cardigan", Category.Top, "Red", Warmth.Warm),
            Sample(R.drawable.sample_jeans, "sample-jeans", "Wide denim", Category.Bottom, "Indigo", Warmth.Medium),
            Sample(R.drawable.sample_trousers, "sample-trousers", "Cream trousers", Category.Bottom, "Cream", Warmth.Light),
            Sample(R.drawable.sample_skirt, "sample-skirt", "Black skirt", Category.Bottom, "Black", Warmth.Light),
            Sample(R.drawable.sample_loafers, "sample-loafers", "Brown loafers", Category.Shoes, "Brown", Warmth.Medium),
            Sample(R.drawable.sample_sneakers, "sample-sneakers", "Cream sneakers", Category.Shoes, "Cream", Warmth.Light),
            Sample(R.drawable.sample_maryjanes, "sample-maryjanes", "Black Mary Janes", Category.Shoes, "Black", Warmth.Light),
            Sample(R.drawable.sample_dress, "sample-dress", "Sage dress", Category.Dress, "Sage", Warmth.Light),
            Sample(R.drawable.sample_hoodie, "sample-hoodie", "Grey hoodie", Category.Jacket, "Grey", Warmth.Warm),
            Sample(R.drawable.sample_tote, "sample-tote", "Canvas tote", Category.Bag, "Cream", Warmth.Light),
        )
        val starter get() = pieces.take(9)
        val assets = pieces.map { it.asset }.toSet()
    }
}
