package app.clo

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.time.LocalDate
import java.util.UUID
import java.util.concurrent.Executors
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/** Everything CLO remembers. One person's closet is small, so it is one file, read whole and written whole. */
data class Data(
    val onboarded: Boolean = false,
    val items: List<Item> = emptyList(),
    val looks: List<Look> = emptyList(),
    val plans: List<Plan> = emptyList(),
    val clashes: List<Pair> = emptyList(),
    val codes: String = DressCode.STANDARD,
    /** The day `choice` and `shuffles` are for. */
    val day: String = "",
    val choice: Choice = Choice(),
    val shuffles: Int = 0,
    val sky: Sky = Sky(),
    val morning: MorningPrefs = MorningPrefs(),
    /** The wear diary, in the order it was written. A past day can be logged late. */
    val wears: List<Wear> = emptyList(),
    /** The last recap opened or dismissed, "2027-01". */
    val recapSeen: String = "",
) {
    val taste get() = Taste(clashes, looks)
    val hasRoom get() = items.size < FREE_LIMIT

    fun wore(ids: Collection<String>, day: LocalDate) = wears.any { it.day == day && it.itemIDs.toSet() == ids.toSet() }

    /** Counts the pieces as worn and writes the diary, once per outfit per day. */
    fun wearing(ids: List<String>, rained: Boolean, now: Long = System.currentTimeMillis()): Data {
        if (ids.isEmpty() || wore(ids, now.localDate)) return this
        return copy(items = items.map { if (it.id in ids) it.copy(lastWorn = maxOf(it.lastWorn ?: now, now), wornCount = it.wornCount + 1) else it }, wears = wears + Wear(now.localDate, ids, rained))
    }

    /** "Wearing it" on a reminder. It belongs to the reminder's day, even when tapped after midnight. */
    fun wearing(promise: Promise, now: Long = System.currentTimeMillis()): Data {
        val pieces = items.pick(promise.ids); val isToday = promise.day == now.localDate
        val worn = wearing(if (pieces.isEmpty()) emptyList() else promise.ids, promise.rained, if (isToday) now else promise.day.noon)
        if (worn == this || !isToday) return worn
        // Today shows what was put on, with nothing added, even if it was shuffled since or hasn't been opened yet.
        val outfit = pieces.associate { it.category to it.id }
        return worn.copy(day = promise.day.toString(), shuffles = 0, choice = Choice().restore(outfit, Category.extras.filter { it !in outfit }.toSet()))
    }

    /** Takes an entry back, however old. A piece goes back to the day before that it was worn, if the diary knows one. */
    fun without(wear: Wear): Data {
        val left = wears - wear
        return copy(wears = left, items = items.map { i ->
            if (i.id !in wear.itemIDs) return@map i
            val count = maxOf(0, i.wornCount - 1); val before = left.filter { i.id in it.itemIDs }.maxOfOrNull { it.day }
            i.copy(wornCount = count, 
                // Worn again since: that stays the last time.
                lastWorn = if (count == 0) null else if (i.lastWorn == null || i.lastWorn.localDate > wear.day) i.lastWorn else before?.noon ?: i.lastWorn,
            )
        })
    }

    /** Takes back what one [wearing] did between [before] and [after], whatever was logged since. */
    fun unwearing(before: Data, after: Data) = copy(
        items = items.map { i ->
            val a = before.items.find { it.id == i.id }; val b = after.items.find { it.id == i.id }
            if (a == null || b == null || a.wornCount == b.wornCount) i
            else i.copy(lastWorn = if (i.lastWorn == b.lastWorn) a.lastWorn else i.lastWorn, wornCount = i.wornCount - 1)
        },
        wears = wears - (after.wears - before.wears.toSet()).toSet(),
    )

    companion object { const val FREE_LIMIT = 30 }
}

data class MorningPrefs(
    val on: Boolean = false,
    /** Minutes after midnight. 6:30 AM. */
    val minutes: Int = 390,
    val asked: Boolean = false,
    /** A reminder or a widget has shown the week ahead, so Today must match it. */
    val promised: Boolean = false,
)

