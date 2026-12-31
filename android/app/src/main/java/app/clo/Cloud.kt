package app.clo

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/**
 * Who is signed in, and their closet's backup. The same rules as `Cloud.swift`. Call from the main thread.
 *
 * The phone's closet is the real one; the account keeps a copy. The phone remembers which account and which revision
 * its closet belongs to, and never sends it anywhere else without asking.
 *
 * @param art the picture of one of CLO's own pieces, by asset name.
 */
class Cloud(val neon: Neon?, private val closet: Closet, private val notes: Notes, private val codec: PhotoCodec, private val art: (String) -> ByteArray) {
    var user by mutableStateOf(if (neon == null) null else notes[USER]?.let { JSONObject(it) }?.let { Neon.User(it.getString("id"), it.getString("email")) })
        private set
    private var link by mutableStateOf(notes[LINK]?.let(Link::read))
    /** Moves on with every sign-in, sign-out and wipe. Work that began before one stops. */
    private var signIns = 0

    init { neon?.userID = user?.id }

    /**
     * Where this phone's closet is backed up.
     * @param revision null when the phone and the account are out of step, so nothing is sent before the person is asked.
     * @param digest what was last saved, so an unchanged closet isn't sent again.
     * @param pending saves whose reply hasn't come. One of them may have arrived.
     */
    private data class Link(val owner: String, val revision: Int? = null, val digest: String? = null, val savedAt: Long? = null, val pending: List<String> = emptyList()) {
        fun json() = JSONObject().put("owner", owner).put("revision", revision).put("digest", digest).put("savedAt", savedAt).put("pending", JSONArray(pending)).toString()
        companion object {
            fun read(text: String) = JSONObject(text).let { j ->
                Link(j.getString("owner"), if (j.has("revision")) j.getInt("revision") else null, j.optString("digest").ifEmpty { null }, if (j.has("savedAt")) j.getLong("savedAt") else null, j.getJSONArray("pending").strings())
            }
        }
    }
    private fun link(to: Link?) { link = to; notes[LINK] = to?.json() }

    val isSignedIn get() = user != null
    /** This phone's closet backs up to the account that is signed in. */
    val isLinked get() = user != null && link?.owner == user?.id && link?.revision != null
    val lastBackup get() = if (isLinked) link?.savedAt else null

    class NotConnected : Exception()
    /** [question] is set, and nothing was changed. */
    class Asked : Exception()
    /** The phone's closet was changed while the account's was on its way. */
    class Edited : Exception()
    class PhoneFull : Exception()

    // Account

    /** Renews the session, or signs out if it has ended. Offline changes nothing. */
    suspend fun listen() {
        val neon = neon ?: return; val before = user ?: return
        try {
            val now = neon.currentUser()
            if (user != before) return
            if (now == null) forget() else if (now != before) keep(now)
        } catch (_: IOException) {} catch (_: CancellationException) {}
    }

    private fun clean(email: String) = email.trim().lowercase()
    suspend fun sendCode(email: String) { neon?.sendCode(clean(email)) }
    suspend fun verify(email: String, code: String) { signIn((neon ?: return).verify(clean(email), code)) }
    /** The page to open. Its answer is taken once, and only after this. */
    suspend fun startGoogle(): String = (neon ?: throw NotConnected()).googlePage().also { notes[GOOGLE] = "waiting" }
    /** @return false for an answer nobody is waiting for. */
    suspend fun finishGoogle(code: String?): Boolean {
        if (notes[GOOGLE] == null || neon == null) return false
        notes[GOOGLE] = null
        signIn(neon.verifyGoogle(code ?: throw Neon.Failure(401)))
        return true
    }

    private fun keep(new: Neon.User) { user = new; neon?.userID = new.id; notes[USER] = JSONObject().put("id", new.id).put("email", new.email).toString() }
    private fun signIn(new: Neon.User) { forget(); keep(new) }

    suspend fun signOut() { forget(); neon?.signOut() }

    /** The link stays, so whoever signs in next is asked before getting these clothes. */
    suspend fun deleteAccount() { neon?.deleteAccount(); forget() }

    private fun forget() {
        user = null
        neon?.userID = null
        notes[USER] = null
        question = null
        putOff = false
        signIns++
    }

    // Backup

