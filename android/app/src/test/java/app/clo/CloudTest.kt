package app.clo

import java.io.File
import java.net.URL
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

private class MapNotes : Notes {
    val map = mutableMapOf<String, String>()
    override fun get(key: String) = map[key]
    override fun set(key: String, value: String?) { if (value == null) map.remove(key) else map[key] = value }
}

/** Wraps a picture in the least the server takes for a photo. */
private object FakeCodec : PhotoCodec {
    private val head = intArrayOf(0xFF, 0xD8, 0xFF, 0xC0, 0, 0x11, 8, 1600 shr 8, 1600 and 255, 600 shr 8, 600 and 255).map { it.toByte() }.toByteArray()
    override fun pack(picture: ByteArray) = head + ByteArray(10) + picture + byteArrayOf(0xFF.toByte(), 0xD9.toByte())
    override fun unpack(jpeg: ByteArray) = jpeg.copyOfRange(head.size + 10, jpeg.size - 2)
}

class BackupFormatTest {
    private val fixture = JSONObject(File("../../server/fixtures/closet-v1.json").readText())

    /** Without the order of keys, or whether a number is an Int or a Long. */
    private fun plain(x: Any?): Any? = when (x) {
        is JSONObject -> x.keys().asSequence().associateWith { plain(x.get(it)) }
        is org.json.JSONArray -> List(x.length()) { plain(x.get(it)) }
        else -> x.toString()
    }

    @Test fun readsAndWritesTheSharedFormat() {
        val saved = SavedCloset.read(fixture)
        assertEquals(plain(fixture), plain(saved.json()))
        assertEquals(listOf(false, true), saved.items.map { it.item.sample })
        assertEquals(1798761600000, saved.items[0].item.lastWorn)
        // And after a stay in Android's own closet file.
        val phone = Data(items = saved.items.map { it.item.copy(image = "x.png") }, looks = saved.looks, plans = saved.plans, clashes = saved.clashes, wears = saved.wears)
        assertEquals(plain(fixture), plain(SavedCloset.of(Closet.read(Closet.json(phone))).json()))
    }

    @Test fun refusesWhatItCannotShow() {
        for ((key, value) in listOf("category" to "Hats", "warmth" to "Toasty", "photo" to "", "id" to JSONObject.NULL)) {
            val broken = JSONObject(fixture.toString()).apply { getJSONArray("items").getJSONObject(0).put(key, value) }
            assertTrue(key, runCatching { SavedCloset.read(broken) }.exceptionOrNull() is SavedCloset.Unreadable)
        }
        val future = JSONObject(fixture.toString()).apply { getJSONArray("items").getJSONObject(1).put("sample", "sample-from-the-future") }
        assertTrue(runCatching { SavedCloset.read(future) }.isFailure)
    }

    @Test fun anOutlineSurvivesTheTrip() {
        fun argb(a: Int, rgb: Int) = a shl 24 or rgb
        val picture = intArrayOf(argb(255, 0x8B5E3C), argb(0, 0), argb(128, 0xFF0000), argb(255, 0xFFFFFF))
        val back = BackupPhoto.unstack(BackupPhoto.stack(picture))
        assertEquals(listOf(255, 0, 128, 255), back.map { it ushr 24 })
        assertEquals(listOf(0x8B5E3C, 0xFF0000, 0xFFFFFF), listOf(0, 2, 3).map { back[it] and 0xFFFFFF })
        assertTrue(BackupPhoto.stack(IntArray(4)).all { it ushr 24 == 255 })
    }
}

