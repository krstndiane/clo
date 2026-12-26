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
) {
    val taste get() = Taste(clashes, looks)
    val hasRoom get() = items.size < FREE_LIMIT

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

class Closet(private val dir: File) {
    private val file = File(dir, "closet.json")
    val pictures = File(dir, "pieces")
    private val writer = Executors.newSingleThreadExecutor()

    var data by mutableStateOf(load())
        private set
    /** The phone is full. Everything is still in memory, and the next change tries again. */
    var unsaved by mutableStateOf(false)
        private set

    /** Call on the main thread. */
    fun change(edit: Data.() -> Data) {
        val next = data.edit()
        if (next == data) return
        data = next
        writer.execute { write(next) }
    }

    fun update(id: String, edit: Item.() -> Item) = change { copy(items = items.map { if (it.id == id) it.edit() else it }) }

    /** The picture is safe on disk before the closet names it. */
    fun savePicture(bytes: ByteArray, type: String): String {
        val name = "${UUID.randomUUID()}.$type"
        write(File(pictures, name), bytes)
        return name
    }

    fun delete(item: Item) {
        change { copy(items = items.filter { it.id != item.id }, clashes = clashes.filter { !it.has(item.id) }) }
        writer.execute { File(pictures, item.image).delete() }
    }

    fun addSamples(context: Context, samples: List<Sample>): List<Item> {
        val new = samples.map { s ->
            Item(s.name, s.category, s.color, s.warmth, image = savePicture(context.resources.openRawResource(s.art).use { it.readBytes() }, "webp"))
        }
        change { copy(items = items + new) }
        return new
    }

    fun wipe() {
        change { Data() }
        writer.execute { pictures.deleteRecursively() }
    }

    /** Waits for writes already handed over. */
    fun flush() = writer.submit {}.get()

    private fun load(): Data {
        if (!file.exists()) return Data()
        return try {
            read(JSONObject(file.readText()))
        } catch (_: Exception) {
            // Kept beside it rather than overwritten by an empty closet.
            file.renameTo(File(dir, "closet-unreadable-${System.currentTimeMillis()}.json"))
            Data()
        }
    }

    private fun write(d: Data) {
        unsaved = try { write(file, json(d).toString().encodeToByteArray()); false } catch (_: IOException) { true }
    }

    companion object {
        private var shared: Closet? = null
        @Synchronized fun of(context: Context) = shared ?: Closet(context.applicationContext.filesDir).also { shared = it }

        /** Whole or not at all, even if the phone dies halfway. */
        fun write(to: File, bytes: ByteArray) {
            to.parentFile?.mkdirs()
            val part = File(to.path + ".part")
            FileOutputStream(part).use { it.write(bytes); it.fd.sync() }
            if (!part.renameTo(to)) throw IOException("Couldn't save ${to.name}")
        }

        fun json(d: Data): JSONObject = JSONObject()
            .put("onboarded", d.onboarded).put("codes", d.codes).put("day", d.day).put("choice", d.choice.raw).put("shuffles", d.shuffles)
            .put("items", JSONArray(d.items.map { i ->
                JSONObject().put("id", i.id).put("name", i.name).put("category", i.category.raw).put("color", i.color).put("warmth", i.warmth.raw)
                    .put("closed", i.closed).put("image", i.image).put("added", i.added).put("lastWorn", i.lastWorn).put("wornCount", i.wornCount).put("campusOK", i.campusOK)
            }))
            .put("looks", JSONArray(d.looks.map { JSONObject().put("id", it.id).put("items", JSONArray(it.itemIDs)).put("saved", it.saved) }))
            .put("plans", JSONArray(d.plans.map { JSONObject().put("day", it.day.toString()).put("items", JSONArray(it.itemIDs)) }))
            .put("clashes", JSONArray(d.clashes.map { JSONArray(listOf(it.a, it.b)) }))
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
                    )
                },
                looks = j.getJSONArray("looks").map { getJSONObject(it) }.map { Look(it.getJSONArray("items").strings(), it.getLong("saved"), it.getString("id")) },
                plans = j.getJSONArray("plans").map { getJSONObject(it) }.map { Plan(LocalDate.parse(it.getString("day")), it.getJSONArray("items").strings()) },
                clashes = j.getJSONArray("clashes").map { getJSONArray(it) }.map { p -> Pair.of(p.getString(0), p.getString(1)) },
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