/** @param store writes one file, whole or not at all. Tests pass one that fails. */
class Closet(private val dir: File, private val store: (File, ByteArray) -> Unit = Companion::write) {
    private val file = File(dir, "closet.json")
    val pictures = File(dir, "pieces")
    /** Every write and delete happens here, one after another. */
    private val writer = Executors.newSingleThreadExecutor().asCoroutineDispatcher()
    private val adding = Mutex()
    /** Pictures of deleted pieces, kept until a closet without them is on disk. Only the writer touches this. */
    private val doomed = mutableSetOf<String>()

    /** closet.json can't be read or moved aside. Nothing is written or swept until it is, or its pieces would be lost for good. */
    @Volatile private var stuck = false

    var data by mutableStateOf(load())
        private set
    /** The phone is full. Everything is still in memory, and the next change tries again. */
    var unsaved by mutableStateOf(false)
        private set
    /** Goes up with every wipe, so work that began before one can tell. */
    var wipes = 0
        private set

    init {
        // CLO was closed between a picture and its closet, or halfway through a wipe.
        val named = data.items.map { it.image }.toSet()
        writer.executor.execute { if (!stuck && unreadable().isEmpty()) pictures.listFiles()?.filter { it.name !in named }?.forEach { it.delete() } }
    }

    /**
     * Shows at once and is saved right after. Call on the main thread.
     * @return true once it is on disk, false if the phone is full.
     */
    fun change(gone: List<String> = emptyList(), edit: Data.() -> Data): Deferred<Boolean> {
        val next = data.edit(); val saved = CompletableDeferred<Boolean>()
        // The same thing may still be on its way to disk.
        if (next == data && !unsaved) return saved.apply { writer.executor.execute { complete(!unsaved) } }
        data = next
        writer.executor.execute { doomed += gone; saved.complete(write(next)) }
        return saved
    }

    fun update(id: String, edit: Item.() -> Item) = change { copy(items = items.map { if (it.id == id) it.edit() else it }) }

    fun delete(items: List<Item>) = items.map { it.id }.toSet().let { ids ->
        change(items.map { it.image }) { copy(items = this.items.filter { it.id !in ids }, clashes = clashes.filter { it.a !in ids && it.b !in ids }) }
    }

    /**
     * Adds pieces with their pictures, as many as fit.
     * @param since [wipes] from before the pictures were read, so a wipe in between isn't undone.
     * @return how many, once they are on disk. Null when the phone is full: then none are added.
     */
    suspend fun add(new: List<kotlin.Pair<Item, ByteArray>>, type: String, since: Int): Int? = adding.withLock {
        if (wipes != since) return 0
        val fits = new.take((Data.FREE_LIMIT - data.items.size).coerceAtLeast(0))
        if (fits.isEmpty()) return 0
        val named = fits.map { (item, _) -> item.copy(image = "${UUID.randomUUID()}.$type") }
        val drawn = withContext(writer) {
            try { named.zip(fits) { item, (_, bytes) -> store(File(pictures, item.image), bytes) }; true }
            catch (_: IOException) { named.forEach { File(pictures, it.image).delete() }; false }
        }
        if (!drawn) return null
        if (wipes != since) return 0
        if (change { copy(items = items + named) }.await()) return named.size
        delete(named)
        null
    }

