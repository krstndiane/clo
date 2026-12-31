package app.clo

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What happens to the files when the phone is full or CLO is closed halfway. */
class ClosetTest {
    private val folder: File = Files.createTempDirectory("closet").toFile()
    /** The kind of file there is no room for. */
    private var full = ""
    private fun open() = Closet(folder) { file, bytes -> if (full.isNotEmpty() && file.name.endsWith(full)) throw IOException("ENOSPC") else Closet.write(file, bytes) }
    private fun tee(name: String) = Item(name, Category.Top) to byteArrayOf(1, 2, 3)
    private fun files() = folder.walk().filter { it.isFile }.map { it.name }.toSet()

    @Test fun addedPiecesAreOnDiskWhenItSaysSo() = runBlocking {
        assertEquals(5, open().add((1..5).map { tee("$it") }, "png", 0))
        // Another closet on the same folder is what a restart sees.
        val again = open()
        assertEquals(5, again.data.items.size)
        assertTrue(again.data.items.all { File(again.pictures, it.image).readBytes().size == 3 })
    }

    @Test fun aFullPhoneAddsNothingAndLeavesNothingBehind() = runBlocking {
        val closet = open()
        assertEquals(1, closet.add(listOf(tee("Kept")), "png", closet.wipes))
        val before = files()
        for (kind in listOf("json", "png")) {
            full = kind
            assertNull(closet.add(listOf(tee("A"), tee("B")), "png", closet.wipes))
            assertEquals(listOf("Kept"), closet.data.items.map { it.name })
            assertEquals(listOf("Kept"), open().data.items.map { it.name })
        }
        full = ""
        assertTrue(closet.change { copy(shuffles = 1) }.await())
        assertEquals(before, files())
    }

    @Test fun aPictureOutlivesADeleteThatWasNotSaved() = runBlocking {
        val closet = open()
        closet.add(listOf(tee("A"), tee("B")), "png", closet.wipes)
        val (a, b) = closet.data.items
        closet.change { copy(clashes = listOf(Pair.of(a.id, b.id))) }
        full = "json"
        assertTrue(!closet.delete(listOf(a)).await())
        assertTrue(File(closet.pictures, a.image).exists() && open().data.items.size == 2)
        // The next change that fits takes the piece, its picture and its skipped pairs.
        full = ""
        assertTrue(closet.change { copy(shuffles = 1) }.await())
        assertEquals(setOf("closet.json", b.image), files())
        assertTrue(open().data.let { it.items == listOf(b) && it.clashes.isEmpty() })
    }

    @Test fun theClosetStopsAtItsLimit() = runBlocking {
        val closet = open()
        assertEquals(30, closet.add((1..33).map { tee("$it") }, "png", closet.wipes))
        assertEquals(0, closet.add(listOf(tee("One more")), "png", closet.wipes))
        assertEquals(31, files().size)
    }

    @Test fun deletingEverythingLeavesNothing() = runBlocking {
        val closet = open()
        closet.add(listOf(tee("A")), "png", closet.wipes)
        File(folder, "closet-unreadable-1.json").writeText("{half")
        File(folder, "closet.json.part").writeText("{half")
        assertTrue(closet.wipe())
        assertTrue(files().isEmpty() && closet.data == Data())
    }

    @Test fun aWipeThatFailsKeepsEverything() = runBlocking {
        val closet = open()
        closet.add(listOf(tee("A")), "png", closet.wipes)
        val before = files()
        // The list can't be deleted, though the pictures beside it could be.
        folder.setWritable(false)
        try { assertTrue(!closet.wipe()) } finally { folder.setWritable(true) }
        assertTrue(files() == before && closet.data.items.size == 1 && open().data.items.size == 1)
    }

    @Test fun picturesNothingNamesGoAtTheNextStartUnlessAClosetWasSetAside() = runBlocking {
        open().add(listOf(tee("A")), "png", 0)
        val stray = File(folder, "pieces/stray.png").apply { writeText("x") }
        val aside = File(folder, "closet-unreadable-1.json").apply { writeText("{half") }
        open().change { copy(shuffles = 1) }.await()
        assertTrue(stray.exists())
        aside.delete()
        open().change { copy(shuffles = 2) }.await()
        assertTrue(!stray.exists() && files().size == 2)
    }

