package app.clo

import java.time.LocalDate
import java.time.YearMonth
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as RecapTests.swift. */
class RecapTest {
    private val january = YearMonth.of(2027, 1)
    private fun item(name: String, c: Category, color: String = "") = Item(name, c, color, id = name)
    private fun wear(day: String, vararg pieces: Item, rained: Boolean = false) = Wear(LocalDate.parse(day), pieces.map { it.id }, rained)

    @Test fun aMonthIsCountedByOutfitsNotDays() {
        val a = item("A", Category.Top, "Blue"); val b = item("B", Category.Top, "Red"); val x = item("X", Category.Bottom, "Indigo"); val y = item("Y", Category.Bottom, "Black")
        val shoes = item("S", Category.Shoes, "Brown"); val dress = item("D", Category.Dress, "Sage")
        val wears = listOf(
            wear("2027-01-04", a, x, shoes, rained = true), wear("2027-01-05", a, x, shoes), wear("2027-01-06", a, y, shoes, rained = true),
            wear("2027-01-06", b, x, shoes, rained = true), wear("2027-01-07", b, y, shoes), wear("2027-01-08", dress, shoes), wear("2027-01-09", a, x),
            wear("2026-12-31", b, y), wear("2027-02-01", b, y),
        )
        val all = listOf(a, b, x, y, shoes, dress); val r = Recap(january, wears, all)
        // 6 outfits from 6 pieces isn't more, so the pieces aren't boasted about.
        assertTrue(r.outfits.size == 6 && r.pieces == 6 && r.headline == listOf("6 outfits", "in January"))
        // Two outfits on one rainy day are one day.
        assertTrue(r.rainyDays == 2 && r.line == "Dressed for 2 rainy days")
        // The shoes were worn more often, but clothes carry a month.
        assertTrue(r.carried == "A" && r.outfits[0].id == setOf("A", "X", "S"))
        assertTrue(r.shown.take(3).flatMap { it.id }.toSet().size >= 5)
        assertEquals(listOf("5 outfits", "in January"), Recap(january, wears, all - shoes).headline)
        val c = item("C", Category.Top)
        assertEquals(listOf("8 outfits", "from 7 pieces"), Recap(january, wears + wear("2027-01-10", c, x, shoes) + wear("2027-01-11", c, y, shoes), all + c).headline)
    }

    @Test fun samplesAndHalfOutfitsDropOut() {
        val top = item("T", Category.Top, "Cream, black"); val bottom = item("B", Category.Bottom, "Cream"); val ours = item("Ours", Category.Bottom, "Red").copy(sample = true); val bag = item("Bag", Category.Bag); val gone = item("Gone", Category.Bottom)
        val wears = listOf(wear("2027-01-02", top, bottom, bag), wear("2027-01-03", top, ours), wear("2027-01-04", top, gone, rained = true), wear("2027-01-05", top, bottom, gone))
        val r = Recap(january, wears, listOf(top, bottom, ours, bag))
        assertTrue(r.outfits.size == 2 && r.pieces == 3 && r.rainyDays == 0 && !r.isReady && r.line == "Mostly cream")
        assertNull(Recap(january, emptyList(), emptyList()).line)
    }

    @Test fun leavingAnOutfitOutMovesTheNumbers() {
        val tops = List(4) { item("T$it", Category.Top) }; val b = item("B", Category.Bottom)
        val r = Recap(january, tops.mapIndexed { i, t -> wear("2027-01-1$i", t, b, rained = i == 0) }, tops + b, setOf(setOf("T0", "B")))
        assertTrue(r.outfits.size == 3 && r.pieces == 4 && r.rainyDays == 0 && r.carried == "B" && r.isReady)
    }

    @Test fun theNewsShowsForThreeDaysUntilSeen() {
        val tops = List(3) { item("T$it", Category.Top) }; val b = item("B", Category.Bottom)
        val d = Data(items = tops + b, wears = tops.mapIndexed { i, t -> wear("2027-01-1$i", t, b) } + wear("2026-11-02", tops[0], b))
        assertEquals(january, Recap.fresh(d, LocalDate.of(2027, 2, 1))?.month)
        assertNull(Recap.fresh(d.copy(recapSeen = "2027-01"), LocalDate.of(2027, 2, 1)))
        // A clock set back doesn't bring an older one up again.
        assertNull(Recap.fresh(d.copy(recapSeen = "2027-03"), LocalDate.of(2027, 2, 1)))
        assertNull(Recap.fresh(d, LocalDate.of(2027, 2, 4)))
        assertNull(Recap.fresh(d, LocalDate.of(2027, 1, 2)))
        // November had one outfit, so it isn't listed.
        assertEquals(listOf(YearMonth.of(2027, 2), january), Recap.all(d, LocalDate.of(2027, 2, 5)).map { it.month })
        assertEquals(d.copy(recapSeen = "2027-01"), Closet.read(JSONObject(Closet.json(d.copy(recapSeen = "2027-01")).toString())))
        assertEquals("", Closet.read(Closet.json(d).apply { remove("recapSeen") }).recapSeen)
    }

    @Test fun everyOutfitHasAPlaceInsideTheCabinet() {
        for (n in 3..6) {
            val cells = RecapLayout.cells(n); val box = RecapLayout.cabinet(n)
            assertTrue(cells.size == n && cells.all { it.left >= box.left && it.top >= box.top && it.right <= box.right && it.bottom <= box.bottom })
            cells.forEachIndexed { i, a -> cells.drop(i + 1).forEach { b -> assertTrue(a.right <= b.left + 0.01f || a.bottom <= b.top + 0.01f) } }
        }
    }
}
