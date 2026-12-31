package app.clo

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/** Small things kept between starts. Preferences on a phone, a map in tests. */
interface Notes {
    operator fun get(key: String): String?
    operator fun set(key: String, value: String?)
}

/**
 * Neon: sign-in, and the server in `server/`. The same calls as `Neon.swift`. Call from the main thread.
 * The session is a cookie, kept in [notes] and renewed by the replies.
 */
class Neon(private val auth: String, private val api: String, private val notes: Notes) {
    /** The name and picture come only from Google. */
    data class User(val id: String, val email: String, val name: String? = null, val image: String? = null) {
        fun json() = JSONObject().put("id", id).put("email", email).put("name", name).put("image", image)
        companion object {
            fun of(j: JSONObject): User {
                fun text(key: String) = if (j.isNull(key)) null else j.getString(key).ifBlank { null }
                return User(j.getString("id"), j.getString("email"), text("name"), text("image"))
            }
        }
    }
    class Failure(val status: Int, val body: String = "") : IOException("Server said $status")
    class NewerFormat : Exception()

    /** Who CLO thinks is signed in. A token for anybody else is never used. */
    var userID: String? = null
    private var token: kotlin.Pair<String, Long>? = null
    /** Moves on when somebody signs in or out, so a slow reply can't be used for the next person. */
    private var session = 0

    // Sign-in

    suspend fun sendCode(email: String) { post("email-otp/send-verification-otp", JSONObject().put("email", email).put("type", "sign-in")) }

    suspend fun verify(email: String, code: String) = signedIn(post("sign-in/email-otp", JSONObject().put("email", email).put("otp", code)))

    /**
     * Neon runs Google's page in the browser. It ends at our server, which opens CLO again with a one-time code.
     * The code is useless without the cookie from this call, so another app that catches it gets nothing.
     */
    suspend fun googlePage(): String {
        val back = "$api/signed-in"
        return JSONObject(post("sign-in/social", JSONObject().put("provider", "google").put("callbackURL", back).put("errorCallbackURL", back).put("disableRedirect", true), from = api)).getString("url")
    }

    suspend fun verifyGoogle(code: String) = signedIn(send("GET", "$auth/get-session?neon_auth_session_verifier=${URLEncoder.encode(code, "UTF-8")}"))

    /** Null when the session has ended. Throws when it can't tell, such as offline. */
    suspend fun currentUser(): User? = send("GET", "$auth/get-session").let { if (it == "null" || it.isBlank()) null else user(it) }

    /** The phone forgets at once. Telling Neon can fail offline, and must not touch a newer session. */
    suspend fun signOut() {
        val old = notes[COOKIES]
        forget()
        try { post("sign-out", JSONObject(), cookies = old.orEmpty()) } catch (_: IOException) {}
    }

    private fun signedIn(reply: String): User {
        session++
        token = null
        return user(reply)
    }
    private fun user(reply: String) = JSONObject(reply).getJSONObject("user").let(User::of)

    // Server

    class Backup(val revision: Int, val data: SavedCloset)
    sealed interface SaveReply {
        data class Saved(val revision: Int) : SaveReply
        /** Another phone saved since. [writeID] is that save's. */
        data class Changed(val revision: Int, val writeID: String?) : SaveReply
        data object NewerFormat : SaveReply
        data class MissingPhotos(val names: Set<String>) : SaveReply
    }

    /** Null when the account has none yet. */
    suspend fun closet(): Backup? = try {
        val text = call("GET", "closet")
        withContext(Dispatchers.Default) {
            val j = JSONObject(text)
            if (j.getInt("format") > SavedCloset.FORMAT) throw NewerFormat()
            Backup(j.getInt("revision"), SavedCloset.read(j.getJSONObject("data")))
        }
    } catch (e: Failure) { if (e.status == 404) null else throw e }

    suspend fun save(baseRevision: Int, writeID: String, data: SavedCloset): SaveReply = try {
        val mine = session
        val body = withContext(Dispatchers.Default) {
            JSONObject().put("baseRevision", baseRevision).put("format", SavedCloset.FORMAT).put("writeId", writeID).put("data", data.json()).toString().encodeToByteArray()
        }
        if (mine != session) throw CancellationException()
        SaveReply.Saved(JSONObject(call("PUT", "closet", body)).getInt("revision"))
    } catch (e: Failure) {
        if (e.status != 409 && e.status != 422) throw e
        val j = JSONObject(e.body)
        when {
            j.has("missing") -> SaveReply.MissingPhotos(j.getJSONArray("missing").strings().toSet())
            j.optString("error") == "newer format" -> SaveReply.NewerFormat
            else -> SaveReply.Changed(j.getInt("revision"), if (j.isNull("writeId")) null else j.getString("writeId"))
        }
    }