    /** Two closets and no safe way to pick one. The person decides. */
    sealed interface Question {
        val revision: Int
        /** The account's closet isn't the one on this phone. */
        data class TwoClosets(override val revision: Int, val pieces: Int) : Question
        /** This phone's closet was backed up to somebody else's account. */
        data class AnotherAccount(override val revision: Int) : Question
    }
    var question by mutableStateOf<Question?>(null)
        private set
    /** Until CLO is opened again, or the person taps Backup. */
    private var putOff = false
    fun notNow() { question = null; putOff = true }

    var isBackingUp by mutableStateOf(false)
        private set
    /** True while a closet is on its way in. Nothing on the phone should be opened or changed. */
    var isRestoring by mutableStateOf(false)
        private set
    private val turn = Mutex()

    private fun here() = SavedCloset.of(closet.data)
    private fun ask(q: Question): Nothing { question = q; throw Asked() }

    /** When CLO opens or closes. [freely] is false on mobile data: new photos wait for Wi-Fi, and the backup with them. */
    suspend fun keepUp(freely: Boolean) {
        if (!isSignedIn || question != null || putOff || isRestoring) return
        try { connect(freely) } catch (_: Exception) {}
    }

    /** Fills an empty phone, backs up, or sets [question]. Returns pieces brought back. */
    suspend fun connect(freely: Boolean = true): Int {
        val neon = neon ?: throw NotConnected(); val me = user?.id ?: throw NotConnected()
        if (!isLinked) {
            val mine = signIns; val before = here()
            val theirs = neon.closet()
            if (mine != signIns) throw CancellationException()
            if (theirs != null && before.isEmpty) return bring(theirs, before, me, mine)
            if (theirs != null && !theirs.data.isEmpty) ask(Question.TwoClosets(theirs.revision, theirs.data.items.size))
            if (link != null && link?.owner != me && !before.isEmpty) ask(Question.AnotherAccount(theirs?.revision ?: 0))
            link(Link(me, theirs?.revision ?: 0))
        }
        backup(freely)
        return 0
    }

    /** Answers [question]: the account's closet replaces the phone's. */
    suspend fun useAccountCloset(): Int {
        val neon = neon ?: throw NotConnected(); val asked = question as? Question.TwoClosets ?: throw NotConnected()
        question = null
        val me = user?.id ?: throw NotConnected(); val mine = signIns; val before = here()
        val theirs = try { neon.closet() } catch (e: IOException) { if (mine == signIns) question = asked; throw e }
        if (mine != signIns) throw CancellationException()
        if (theirs == null) throw NotConnected()
        // Not the closet the person was told about any more.
        if (theirs.revision != asked.revision) ask(Question.TwoClosets(theirs.revision, theirs.data.items.size))
        return bring(theirs, before, me, mine)
    }

    /** Answers [question]: the phone's closet replaces the account's, but only the one the person was told about. */
    suspend fun usePhoneCloset() {
        val me = user?.id ?: throw NotConnected(); val asked = question ?: throw NotConnected()
        val mine = signIns; val before = link
        question = null
        link(Link(me, asked.revision))
        try { backup() } catch (e: Exception) {
            // It didn't happen, so it mustn't happen later without a word.
            if (mine == signIns && link?.savedAt == null) { link(before); if (question == null) question = asked }
            throw e
        }
    }

    /** One at a time. A second one waits, then sends what the first one missed. */
    suspend fun backup(freely: Boolean = true) = turn.withLock {
        if (!isLinked) throw NotConnected()
        isBackingUp = true
        try { send(freely) } finally { isBackingUp = false }
    }