    /**
     * Swaps the whole closet for a saved one, all of it or none of it.
     * @param drawn each piece's picture and the kind of file it is, by the piece's id.
     * @param over the closet it may replace. A closet changed since is left alone.
     * @param still false once it shouldn't happen any more, such as after signing out.
     * @return false when it was changed, or null when the phone is full.
     */
    suspend fun replace(new: SavedCloset, drawn: Map<String, kotlin.Pair<ByteArray, String>>, over: SavedCloset, still: () -> Boolean = { true }): Boolean? = adding.withLock {
        val since = wipes
        fun same() = wipes == since && still() && SavedCloset.of(data) == over
        if (!same()) return false
        val named = new.items.map { it.item.copy(image = "${UUID.randomUUID()}.${drawn.getValue(it.item.id).second}") }
        // Today's choice was about the old clothes.
        fun swapped(d: Data) = d.copy(onboarded = true, items = named, looks = new.looks, plans = new.plans, clashes = new.clashes, wears = new.wears, day = "", choice = Choice(), shuffles = 0)
        fun undo() { writer.executor.execute { named.forEach { File(pictures, it.image).delete() } }; change { this } }
        val fits = withContext(writer) { try { named.forEach { store(File(pictures, it.image), drawn.getValue(it.id).first) }; true } catch (_: IOException) { false } }
        if (!fits) { undo(); return null }
        if (!same()) { undo(); return false }
        val next = swapped(data)
        // On disk before it shows, so a full phone changes nothing. The old pictures go only after the new closet is safe.
        if (!withContext(writer) { write(next) }) { undo(); return null }
        if (!same()) { unsaved = true; undo(); return false }
        // The weather may have been saved in between, with the old clothes. This goes last.
        val old = data.items.map { it.image }
        unsaved = true
        change(old) { swapped(this) }.await()
        true
    }

    /** True once everything up to now is on disk. */
    suspend fun saved(): Boolean = change { this }.await()

    /** False when the closet couldn't be deleted: then everything is still there. */
    suspend fun wipe(): Boolean {
        val before = data
        wipes++
        data = Data()
        val done = withContext(writer) {
            // The closet goes first. Pictures nothing names are swept up later; a closet naming lost pictures can't be mended.
            if (file.exists() && !file.delete()) return@withContext false
            doomed.clear()
            stuck = false
            (unreadable() + File(file.path + ".part")).forEach { it.delete() }
            pictures.deleteRecursively()
            unsaved = false
            true
        }
        if (!done) data = before
        return done
    }

    private fun unreadable() = dir.listFiles { f -> f.name.startsWith("closet-unreadable") }.orEmpty().toList()

    private fun load(): Data {
        if (!file.exists()) return Data()
        return try {
            read(JSONObject(file.readText()))
        } catch (_: Exception) {
            // Kept beside it rather than overwritten by an empty closet.
            stuck = !setAside()
            Data()
        }
    }

    private fun setAside() = file.renameTo(File(dir, "closet-unreadable-${System.currentTimeMillis()}.json"))

    private fun write(d: Data): Boolean {
        if (stuck) stuck = !setAside()
        val saved = !stuck && try { store(file, json(d).toString().encodeToByteArray()); true } catch (_: IOException) { false }
        unsaved = !saved
        if (saved) {
            val named = d.items.map { it.image }.toSet()
            doomed.filter { it !in named }.forEach { File(pictures, it).delete(); doomed -= it }
        }
        return saved
    }