    suspend fun upload(jpeg: ByteArray, name: String) { call("PUT", "photos/$name", jpeg) }

    /** Links that work for five minutes. Names the server doesn't have are left out. */
    suspend fun photoLinks(names: List<String>): Map<String, String> {
        val links = JSONObject(call("POST", "photos/links", JSONObject().put("names", JSONArray(names)).toString().encodeToByteArray())).getJSONObject("links")
        return links.keys().asSequence().associateWith { links.getString(it) }
    }
    suspend fun download(link: String): ByteArray = request("GET", link, emptyMap(), null).bytes

    suspend fun deleteAccount() {
        call("DELETE", "me")
        forget()
    }

    // Requests

    private class Reply(val bytes: ByteArray, val cookies: List<String>)

    private suspend fun request(method: String, url: String, headers: Map<String, String>, body: ByteArray?): Reply = withContext(Dispatchers.IO) {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 15_000
            c.readTimeout = 30_000
            c.instanceFollowRedirects = false
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            if (body != null) { c.doOutput = true; c.setFixedLengthStreamingMode(body.size); c.outputStream.use { it.write(body) } }
            val status = c.responseCode
            if (status !in 200..299) throw Failure(status, c.errorStream?.use { it.readBytes().decodeToString() }.orEmpty())
            Reply(c.inputStream.use { it.readBytes() }, c.headerFields.filterKeys { it.equals("Set-Cookie", true) }.values.flatten())
        } finally { c.disconnect() }
    }

    /** To Neon's sign-in. Keeps the cookies it sets, unless somebody signed in or out meanwhile. */
    private suspend fun send(method: String, url: String, body: ByteArray? = null, from: String = auth, cookies: String? = null): String {
        val mine = session; val origin = URL(from).let { "${it.protocol}://${it.host}" }; val jar = cookies ?: notes[COOKIES].orEmpty()
        val reply = request(method, url, buildMap {
            put("Origin", origin)
            if (jar.isNotEmpty()) put("Cookie", jar)
            if (body != null) put("Content-Type", "application/json")
        }, body)
        if (mine != session) { if (cookies != null) return reply.bytes.decodeToString() else throw CancellationException() }
        if (cookies == null) keep(reply.cookies)
        return reply.bytes.decodeToString()
    }
    private suspend fun post(path: String, body: JSONObject, from: String = auth, cookies: String? = null) = send("POST", "$auth/$path", body.toString().encodeToByteArray(), from, cookies)

    private fun keep(set: List<String>) {
        if (set.isEmpty()) return
        val jar = notes[COOKIES].orEmpty().split("; ").filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }.toMutableMap()
        for (c in set) {
            val (name, value) = c.substringBefore(';').let { it.substringBefore('=').trim() to it.substringAfter('=') }
            if (value.isEmpty() || c.contains(Regex("max-age=0(;|$)", RegexOption.IGNORE_CASE))) jar.remove(name) else jar[name] = value
        }
        notes[COOKIES] = jar.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    /** Tokens last 15 minutes. */
    private suspend fun bearer(mine: Int): String {
        token?.let { (value, until) -> if (until > System.currentTimeMillis()) return value }
        val value = JSONObject(send("GET", "$auth/token")).getString("token")
        val owner = JSONObject(Base64.getUrlDecoder().decode(value.split(".")[1]).decodeToString()).optString("sub")
        if (mine != session || owner != userID) throw CancellationException()
        token = value to System.currentTimeMillis() + 10 * 60_000
        return value
    }

    /** A page anyone may read. */
    suspend fun open(path: String) = request("GET", "$api/$path", emptyMap(), null).bytes.decodeToString()

    suspend fun call(method: String, path: String, body: ByteArray? = null): String {
        val mine = session
        fun check() { if (mine != session) throw CancellationException() }
        for (lastTry in listOf(false, true)) {
            val headers = mapOf("Authorization" to "Bearer ${bearer(mine)}")
            check()
            try {
                return request(method, "$api/$path", headers, body).bytes.decodeToString().also { check() }
            } catch (e: Failure) {
                check()
                if (e.status != 401 || lastTry) throw e
                token = null
            }
        }
        throw Failure(401)
    }

    private fun forget() {
        session++
        token = null
        notes[COOKIES] = null
    }

    private companion object { const val COOKIES = "neon.cookies" }
}
