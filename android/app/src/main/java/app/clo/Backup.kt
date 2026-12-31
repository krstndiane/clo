package app.clo

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.roundToInt
import org.json.JSONArray
import org.json.JSONObject

/** The closet as the server keeps it. The iPhone reads and writes the same thing (`Backup.swift`), so a change here needs a new [FORMAT]. */
data class SavedCloset(val items: List<Piece>, val looks: List<Look>, val plans: List<Plan>, val clashes: List<Pair>, val wears: List<Wear>) {
    /** A piece, and either the name of its photo or of one of CLO's own. */
    data class Piece(val item: Item, val photo: String?, val sample: String?)
    class Unreadable(why: String) : Exception(why)

    val photos get() = items.mapNotNull { it.photo }.distinct()
    val isEmpty get() = items.isEmpty() && looks.isEmpty() && plans.isEmpty() && clashes.isEmpty() && wears.isEmpty()

    fun json(): JSONObject = JSONObject()
        .put("items", JSONArray(items.map { (i, photo, sample) ->
            JSONObject().put("id", i.id).put("name", i.name).put("category", i.category.raw).put("color", i.color).put("warmth", i.warmth.raw)
                .put("closed", i.closed).put("campusOK", i.campusOK).put("added", i.added).put("lastWorn", i.lastWorn).put("wornCount", i.wornCount)
                .put("photo", photo).put("sample", sample)
        }))
        .put("looks", JSONArray(looks.map { JSONObject().put("id", it.id).put("items", JSONArray(it.itemIDs)).put("saved", it.saved) }))
        .put("plans", JSONArray(plans.map { JSONObject().put("day", it.day.toString()).put("items", JSONArray(it.itemIDs)) }))
        .put("clashes", JSONArray(clashes.map { JSONArray(listOf(it.a, it.b)) }))
        .put("wears", JSONArray(wears.map { JSONObject().put("day", it.day.toString()).put("items", JSONArray(it.itemIDs)).put("rained", it.rained) }))

    fun digest(): String = sha256(json().toString().encodeToByteArray())

    companion object {
        const val FORMAT = 1

        /** Pieces without a name for their photo yet are left as they are. [Cloud] names them before it sends anything. */
        fun of(d: Data) = SavedCloset(d.items.map { i ->
            val sample = i.photoName?.takeIf { it in Sample.assets }
            Piece(i, if (sample == null) i.photoName else null, sample)
        }, d.looks, d.plans, d.clashes, d.wears)

        fun read(j: JSONObject): SavedCloset = try {
            SavedCloset(
                j.getJSONArray("items").map { getJSONObject(it) }.map { i ->
                    val photo = i.optString("photo").ifEmpty { null }; val sample = i.optString("sample").ifEmpty { null }
                    if (sample == null && photo == null || sample != null && sample !in Sample.assets) throw Unreadable("No picture")
                    Piece(Item(
                        i.getString("name"), Category.of(i.getString("category")) ?: throw Unreadable("Unknown category"), i.getString("color"),
                        Warmth.of(i.getString("warmth")) ?: throw Unreadable("Unknown warmth"), i.getBoolean("closed"), "", i.getString("id").lowercase(), i.getLong("added"),
                        if (i.has("lastWorn") && !i.isNull("lastWorn")) i.getLong("lastWorn") else null, i.getInt("wornCount"), i.getBoolean("campusOK"), sample != null, sample ?: photo,
                    ), photo.takeIf { sample == null }, sample)
                },
                j.getJSONArray("looks").map { getJSONObject(it) }.map { Look(it.ids("items"), it.getLong("saved"), it.getString("id").lowercase()) },
                j.getJSONArray("plans").map { getJSONObject(it) }.map { Plan(LocalDate.parse(it.getString("day")), it.ids("items")) },
                j.getJSONArray("clashes").map { getJSONArray(it) }.map { Pair.of(it.getString(0).lowercase(), it.getString(1).lowercase()) },
                j.getJSONArray("wears").map { getJSONObject(it) }.map { Wear(LocalDate.parse(it.getString("day")), it.ids("items"), it.getBoolean("rained")) },
            )
        } catch (e: Unreadable) { throw e } catch (e: Exception) { throw Unreadable(e.toString()) }

        private fun JSONObject.ids(key: String) = getJSONArray(key).strings().map { it.lowercase() }

        fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        /** A changed picture gets a new name, so a saved closet never points at the wrong one. */
        fun photoName(jpeg: ByteArray, item: String) = "$item-${sha256(jpeg).take(16)}.jpg"
    }
}