    companion object {
        private var shared: Closet? = null
        @Synchronized fun of(context: Context) = shared ?: Closet(context.applicationContext.filesDir).also { shared = it }

        /** Whole or not at all, even if the phone dies halfway. */
        fun write(to: File, bytes: ByteArray) {
            to.parentFile?.mkdirs()
            val part = File(to.path + ".part")
            try {
                FileOutputStream(part).use { it.write(bytes); it.fd.sync() }
                if (!part.renameTo(to)) throw IOException("Couldn't save ${to.name}")
            } catch (e: IOException) {
                part.delete()
                throw e
            }
        }

        fun json(d: Data): JSONObject = JSONObject()
            .put("onboarded", d.onboarded).put("codes", d.codes).put("day", d.day).put("choice", d.choice.raw).put("shuffles", d.shuffles)
            .put("items", JSONArray(d.items.map { i ->
                JSONObject().put("id", i.id).put("name", i.name).put("category", i.category.raw).put("color", i.color).put("warmth", i.warmth.raw)
                    .put("closed", i.closed).put("image", i.image).put("added", i.added).put("lastWorn", i.lastWorn).put("wornCount", i.wornCount).put("campusOK", i.campusOK).put("sample", i.sample).put("photoName", i.photoName)
            }))
            .put("looks", JSONArray(d.looks.map { JSONObject().put("id", it.id).put("items", JSONArray(it.itemIDs)).put("saved", it.saved) }))
            .put("plans", JSONArray(d.plans.map { JSONObject().put("day", it.day.toString()).put("items", JSONArray(it.itemIDs)) }))
            .put("clashes", JSONArray(d.clashes.map { JSONArray(listOf(it.a, it.b)) }))
            .put("recapSeen", d.recapSeen)
            .put("wears", JSONArray(d.wears.map { JSONObject().put("day", it.day.toString()).put("items", JSONArray(it.itemIDs)).put("rained", it.rained) }))
            .put("weather", JSONObject().put("mode", d.sky.mode.title).put("live", d.sky.live?.json()).put("usesLocation", d.sky.usesLocation)
                .put("days", JSONObject().also { o -> d.sky.days.forEach { (day, w) -> o.put(day.toString(), w.json()) } }))
            .put("morning", JSONObject().put("on", d.morning.on).put("minutes", d.morning.minutes).put("asked", d.morning.asked).put("promised", d.morning.promised))

        fun read(j: JSONObject): Data {
            val w = j.getJSONObject("weather"); val m = j.getJSONObject("morning"); val days = w.getJSONObject("days")
            return Data(
                onboarded = j.getBoolean("onboarded"),
                items = j.getJSONArray("items").map { getJSONObject(it) }.map { i ->
                    Item(
                        i.getString("name"), Category.of(i.getString("category")) ?: Category.Top, i.getString("color"), Warmth.of(i.getString("warmth")) ?: Warmth.Medium,
                        i.getBoolean("closed"), i.getString("image"), i.getString("id"), i.getLong("added"),
                        if (i.has("lastWorn")) i.getLong("lastWorn") else null, i.getInt("wornCount"), i.getBoolean("campusOK"), 
                        // Before this was saved, only CLO's own pictures were webp.
                        i.optBoolean("sample", i.getString("image").endsWith(".webp")),
                        i.optString("photoName").ifEmpty { null },
                    )
                },
                looks = j.getJSONArray("looks").map { getJSONObject(it) }.map { Look(it.getJSONArray("items").strings(), it.getLong("saved"), it.getString("id")) },
                plans = j.getJSONArray("plans").map { getJSONObject(it) }.map { Plan(LocalDate.parse(it.getString("day")), it.getJSONArray("items").strings()) },
                clashes = j.getJSONArray("clashes").map { getJSONArray(it) }.map { p -> Pair.of(p.getString(0), p.getString(1)) },
                // Closets from before the diary have none.
                wears = j.optJSONArray("wears")?.map { getJSONObject(it) }.orEmpty().map { Wear(LocalDate.parse(it.getString("day")), it.getJSONArray("items").strings(), it.getBoolean("rained")) },
                recapSeen = j.optString("recapSeen"),
                codes = j.getString("codes"),
                day = j.getString("day"),
                choice = Choice.of(j.getString("choice")) ?: Choice(),
                shuffles = j.getInt("shuffles"),
                sky = Sky(
                    WeatherMode.entries.find { it.title == w.getString("mode") } ?: WeatherMode.Auto, w.optJSONObject("live")?.let(Weather::of),
                    days.keys().asSequence().associate { LocalDate.parse(it) to Weather.of(days.getJSONObject(it)) }, w.getBoolean("usesLocation"),
                ),
                morning = MorningPrefs(m.getBoolean("on"), m.getInt("minutes"), m.getBoolean("asked"), m.getBoolean("promised")),
            )
        }
    }
}

fun <T> JSONArray.map(read: JSONArray.(Int) -> T): List<T> = List(length()) { read(it) }
fun JSONArray.strings(): List<String> = List(length()) { getString(it) }