    @Test fun onlyPhotosNoDraftUsesAreCleared() {
        val hour = 3_600_000L; val now = System.currentTimeMillis()
        fun file(name: String, age: Long = 0) = File(folder, name).apply { writeText("x"); setLastModified(now - age) }
        val shared = file("photo"); val cutA = file("a.png"); val cutB = file("b.png"); val whole = file("whole.png")
        val waiting = file("shot-1.photo"); val old = file("shot-2.photo", 2 * hour); val back = file("shot-3.photo")
        fun part(cut: File) = Draft(shared, whole = Tagger.Result(shared, whole, null, null), result = Tagger.Result(shared, cut, null, null))
        fun gone(vararg drafts: Draft) = Drafts.leftovers(folder, drafts.flatMap { it.files }.toSet(), setOf(back), now).toSet()
        assertEquals(setOf(old, back), gone(part(cutA), part(cutB)))
        // The photo stays while one of its pieces is still in the list.
        assertEquals(setOf(old, back, cutB), gone(part(cutA)))
        assertEquals(setOf(old, back, cutA, cutB, whole, shared), gone())
        assertTrue(waiting !in gone())
    }

    @Test fun twoAlarmsSendOneReminder() {
        var sent: String? = null
        val yes = AtomicInteger(); val go = CountDownLatch(1)
        val alarms = List(8) {
            thread {
                go.await()
                if (Morning.claim("2026-12-28", { sent.also { Thread.sleep(5) } }, { sent = it })) yes.incrementAndGet()
            }
        }
        go.countDown()
        alarms.forEach { it.join() }
        assertEquals(1, yes.get())
        assertTrue(Morning.claim("2026-12-29", { sent }, { sent = it }))
    }

    @Test fun aPieceReadBeforeAWipeStaysOut() = runBlocking {
        val closet = open(); val since = closet.wipes
        assertTrue(closet.wipe())
        assertEquals(0, closet.add(listOf(tee("Old")), "png", since))
        assertTrue(closet.data.items.isEmpty() && files().none { it.endsWith("png") })
    }

    @Test fun picturesSurviveAClosetThatCantBeReadOrMoved() = runBlocking {
        val first = open()
        first.add(listOf(tee("A")), "png", first.wipes)
        val picture = File(first.pictures, first.data.items[0].image)
        File(folder, "closet.json").writeText("{ torn")
        folder.setWritable(false)
        try {
            val stuck = open()
            assertTrue(!stuck.change { copy(shuffles = 1) }.await())
            assertTrue(picture.exists() && File(folder, "closet.json").readText() == "{ torn")
            folder.setWritable(true)
            // Moved aside, never written over.
            assertTrue(stuck.change { copy(shuffles = 2) }.await())
        } finally { folder.setWritable(true) }
        assertTrue(picture.exists() && files().any { it.startsWith("closet-unreadable") })
    }

    private fun swapFor(name: String): kotlin.Pair<SavedCloset, Map<String, kotlin.Pair<ByteArray, String>>> {
        val item = Item(name, Category.Top, photoName = "x.jpg")
        return SavedCloset(listOf(SavedCloset.Piece(item, "x.jpg", null)), emptyList(), emptyList(), emptyList(), emptyList()) to mapOf(item.id to (byteArrayOf(9) to "png"))
    }

    @Test fun aSwapIsAllOrNothing() = runBlocking {
        val closet = open(); val (new, drawn) = swapFor("New")
        closet.add(listOf(tee("Old")), "png", closet.wipes)
        val before = files(); val old = SavedCloset.of(closet.data)
        for (kind in listOf("json", "png")) {
            full = kind
            assertNull(closet.replace(new, drawn, old))
            assertEquals(listOf("Old"), closet.data.items.map { it.name })
        }
        full = ""
        assertTrue(closet.saved())
        assertEquals(before, files())
        // Not over a closet that changed, and not after signing out.
        assertEquals(false, closet.replace(new, drawn, SavedCloset(emptyList(), emptyList(), emptyList(), emptyList(), emptyList())))
        assertEquals(false, closet.replace(new, drawn, old) { false })
        assertTrue(closet.saved())
        assertEquals(before, files())

        // The weather comes in at the same moment. The new closet wins, and keeps the weather.
        val swap = closet.replace(new, drawn, old)
        closet.change { copy(shuffles = 5) }
        assertEquals(true, swap)
        assertTrue(closet.saved())
        val again = open()
        assertEquals(listOf("New") to 5, again.data.items.map { it.name } to again.data.shuffles)
        assertTrue(again.data.onboarded && File(again.pictures, again.data.items[0].image).readBytes().contentEquals(byteArrayOf(9)))
        assertEquals(2, files().size)
    }

    @Test fun aBigClosetFromAnotherPhoneCanStillBeAddedTo() = runBlocking {
        val closet = open()
        closet.change { copy(items = List(31) { tee("$it").first }) }
        assertEquals(0, closet.add(listOf(tee("One more")), "png", closet.wipes))
    }
}