/** Turns a picture into its small copy and back. Tests, which have no Bitmap, pass their own. */
interface PhotoCodec {
    fun pack(picture: ByteArray): ByteArray?
    fun unpack(jpeg: ByteArray): ByteArray?
}

/**
 * The smaller copy that goes to the account: a JPEG twice as tall as the picture. The top half is the picture,
 * the bottom half its outline, white where there is something. The same as `BackupPhoto` on the iPhone.
 */
object BackupPhoto : PhotoCodec {
    private const val SIDE = 800
    private const val LIMIT = 400 * 1024
    /** Below this it can't be seen, and JPEG makes some of its own. */
    private const val FAINT = 12

    override fun pack(picture: ByteArray): ByteArray? {
        val full = BitmapFactory.decodeByteArray(picture, 0, picture.size) ?: return null
        val scale = (SIDE.toFloat() / max(full.width, full.height)).coerceAtMost(1f)
        val w = (full.width * scale).roundToInt().coerceAtLeast(1)
        // JPEG mixes colours within blocks of 16. Whole blocks keep the picture's colours out of the outline.
        val h = (((full.height * scale).roundToInt() + 8) / 16 * 16).coerceAtLeast(16)
        val small = Bitmap.createScaledBitmap(full, w, h, true)
        val px = IntArray(w * h).also { small.getPixels(it, 0, w, 0, 0, w, h) }
        val both = Bitmap.createBitmap(stack(px), w, h * 2, Bitmap.Config.ARGB_8888)
        for (quality in listOf(80, 60, 40)) {
            val out = ByteArrayOutputStream()
            if (both.compress(Bitmap.CompressFormat.JPEG, quality, out) && out.size() <= LIMIT) return out.toByteArray()
        }
        return null
    }

    override fun unpack(jpeg: ByteArray): ByteArray? {
        val both = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)?.takeIf { it.height % 2 == 0 } ?: return null
        val w = both.width; val h = both.height
        val px = IntArray(w * h).also { both.getPixels(it, 0, w, 0, 0, w, h) }
        val out = ByteArrayOutputStream()
        Bitmap.createBitmap(unstack(px), w, h / 2, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }

    /** Pixels of the picture, then of its outline. Empty parts get the picture's own average colour, so its edges don't pick up a rim. */
    fun stack(px: IntArray): IntArray {
        var r = 0L; var g = 0L; var b = 0L; var seen = 0L
        for (p in px) if (p ushr 24 >= FAINT) { r += p shr 16 and 255; g += p shr 8 and 255; b += p and 255; seen++ }
        if (seen == 0L) seen = 1
        val empty = 0xFF shl 24 or ((r / seen).toInt() shl 16) or ((g / seen).toInt() shl 8) or (b / seen).toInt()
        return IntArray(px.size * 2) { i ->
            if (i < px.size) { if (px[i] ushr 24 < FAINT) empty else px[i] or (0xFF shl 24) } else (px[i - px.size] ushr 24).let { 0xFF shl 24 or (it shl 16) or (it shl 8) or it }
        }
    }

    fun unstack(px: IntArray): IntArray {
        val n = px.size / 2
        return IntArray(n) { i ->
            val m = px[n + i]; val mask = ((m shr 16 and 255) * 77 + (m shr 8 and 255) * 150 + (m and 255) * 29) shr 8
            val alpha = if (mask < FAINT) 0 else if (mask > 243) 255 else mask
            if (alpha == 0) 0 else alpha shl 24 or (px[i] and 0xFFFFFF)
        }
    }
}
