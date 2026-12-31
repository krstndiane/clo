package app.clo

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** The same as `Community.swift`. Reviewing is on the iPhone only. */
data class Post(
    val id: String, val authorId: String, val author: String, val caption: String, val created: Long, val mine: Boolean, val liked: Boolean,
    /** Only on your own posts: "waiting" or "hidden". */
    val state: String?,
    val image: String,
) {
    companion object {
        fun of(j: JSONObject) = Post(
            j.getString("id"), j.getString("authorId"), j.getString("author"), j.getString("caption"), j.getLong("created"), j.getBoolean("mine"), j.getBoolean("liked"),
            if (j.isNull("state")) null else j.getString("state"), j.getString("image"),
        )
    }
}

/** Where this person stands with Community. */
data class Standing(val open: Boolean, val username: String? = null, val agreed: Boolean = false, val banned: Boolean = false)

/** Community's part of the server. */
class CommunityApi(private val neon: Neon) {
    private fun body(vararg pairs: kotlin.Pair<String, String>) = JSONObject(pairs.toMap()).toString().encodeToByteArray()

    /** Anyone may ask whether it is open, signed in or not. */
    suspend fun standing(signedIn: Boolean): Standing {
        if (!signedIn) return Standing(JSONObject(neon.open("community/open")).getBoolean("open"))
        val j = JSONObject(neon.call("GET", "community"))
        return Standing(j.getBoolean("open"), if (j.isNull("username")) null else j.getString("username"), j.getBoolean("agreed"), j.getBoolean("banned"))
    }
    suspend fun agree() { neon.call("PUT", "community/terms") }
    suspend fun setUsername(name: String) { neon.call("PUT", "me/username", body("username" to name)) }

    class Page(val posts: List<Post>, val next: String?)
    private fun page(text: String) = JSONObject(text).let { j -> Page(j.getJSONArray("posts").map { Post.of(getJSONObject(it)) }, if (j.isNull("next")) null else j.getString("next")) }
    suspend fun feed(before: String? = null) = page(neon.call("GET", if (before == null) "posts" else "posts?before=$before"))
    suspend fun mine() = page(neon.call("GET", "posts?mine=1")).posts
    suspend fun post(id: String) = Post.of(JSONObject(neon.call("GET", "posts/$id")))

    /** @return true when a reviewer looks at it first. */
    suspend fun publish(jpeg: ByteArray, caption: String) =
        JSONObject(neon.call("POST", "posts", body("caption" to caption, "image" to Base64.getEncoder().encodeToString(jpeg)))).optString("state") == "waiting"
    suspend fun delete(id: String) { neon.call("DELETE", "posts/$id") }
    suspend fun like(id: String, on: Boolean) { neon.call(if (on) "PUT" else "DELETE", "posts/$id/like") }
    suspend fun report(id: String, reason: String) { neon.call("POST", "posts/$id/report", body("reason" to reason)) }
    suspend fun block(person: String, on: Boolean) { neon.call(if (on) "PUT" else "DELETE", "users/$person/block") }
    /** Ids and usernames. */
    suspend fun blocked() = JSONObject(neon.call("GET", "me/blocks")).getJSONArray("people").map { getJSONObject(it) }.map { it.getString("id") to it.getString("username") }
}

/** Each picture is downloaded once, by post, because its link changes every time. */
class PostPictures(private val folder: File, private val neon: Neon, private val api: CommunityApi) {
    private fun file(id: String) = File(folder, id)

    /** Null when it can't be had now. */
    suspend fun load(post: Post): Bitmap? = try {
        val kept = withContext(Dispatchers.IO) { file(post.id).takeIf { it.exists() }?.readBytes() }
        val bytes = kept ?: try { neon.download(post.image) } catch (e: Neon.Failure) {
            // Links last five minutes. People scroll slower than that.
            if (e.status == 403) neon.download(api.post(post.id).image) else throw e
        }
        withContext(Dispatchers.IO) {
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.also { if (kept == null) try { Closet.write(file(post.id), bytes) } catch (_: IOException) {} }
        }
    } catch (_: IOException) { null }

    fun forget(posts: List<Post>) = posts.forEach { file(it.id).delete() }
    fun forgetAll() { folder.deleteRecursively() }

    companion object {
        /** Small enough for the server, or null. */
        fun jpeg(look: Bitmap): ByteArray? = listOf(80, 60, 40, 20).firstNotNullOfOrNull { q ->
            ByteArrayOutputStream().also { look.compress(Bitmap.CompressFormat.JPEG, q, it) }.toByteArray().takeIf { it.size <= 150 * 1024 }
        }
    }
}