    private suspend fun send(freely: Boolean) {
        val neon = neon ?: throw NotConnected(); val me = user?.id ?: throw NotConnected()
        val mine = signIns; val wipes = closet.wipes
        fun check() { if (mine != signIns || wipes != closet.wipes || !isLinked) throw CancellationException() }

        val write = UUID.randomUUID().toString()
        repeat(5) {
            // Pieces come and go while photos upload, so look again each time.
            while (true) {
                val item = closet.data.items.find { it.photoName == null } ?: break
                val picture = withContext(Dispatchers.IO) { try { File(closet.pictures, item.image).readBytes() } catch (_: IOException) { null } }
                check()
                val own = if (item.sample && picture != null) withContext(Dispatchers.IO) { Sample.pieces.find { art(it.asset).contentEquals(picture) }?.asset } else null
                val name = own ?: run {
                    if (closet.data.items.none { it.id == item.id }) return@run null
                    if (!freely) throw NotConnected()
                    val jpeg = withContext(Dispatchers.Default) { picture?.let(codec::pack) } ?: throw SavedCloset.Unreadable("Can't read ${item.id}")
                    check()
                    SavedCloset.photoName(jpeg, item.id).also { neon.upload(jpeg, it) }
                }
                check()
                // It may have been deleted meanwhile.
                if (name != null) closet.update(item.id) { copy(photoName = name) }
            }
            val now = here()
            // Never ahead of the phone's own copy: after a restart, an older closet would pass for a newer one.
            if (!closet.saved()) throw PhoneFull()
            val digest = withContext(Dispatchers.Default) { now.digest() }
            check()
            val at = link ?: throw NotConnected()
            if (digest == at.digest && at.pending.isEmpty()) return
            if (write !in at.pending) link(at.copy(pending = at.pending.takeLast(20) + write))
            val reply = neon.save(at.revision ?: 0, write, now)
            check()
            when (reply) {
                is Neon.SaveReply.Saved -> { link(Link(me, reply.revision, digest, System.currentTimeMillis())); return }
                is Neon.SaveReply.Changed ->
                    // Our own earlier save. Only its reply was lost.
                    if (reply.writeID != null && reply.writeID in link!!.pending) link(link!!.copy(revision = reply.revision))
                    else {
                        val other = neon.closet()
                        check()
                        // The account has none, so there is nothing to lose.
                        if (other == null) link(link!!.copy(revision = 0))
                        else { link(link!!.copy(revision = null)); ask(Question.TwoClosets(other.revision, other.data.items.size)) }
                    }
                is Neon.SaveReply.MissingPhotos -> closet.change { copy(items = items.map { if (it.photoName in reply.names) it.copy(photoName = null) else it }) }
                Neon.SaveReply.NewerFormat -> throw Neon.NewerFormat()
            }
        }
        throw Neon.Failure(409)
    }

    /** Downloads everything first, then swaps the closets in one go. */
    private suspend fun bring(theirs: Neon.Backup, before: SavedCloset, me: String, mine: Int): Int = turn.withLock {
        // It may have waited for its turn while somebody else signed in.
        val neon = neon?.takeIf { mine == signIns } ?: throw CancellationException()
        isRestoring = true
        try {
            val photos = mutableMapOf<String, ByteArray>()
            for (some in theirs.data.photos.chunked(20)) {
                val links = neon.photoLinks(some)
                coroutineScope {
                    links.map { (name, link) -> async {
                        val data = neon.download(link)
                        // The first backups were plain PNGs.
                        name to (if (name.endsWith(".png")) data else withContext(Dispatchers.Default) { codec.unpack(data) } ?: throw SavedCloset.Unreadable(name))
                    } }.awaitAll()
                }.also { photos += it }
            }
            val drawn = withContext(Dispatchers.IO) {
                theirs.data.items.associate { p -> p.item.id to (if (p.sample != null) art(p.sample) to "webp" else (photos[p.photo] ?: throw SavedCloset.Unreadable("Missing ${p.photo}")) to "png") }
            }
            if (mine != signIns) throw CancellationException()
            if (here() != before) throw Edited()
            // Let go first. If CLO is closed right here, it asks next time instead of trusting the wrong link.
            val old = link
            link(Link(me))
            when (closet.replace(theirs.data, drawn, before) { mine == signIns }) {
                true -> {}
                false -> { if (mine != signIns) throw CancellationException(); link(old); throw Edited() }
                null -> { link(old); throw PhoneFull() }
            }
            link(Link(me, theirs.revision, here().digest(), System.currentTimeMillis()))
            theirs.data.items.size
        } finally { isRestoring = false }
    }

    /** The account has all of this phone's closet, so deleting it here loses nothing. */
    val isSafe get() = isLinked && link?.digest == here().digest()

    /** Call before deleting: an empty phone must not replace the backup. Whose clothes these were is kept until they're gone. */
    fun willWipe() {
        signIns++
        link(link?.copy(revision = null, digest = null))
    }
    fun didWipe() = link(null)

    private companion object { const val USER = "cloud.user"; const val LINK = "cloud.link"; const val GOOGLE = "cloud.google" }
}