/** Signs in for real, with made-up addresses, on the server's test copy. Skipped without `server/.env.test`. See server/README.md. */
class CloudLiveTest {
    private val env = File("../../server/.env.test").takeIf { it.exists() }?.readLines().orEmpty().filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }
    private fun address() = "${UUID.randomUUID()}@example.com"
    private fun art(name: String) = "art:$name".encodeToByteArray()

    private inner class Phone(val notes: MapNotes = MapNotes(), val folder: File = Files.createTempDirectory("phone").toFile()) {
        val closet = Closet(folder)
        val neon = Neon(env.getValue("NEON_AUTH_URL"), env.getValue("NEON_API_URL"), notes)
        val cloud = Cloud(neon, closet, notes, FakeCodec, ::art)
        val names get() = closet.data.items.map { it.name }.sorted()
        suspend fun add(name: String, category: Category = Category.Top): Item {
            closet.add(listOf(Item(name, category) to "picture of $name".encodeToByteArray()), "png", closet.wipes)
            return closet.data.items.first { it.name == name }
        }
        suspend fun signIn(email: String) {
            patiently { cloud.sendCode(email) }
            val code = code(email)
            patiently { cloud.verify(email, code) }
        }
        /** What a restart sees. */
        suspend fun reopened() = Phone(notes, folder).also { it.closet.change { this }.await() } // Lets its tidying finish before the first one goes on.
    }

    /** Neon slows down one address that signs in many people. Tests do. */
    private suspend fun <T> patiently(work: suspend () -> T): T {
        repeat(25) { try { return work() } catch (e: Neon.Failure) { if (e.status != 429) throw e; delay(3000) } }
        return work()
    }
    private suspend fun code(email: String): String {
        repeat(20) { runCatching { URL("${env["MAILBOX_URL"]}?email=$email").readText() }.getOrNull()?.let { return it }; delay(250) }
        error("No code arrived")
    }
    private suspend inline fun <reified T : Throwable> fails(crossinline work: suspend () -> Unit) {
        val e = try { work(); null } catch (e: Throwable) { e }
        assertTrue("Expected ${T::class.simpleName}, got $e", e is T)
    }
    private fun live(work: suspend () -> Unit) { assumeTrue(env.isNotEmpty()); runBlocking { work() } }

    @Test fun aClosetSurvivesDeleteAndRestore() = live {
        val old = Phone(); val email = address()
        val tee = old.add("Tee"); val jeans = old.add("Jeans", Category.Bottom)
        // One sample from before backups, one from after.
        old.closet.add(listOf(Item("My tote", Category.Bag, sample = true) to art("sample-tote"), Item("Red", Category.Top, sample = true, photoName = "sample-red") to art("sample-red")), "webp", 0)
        old.closet.change { wearing(listOf(tee.id, jeans.id), true).copy(looks = listOf(Look(listOf(tee.id, jeans.id))), plans = listOf(Plan(today, listOf(jeans.id))), clashes = listOf(Pair.of(tee.id, jeans.id))) }
        old.signIn(email)
        assertEquals(0, old.cloud.connect())
        assertNotNull(old.cloud.lastBackup)
        assertEquals("sample-tote", old.closet.data.items.first { it.name == "My tote" }.photoName)

        val new = Phone()
        new.signIn(email)
        assertEquals(4, new.cloud.connect())
        val again = new.reopened()
        fun saved(p: Phone) = SavedCloset.of(p.closet.data).let { c -> c.copy(items = c.items.map { it.copy(item = it.item.copy(image = "")) }) }
        assertEquals(saved(old), saved(again))
        for (item in again.closet.data.items) {
            val before = old.closet.data.items.first { it.id == item.id }
            assertTrue(item.name, File(again.closet.pictures, item.image).readBytes().contentEquals(File(old.closet.pictures, before.image).readBytes()))
        }
        assertTrue(again.cloud.isLinked)
        new.cloud.deleteAccount()
    }
    private val today get() = java.time.LocalDate.now()

    @Test fun twoPhonesAskInsteadOfOverwriting() = live {
        val one = Phone(); val two = Phone(); val email = address()
        one.add("One"); one.signIn(email); one.cloud.connect()
        two.add("Two"); two.signIn(email)
        fails<Cloud.Asked> { two.cloud.connect() }
        assertEquals(Cloud.Question.TwoClosets(1, 1), two.cloud.question)
        two.cloud.usePhoneCloset()

        one.add("Three")
        fails<Cloud.Asked> { one.cloud.backup() }
        assertEquals(listOf("One", "Three"), one.names)
        one.cloud.useAccountCloset()
        assertEquals(listOf("Two"), one.reopened().names)
        one.add("Four"); one.cloud.backup()
        assertNull(one.cloud.question)

        // An answer about a closet that has moved on since is asked again, and nothing is sent later without a word.
        two.add("Five")
        fails<Cloud.Asked> { two.cloud.backup() }
        one.add("Six"); one.cloud.backup()
        fails<Cloud.Asked> { two.cloud.usePhoneCloset() }
        assertFalse(two.cloud.isLinked)
        assertEquals(3, one.neon.closet()?.data?.items?.size)
        one.cloud.deleteAccount()
    }

    @Test fun anotherAccountOnThisPhoneIsAskedFirst() = live {
        val phone = Phone(); val alice = address(); val bob = address()
        phone.add("Alice's tee"); phone.signIn(alice); phone.cloud.connect(); phone.cloud.signOut()
        phone.signIn(bob)
        fails<Cloud.Asked> { phone.cloud.connect() }
        assertEquals(Cloud.Question.AnotherAccount(0), phone.cloud.question)
        assertNull("Bob got Alice's clothes", phone.neon.closet())
        phone.cloud.notNow()
        phone.cloud.keepUp(true)
        assertNull(phone.cloud.question)
        phone.cloud.deleteAccount()
        phone.signIn(alice)
        assertTrue(phone.cloud.isLinked)
        phone.cloud.deleteAccount()
    }

    @Test fun lostRepliesWipesAndRestarts() = live {
        val phone = Phone(); val email = address()
        phone.add("Tee"); phone.signIn(email); phone.cloud.connect()
        // The save arrived, but CLO was closed before it heard back.
        val write = UUID.randomUUID().toString()
        assertEquals(Neon.SaveReply.Saved(2), phone.neon.save(1, write, SavedCloset.of(phone.closet.data)))
        phone.notes["cloud.link"] = JSONObject(phone.notes["cloud.link"]!!).put("pending", org.json.JSONArray(listOf(write))).toString()
        val again = phone.reopened()
        again.add("Jeans", Category.Bottom)
        again.cloud.backup()
        assertNull(again.cloud.question)
        assertEquals(3, again.neon.closet()?.revision)

        // A wiped phone gets the closet back instead of emptying the backup.
        assertTrue(again.cloud.isSafe)
        again.cloud.willWipe()
        // Closed right here: still A's clothes, and nobody else gets them without being asked.
        assertFalse(again.reopened().cloud.isLinked)
        assertTrue(again.notes["cloud.link"]!!.contains("owner"))
        again.closet.wipe(); again.cloud.didWipe()
        assertFalse(again.cloud.isSafe)
        fails<Cloud.NotConnected> { again.cloud.backup() }
        assertEquals(2, again.cloud.connect())
        assertEquals(listOf("Jeans", "Tee"), again.reopened().names)

        // Closed halfway through a swap: it asks instead of trusting.
        again.notes["cloud.link"] = JSONObject(again.notes["cloud.link"]!!).apply { remove("revision") }.toString()
        val third = again.reopened()
        third.cloud.keepUp(true)
        assertEquals(Cloud.Question.TwoClosets(3, 2), third.cloud.question)
        third.cloud.deleteAccount()
    }

    @Test fun changesAndSignOutsWhileItWorks() = live {
        val old = Phone(); val new = Phone(); val email = address()
        repeat(3) { old.add("Tee $it") }
        old.signIn(email); old.cloud.connect(); new.signIn(email)
        runBlocking {
            val restore = async { runCatching { new.cloud.connect() } }
            delay(30); new.add("Just bought")
            assertTrue(restore.await().exceptionOrNull() is Cloud.Edited)
        }
        assertEquals(listOf("Just bought"), new.reopened().names)

        repeat(3) { old.add("More $it") }
        runBlocking {
            val backup = async { runCatching { old.cloud.backup() } }
            delay(150); old.cloud.signOut()
            assertTrue(backup.await().exceptionOrNull() is CancellationException)
        }
        assertFalse(old.cloud.isSignedIn)
        new.cloud.deleteAccount()
    }

    @Test fun aFirstPostFromStartToEnd() = live {
        val phone = Phone(); val api = CommunityApi(phone.neon)
        assertTrue(api.standing(false).open)
        phone.signIn(address())
        assertEquals(Standing(true), api.standing(true))
        fails<Neon.Failure> { api.feed() }
        api.agree()
        val name = "a" + UUID.randomUUID().toString().replace("-", "").take(14)
        api.setUsername(name)
        assertEquals(Standing(true, name, agreed = true), api.standing(true))
        val picture = intArrayOf(0xFF, 0xD8, 0xFF, 0xC0, 0, 0x11, 8, 900 shr 8, 900 and 255, 720 shr 8, 720 and 255).map { it.toByte() }.toByteArray() + ByteArray(50) + byteArrayOf(0xFF.toByte(), 0xD9.toByte())
        assertTrue(api.publish(picture, "Ukay finds"))
        val post = api.mine().single()
        assertEquals(listOf(name, "Ukay finds", "waiting", true, false), listOf(post.author, post.caption, post.state, post.mine, post.liked))
        assertTrue(phone.neon.download(api.post(post.id).image).contentEquals(picture))
        assertTrue(api.feed().posts.none { it.id == post.id })
        api.feed().posts.firstOrNull()?.let { other ->
            api.like(other.id, true)
            assertTrue(api.post(other.id).liked)
            api.block(other.authorId, true)
            assertEquals(listOf(other.authorId to other.author), api.blocked())
            assertTrue(api.feed().posts.none { it.authorId == other.authorId })
        }
        api.delete(post.id)
        assertTrue(api.mine().isEmpty())
        phone.cloud.deleteAccount()
    }

    @Test fun mobileDataWaitsAndGoogleOpens() = live {
        val phone = Phone(); val email = address()
        phone.signIn(email); phone.cloud.connect()
        phone.add("Tee")
        fails<Cloud.NotConnected> { phone.cloud.backup(freely = false) }
        phone.closet.delete(phone.closet.data.items)
        phone.cloud.backup(freely = false)
        assertTrue(phone.neon.googlePage().startsWith(env.getValue("NEON_AUTH_URL").substringBefore("/neondb")))
        assertFalse("Nobody asked for this answer", phone.cloud.finishGoogle("made-up"))
        assertTrue(phone.cloud.isSignedIn)
        val other = Phone()
        other.cloud.startGoogle()
        fails<Neon.Failure> { other.cloud.finishGoogle("made-up") }
        assertFalse(other.cloud.finishGoogle("made-up"))
        phone.cloud.deleteAccount()
        assertFalse(phone.cloud.isSignedIn)
    }
}
