package app.clo

import java.io.File
import java.nio.file.Files
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same behaviour as app/CLOTests/StylistTests.swift. */
class StylistTest {
    private val today = LocalDate.now()
    private val hour = 3_600_000L
    private val hot = Weather(33.0, 39.0, 75.0)
    private val cool = Weather(19.0, 18.0, 60.0)
    private val none = Choice()

    private fun item(name: String, c: Category, w: Warmth = Warmth.Medium, closed: Boolean = true, color: String = "", campusOK: Boolean = true) = Item(name, c, color, w, closed, campusOK = campusOK)
    private fun pick(items: List<Item>, weather: Weather? = null, choice: Choice = none, shuffle: Int = 0, date: LocalDate = today, code: DressCode = DressCode.Free, taste: Taste = Taste()) =
        Stylist.pick(items, weather, choice, shuffle, date, today, code, taste).outfit
    private fun Worn.name(c: Category) = this[c]?.name

    @Test fun rainPicksClosedShoesAndSaysWhy() {
        val items = listOf(item("Tee", Category.Top, Warmth.Light), item("Shorts", Category.Bottom), item("Sandals", Category.Shoes, closed = false), item("Loafers", Category.Shoes))
        val rain = Weather(27.0, 30.0, 90.0, System.currentTimeMillis() + 3 * hour)
        for (s in 0 until 4) {
            val o = pick(items, rain, shuffle = s)
            assertEquals("Loafers", o.name(Category.Shoes))
            assertTrue(Stylist.reason(o, rain, today).endsWith("Closed shoes may help."))
        }
    }

    @Test fun theReasonFitsTheDayAndNeverArguesWithCLO() {
        val tee = item("Tee", Category.Top, Warmth.Light); val knit = item("Knit", Category.Top); val jeans = item("Jeans", Category.Bottom)
        val loafers = item("Loafers", Category.Shoes); val sandals = item("Sandals", Category.Shoes, closed = false)
        val rain = Weather(27.0, 33.0, 90.0, rainLikely = true); val mild = Weather(26.0, 27.0, 60.0)
        fun why(top: Item, w: Weather, code: DressCode = DressCode.Free, shoes: Item = loafers, from: List<Item> = emptyList(), picked: Boolean = false) =
            Stylist.reason(mapOf(Category.Top to top, Category.Bottom to jeans, Category.Shoes to shoes), w, today, code, options = from, picked = picked, onScreen = true)
        assertEquals("Feels like 39°. This top is light enough for the heat.", why(tee, hot))
        assertEquals("Feels like 39°. This top is light and OK for campus.", why(tee, hot, DressCode.Campus))
        assertEquals("Feels like 39°. This top may be too warm.", why(knit, hot, from = listOf(tee, knit), picked = true))
        assertEquals("Feels like 39°. This is your lightest top.", why(knit, hot, from = listOf(knit, jeans)))
        assertEquals("Feels like 39°. Here is an idea for you.", why(knit, hot, from = listOf(tee, knit)))
        assertEquals("Feels like 33° with rain likely, so closed shoes. OK for campus.", why(tee, rain, DressCode.Campus))
        assertEquals("Feels like 33° with rain likely. Bring an umbrella.", why(tee, rain, shoes = sandals))
        assertEquals("Feels like 18°, so a warm layer.", why(item("Wool", Category.Top, Warmth.Warm), cool))
        assertEquals("Feels like 27°. All OK for campus.", why(tee, mild, DressCode.Campus))
        assertTrue(Stylist.reason(mapOf(Category.Top to tee, Category.Shoes to loafers), mild, today, DressCode.Campus).startsWith("Campus rules today."))
    }

    @Test fun inTheHeatALightTopGoesFirstUntilItNeedsARest() {
        val tee = item("Red tee", Category.Top, Warmth.Light, color = "Red"); val rest = listOf(item("Green jeans", Category.Bottom, color = "Green"), item("S", Category.Shoes)) + (0 until 3).map { item("Knit $it", Category.Top, color = "Cream") }
        fun wins(t: Item) = (1L..30L).count { Stylist.pick(rest + t, hot, none, 0, today.plusDays(it), today, DressCode.Free, Taste()).outfit.name(Category.Top) == "Red tee" }
        assertTrue(wins(tee) >= 24)
        assertTrue(wins(tee.copy(lastWorn = today.minusDays(1).millis)) <= 6)
    }

    @Test fun heatKeepsWarmLayersOut() {
        val items = listOf(item("Tee", Category.Top, Warmth.Light), item("Knit", Category.Top, Warmth.Warm), item("Jeans", Category.Bottom), item("Sneakers", Category.Shoes))
        for (s in 0 until 4) assertEquals("Tee", pick(items, hot, shuffle = s).name(Category.Top))
    }

    @Test fun keptPieceSurvivesShuffleAndOthersChange() {
        val items = listOf(item("A", Category.Top), item("B", Category.Top), item("C", Category.Bottom), item("D", Category.Bottom), item("E", Category.Shoes), item("F", Category.Shoes))
        val kept = Choice.keeping(mapOf(Category.Top to items[0].id))
        val a = pick(items, choice = kept); val b = pick(items, choice = kept, shuffle = 1)
        assertTrue(a.name(Category.Top) == "A" && b.name(Category.Top) == "A")
        assertNotEquals(a.name(Category.Bottom), b.name(Category.Bottom))
    }

    @Test fun sameDayIsStable() {
        val items = listOf(item("A", Category.Top), item("B", Category.Top), item("C", Category.Bottom), item("E", Category.Shoes))
        assertEquals(pick(items), pick(items))
    }

    @Test fun campusDayDropsShortsAndSandals() {
        val items = listOf(item("Tee", Category.Top), item("Shorts", Category.Bottom, campusOK = false), item("Jeans", Category.Bottom), item("Sandals", Category.Shoes, closed = false), item("Loafers", Category.Shoes))
        for (s in 0 until 4) {
            val o = pick(items, shuffle = s, code = DressCode.Campus)
            assertTrue(o.name(Category.Bottom) == "Jeans" && o.name(Category.Shoes) == "Loafers")
        }
        assertTrue(pick(items, code = DressCode.Uniform).isEmpty())
    }

    @Test fun dressCodeByWeekday() {
        val raw = DressCode.set(DressCode.Uniform, 1, DressCode.STANDARD)
        val monday = today.with(TemporalAdjusters.next(DayOfWeek.MONDAY))
        assertEquals(DressCode.Uniform, DressCode.of(monday, raw))
        assertEquals(DressCode.Free, DressCode.of(monday.plusDays(1), raw))
        assertEquals(DressCode.Free, DressCode.of(monday.minusDays(1), raw))
    }

    @Test fun choiceRoundTrips() {
        val c = Choice.keeping(mapOf(Category.Shoes to "s")).pick(Category.Top, "t").leaveOut(Category.Jacket)
        assertEquals(c, Choice.of(c.raw))
        assertEquals(none, Choice.of(none.raw))
        assertNull(Choice.of("nonsense"))
    }

    @Test fun colorNames() {
        assertEquals("Black", colorName(0.05, 0.05, 0.05))
        assertEquals("Cream", colorName(0.97, 0.95, 0.91))
        assertEquals("Blue", colorName(0.55, 0.68, 0.85))
        assertEquals("Red", colorName(0.8, 0.1, 0.12))
        assertEquals("Navy", colorName(0.15, 0.2, 0.35))
        assertEquals("White", colorName(0.79, 0.78, 0.8))
        assertEquals("Yellow", colorName(0.74, 0.54, 0.18))
        assertEquals("Dark green", colorName(0.14, 0.22, 0.19))
    }

    @Test fun mostOfThePieceDecidesItsColour() {
        // Black with a white sole along the bottom third.
        assertEquals("Black", mainColor(IntArray(900) { if (it < 600) 0xFF1A1A1A.toInt() else 0xFFFFFFFF.toInt() }))
        assertNull(mainColor(IntArray(10)))
    }

    @Test fun lookStatusPrefersPlanThenWornThenSaved() {
        var a = item("A", Category.Top); var b = item("B", Category.Bottom)
        val look = Look(listOf(a.id, b.id))
        val saved = "Saved ${today.format("MMM d")}"
        fun status(vararg plans: Plan) = lookStatus(look, listOf(a, b), plans.toList(), today).text
        assertEquals(saved, status())
        a = a.copy(lastWorn = today.millis)
        assertEquals(saved, status())
        b = b.copy(lastWorn = today.millis + hour)
        assertEquals("Worn today", status())
        val past = Plan(today.minusDays(3), listOf(a.id, b.id)); val next = Plan(today.plusDays(3), listOf(b.id, a.id))
        assertEquals("Worn today", status(past))
        assertEquals("Planned ${next.day.format("EEE")}", status(past, next))
    }

    @Test fun keptPieceInAnotherCategoryIsIgnored() {
        val shoes = item("Loafers", Category.Shoes)
        val o = pick(listOf(item("A", Category.Top), item("C", Category.Bottom), shoes), choice = Choice.keeping(mapOf(Category.Top to shoes.id)))
        assertTrue(o.name(Category.Top) == "A" && o.name(Category.Shoes) == "Loafers")
    }

    @Test fun daysAgoCountsCalendarDays() {
        assertEquals("today", System.currentTimeMillis().localDate.ago())
        assertEquals("yesterday", (today.millis - 60_000).localDate.ago())
        assertEquals("3 days ago", (today.minusDays(3).millis + 82_000_000).localDate.ago())
    }

    // Dresses, jackets and bags

    private fun full() = listOf(item("Tee", Category.Top, Warmth.Light), item("Jeans", Category.Bottom), item("Dress", Category.Dress, Warmth.Light), item("Hoodie", Category.Jacket, Warmth.Warm), item("Sneakers", Category.Shoes), item("Tote", Category.Bag))

    @Test fun aDressNeverSitsWithATopOrBottom() {
        val items = full()
        val dresses = (0 until 12).map { s ->
            val o = pick(items, shuffle = s)
            assertEquals(Category.Dress !in o, Category.Top in o && Category.Bottom in o)
            assertTrue(Category.Shoes in o)
            Category.Dress in o
        }
        assertEquals(2, dresses.toSet().size)
    }

    @Test fun jacketsWaitForCoolDaysAndBagsAlwaysCome() {
        val items = full()
        assertTrue(Category.Jacket !in pick(items, hot) && Category.Bag in pick(items, hot))
        assertEquals("Hoodie", pick(items, cool).name(Category.Jacket))
        var c = none.pick(Category.Jacket, items[3].id).leaveOut(Category.Bag)
        for (s in 0 until 3) {
            val o = pick(items, hot, c, s)
            assertTrue(o.name(Category.Jacket) == "Hoodie" && Category.Bag !in o)
            c = c.shuffle()
        }
    }

    @Test fun keepingEitherKindDecidesTheOutfit() {
        val items = full()
        for (s in 0 until 4) {
            assertTrue(Category.Top !in pick(items, choice = Choice.keeping(mapOf(Category.Dress to items[2].id)), shuffle = s))
            assertTrue(Category.Dress !in pick(items, choice = Choice.keeping(mapOf(Category.Bottom to items[1].id)), shuffle = s))
        }
    }

    @Test fun choiceMakesRoomAndUndoPutsEverythingBack() {
        var c = Choice.keeping(mapOf(Category.Bottom to "b")).pick(Category.Top, "t").pick(Category.Shoes, "s")
        val before = c.fixed
        c = c.pick(Category.Dress, "d")
        assertEquals(mapOf(Category.Dress to "d", Category.Shoes to "s"), c.fixed)
        // Showing an outfit without a jacket isn't the same as saying no to jackets.
        c = c.leaveOut(Category.Bag).show(before)
        assertTrue(c.fixed == before && c.without == setOf(Category.Bag))
        c = c.restore(before, emptySet())
        assertTrue(c.without.isEmpty())
        assertEquals(before, c.release(Category.Bottom).fixed)
    }

    @Test fun halfAClosetStillGetsAnOutfit() {
        assertEquals(1, pick(listOf(item("Tee", Category.Top))).size)
        assertEquals(2, pick(listOf(item("Tee", Category.Top), item("Shoes", Category.Shoes))).size)
        assertTrue(Category.Dress in pick(listOf(item("Dress", Category.Dress), item("Shoes", Category.Shoes), item("Tee", Category.Top))))
        assertTrue(pick(emptyList()).isEmpty())
        assertTrue(pick(listOf(item("Tote", Category.Bag))).isEmpty())
    }

    // Colours and pairs

    @Test fun coloursKnowNeutralsAndClashes() {
        fun m(a: String, b: String) = Tone.match(Tone.parse(a), Tone.parse(b))
        assertTrue(m("Navy", "Red") > 0 && m("Cream", "Black") > 0)
        assertTrue(m("Red", "Burgundy") > 0)
        assertTrue(m("Red", "Green") < 0 && m("Purple", "Yellow") < 0)
        assertTrue(m("Plaid thing", "Red") == 0.0 && m("", "") == 0.0)
        assertEquals(listOf("Cream", "Black"), Tone.parse("Cream, black").map { it.name })
        assertEquals("Burgundy", Tone.parse("maroon").first().name)
        // Every name the camera can guess is one the stylist knows.
        for (i in 0..19) {
            val h = i * 0.05
            for ((r, g, b) in listOf(Triple(1.0, h, 0.0), Triple(h, 1.0, 0.1), Triple(0.1, h, 1.0), Triple(h, 0.1, 1.0), Triple(0.5, 0.5 * h, 0.2), Triple(h, h, h))) {
                assertTrue(colorName(r, g, b), Tone.parse(colorName(r, g, b)).isNotEmpty())
            }
        }
    }

    @Test fun coloursBreakTiesButWeatherWins() {
        val items = listOf(item("Red tee", Category.Top, Warmth.Light, color = "Red"), item("Green jeans", Category.Bottom, color = "Green"), item("Cream jeans", Category.Bottom, color = "Cream"), item("Shoes", Category.Shoes, color = "White"))
        assertTrue((0L until 30).count { pick(items, date = today.plusDays(it)).name(Category.Bottom) == "Cream jeans" } >= 25)
        val warm = listOf(item("Wool", Category.Top, Warmth.Warm, color = "Cream"), item("Tee", Category.Top, Warmth.Light, color = "Red"), item("Jeans", Category.Bottom, color = "Green"), item("S", Category.Shoes))
        for (d in 0L until 10) assertEquals("Tee", pick(warm, hot, date = today.plusDays(d)).name(Category.Top))
    }

    @Test fun aSkippedPairStaysApart() {
        val items = listOf(item("A", Category.Top), item("B", Category.Top), item("C", Category.Bottom), item("D", Category.Bottom), item("S", Category.Shoes))
        val taste = Taste(blocked = setOf(Pair.of(items[0].id, items[2].id)))
        for (s in 0 until 20) {
            val o = pick(items, shuffle = s, taste = taste)
            assertFalse(o.name(Category.Top) == "A" && o.name(Category.Bottom) == "C")
        }
        assertEquals(Pair.of(items[0].id, items[2].id), Pair.of(items[2].id, items[0].id))
    }

    @Test fun skippedPairsLookPastTheFrontOfTheRackAndCountAChosenJacket() {
        // Every light top is skipped with the only bottom. The wool one is far down in this heat but still works.
        val bottom = item("B", Category.Bottom); val wool = item("Wool", Category.Top, Warmth.Warm); val light = (0 until 30).map { item("L$it", Category.Top, Warmth.Light) }
        val r = Stylist.pick(listOf(bottom, wool, item("S", Category.Shoes)) + light, hot, date = today, taste = Taste(blocked = light.map { Pair.of(it.id, bottom.id) }.toSet()))
        assertTrue(r.outfit.name(Category.Top) == "Wool" && !r.onlyBlocked)

        val a = item("A", Category.Top); val jacket = item("J", Category.Jacket)
        val items = listOf(a, item("B2", Category.Top), item("P", Category.Bottom), item("S", Category.Shoes), jacket)
        for (s in 0 until 6) assertEquals("B2", pick(items, hot, Choice.keeping(mapOf(Category.Jacket to jacket.id)), s, taste = Taste(blocked = setOf(Pair.of(a.id, jacket.id)))).name(Category.Top))
    }

    @Test fun whenOnlySkippedPairsAreLeftItSaysSo() {
        val items = listOf(item("A", Category.Top), item("C", Category.Bottom), item("S", Category.Shoes))
        val r = Stylist.pick(items, null, date = today, taste = Taste(blocked = setOf(Pair.of(items[0].id, items[1].id))))
        assertTrue(r.onlyBlocked && r.outfit.size == 3)
        assertEquals("Only pairs you skipped are left.", Stylist.reason(r.outfit, null, today, onlyBlocked = true))
    }

    @Test fun shuffleShowsEveryPieceSoonAndIsQuick() {
        val items = (0 until 60).flatMap { listOf(item("T$it", Category.Top), item("B$it", Category.Bottom)) } + (0 until 20).flatMap { listOf(item("S$it", Category.Shoes), item("D$it", Category.Dress)) }
        val first = (0 until 8).map { pick(items, shuffle = it) }
        assertTrue(first.mapNotNull { it.name(Category.Shoes) }.toSet().size >= 4)
        first.zipWithNext { a, b -> assertNotEquals(a, b) }
        val start = System.nanoTime()
        for (s in 0 until 10) pick(items, shuffle = s)
        assertTrue(System.nanoTime() - start < 3_000_000_000)
    }

    // Days and the closet file

    @Test fun daysAreLocal() {
        assertEquals(today, today.millis.localDate)
        assertEquals(today, (today.millis + 6 * hour).localDate)
        assertEquals(today.minusDays(1), (today.millis - 1).localDate)
    }

    @Test fun theClosetReadsBackAsWritten() {
        val folder = Files.createTempDirectory("closet").toFile()
        val a = item("Blue oxford", Category.Top, Warmth.Light, color = "Blue").copy(lastWorn = 5, wornCount = 3); val b = item("Sandals", Category.Shoes, closed = false, campusOK = false)
        val d = Data(
            true, listOf(a, b), listOf(Look(listOf(a.id, b.id))), listOf(Plan(today, listOf(a.id))), listOf(Pair.of(a.id, b.id)), "FCCCCUF", today.toString(),
            Choice.keeping(mapOf(Category.Top to a.id)), 4, Sky(WeatherMode.Rainy, hot.copy(rainAt = 9, place = "Manila"), mapOf(today to cool), true), MorningPrefs(true, 400, true, true),
            listOf(Wear(today, listOf(a.id, b.id), true)),
        )
        assertEquals(d, Closet.read(JSONObject(Closet.json(d).toString())))
        assertEquals(Data(), Closet.read(Closet.json(Data())))

        val closet = Closet(folder)
        assertTrue(runBlocking { closet.change { d }.await() })
        assertEquals(d, Closet(folder).data)

        // A file that can't be read is put aside, never written over.
        File(folder, "closet.json").writeText("{half")
        assertEquals(Data(), Closet(folder).data)
        assertEquals("{half", folder.listFiles()!!.single { it.name.startsWith("closet-unreadable") }.readText())
    }

    @Test fun aClosetFromBeforeTheDiaryOpens() {
        val ours = item("Work shirt", Category.Top).copy(image = "1.webp"); val mine = item("Blue oxford", Category.Top, Warmth.Light, color = "Blue").copy(image = "2.jpg")
        val old = Closet.json(Data(items = listOf(ours, mine))).apply { remove("wears"); getJSONArray("items").map { getJSONObject(it) }.forEach { it.remove("sample") } }
        assertEquals(Data(items = listOf(ours.copy(sample = true), mine)), Closet.read(old))
    }

    @Test fun warmthFollowsTheKindUntilChosen() {
        val d = Draft(File("photo"))
        assertEquals(Warmth.Medium, d.warmth)
        assertEquals(Warmth.Light, d.copy(category = Category.Top).warmth)
        assertEquals(Warmth.Warm, d.copy(category = Category.Jacket).warmth)
        assertEquals(Warmth.Medium, d.copy(category = Category.Jacket, chosenWarmth = Warmth.Medium).copy(category = Category.Dress).warmth)
    }

    // Wear diary

    @Test fun wearingIsLoggedOncePerOutfitPerDay() {
        val tee = item("Tee", Category.Top); val knit = item("Knit", Category.Top); val jeans = item("Jeans", Category.Bottom)
        val a = listOf(tee.id, jeans.id); val b = listOf(knit.id, jeans.id); val noon = today.millis + 12 * hour
        val start = Data(items = listOf(tee, knit, jeans))
        val first = start.wearing(a, true, noon)
        assertEquals(listOf(Wear(today, a, true)), first.wears)
        val again = first.wearing(a, false, noon)
        assertEquals(first, again)
        // Undoing the second tap leaves what the first one wrote.
        assertEquals(first, again.unwearing(first, again))
        val later = noon + 60_000; val other = first.wearing(b, false, later)
        assertEquals(2, other.wears.size)
        assertEquals(2, other.items.last().wornCount)
        assertEquals(first, other.unwearing(first, other))
        assertEquals(start.copy(shuffles = 3), first.copy(shuffles = 3).unwearing(start, first))
        // The first one's Undo is still up when another outfit with the same jeans is logged.
        assertEquals(start.wearing(b, false, later), other.unwearing(start, first))
    }

    @Test fun aPickedWeatherIsNotAboutYesterday() {
        val sky = Sky(WeatherMode.Rainy, null, mapOf(today.minusDays(1) to hot))
        assertTrue(sky.on(today)?.rainText != null && sky.on(today.minusDays(1)) == hot && sky.on(today.minusDays(2)) == null)
    }

    @Test fun aPastDayCanBeLoggedAndTakenBack() {
        val tee = item("Tee", Category.Top); val jeans = item("Jeans", Category.Bottom); val knit = item("Knit", Category.Top)
        fun day(i: Long) = today.plusDays(i).noon
        // Logged late, after today: today stays the last time the jeans were worn.
        var d = Data(items = listOf(tee, jeans, knit)).wearing(listOf(tee.id, jeans.id), false, day(-2))
            .wearing(listOf(knit.id, jeans.id), false, day(0)).wearing(listOf(tee.id, jeans.id), true, day(-1))
        fun last(i: Int) = d.items[i].lastWorn
        fun count(i: Int) = d.items[i].wornCount
        assertTrue(count(1) == 3 && last(1) == day(0) && last(0) == day(-1))
        d = d.without(d.wears[2])
        assertTrue(d.wears.size == 2 && count(0) == 1 && last(0) == day(-2) && last(1) == day(0))
        d = d.without(d.wears[0])
        assertTrue(count(0) == 0 && last(0) == null && count(1) == 1)
        // Worn before the diary began, so the day before isn't known.
        d = d.copy(items = d.items.map { if (it.id == knit.id) it.copy(wornCount = 5) else it }).let { it.without(it.wears[0]) }
        assertTrue(d.wears.isEmpty() && count(2) == 4 && last(2) == day(0))
    }

    @Test fun theDiaryChangesDayAtLocalMidnight() {
        val dress = item("Dress", Category.Dress); val newYear = LocalDate.of(2027, 1, 1)
        val d = listOf(-1L, 0L, 7 * hour).fold(Data(items = listOf(dress))) { d, t -> d.wearing(listOf(dress.id), false, newYear.millis + t) }
        assertEquals(listOf(newYear.minusDays(1), newYear), d.wears.map { it.day })
    }

    // Weather

    @Test fun theForecastIsReadInItsOwnTime() {
        val now = today.millis + 10 * hour
        val offset = java.time.ZoneId.systemDefault().rules.getOffset(java.time.Instant.ofEpochMilli(now)).totalSeconds
        val text = """{"utc_offset_seconds":$offset,"current":{"temperature_2m":31.4,"apparent_temperature":37,"relative_humidity_2m":74},
            "hourly":{"time":["${today}T08:00","${today}T16:00","${today}T17:00"],"precipitation_probability":[90,null,60]},
            "daily":{"time":["$today","${today.plusDays(1)}"],"temperature_2m_max":[33,null],"apparent_temperature_max":[39,null],"precipitation_probability_max":[60,10]}}"""
        val (w, days) = Forecast.read(text, "Manila", now)
        assertEquals(today.millis + 17 * hour, w.rainAt)
        assertEquals("31°", w.degrees)
        assertTrue(days.keys == setOf(today) && days.getValue(today).rainLikely && days.getValue(today).rainText == "Rain likely")
        assertTrue(Forecast.url(14.59949, 120.98421).contains("latitude=14.60&longitude=120.98&"))
    }

    @Test fun yesterdaysWeatherGivesWayToTheForecast() {
        val old = hot.copy(rainAt = today.millis - hour, fetched = today.millis - hour)
        assertEquals(cool, Sky(live = old, days = mapOf(today to cool)).current)
        assertNull(Sky(live = old).current)
        assertEquals(hot, Sky(live = hot).current)
        assertTrue(Sky(WeatherMode.Rainy).on(today.plusDays(1))!!.rainLikely)
    }

    // Splitting a photo

    @Test fun shoesPairWithTheirNearestMatch() {
        fun shoe(x: Double, y: Double, w: Double = 0.07) = Shape(w * 0.14 * 0.8, Box(x, y, x + w, y + 0.14))
        assertEquals(setOf(0 to 1, 2 to 3), Splitter.pairs(listOf(shoe(0.1, 0.8), shoe(0.19, 0.8), shoe(0.6, 0.8), shoe(0.69, 0.81))).toSet())
        assertTrue(Splitter.pairs(listOf(shoe(0.1, 0.1), shoe(0.8, 0.8))).isEmpty())
        assertTrue(Splitter.pairs(listOf(shoe(0.1, 0.8), shoe(0.19, 0.8, 0.02))).isEmpty())
    }

    @Test fun outlinesTellClothesApart() {
        fun bands(f: (Double) -> Double) = (0 until 20).map { f(it / 19.0) }
        assertEquals(Category.Bottom, Outline(1.3, bands { 0.65 }, 0.9).kind)
        assertEquals(Category.Bottom, Outline(1.0, bands { 0.45 + 0.5 * it }, 0.0).kind)
        assertEquals(Category.Top, Outline(1.0, bands { if (it < 0.4) 0.9 else 0.68 }, 0.0).kind)
        assertEquals(Category.Dress, Outline(1.9, bands { 0.3 + 0.5 * it }, 0.0).kind)
        assertEquals(Category.Bottom, Outline(1.62, bands { 0.68 + 0.3 * it }, 0.0).kind)
        assertEquals(Category.Top, Outline(1.3, bands { 0.7 }, 0.0).kind)
        // A hoodie, from a photo.
        assertEquals(Category.Jacket, Outline(0.95, listOf(.1, .23, .3, .33, .34, .35, .5, .6, .6, .7, .7, .8, .8, .9, .9, .9, .8, .8, .3, .1), 0.11).kind)
        // Two shoes with a gap all the way down, and a tote with handles.
        assertEquals(Category.Shoes, Outline(1.36, bands { 0.8 }, 1.0, 1.0).kind)
        assertEquals(Category.Bag, Outline(1.61, bands { if (it < 0.4) 0.13 else 1.0 }, 0.0, 0.73).kind)
    }

    /** A stand-in for the model: the piece under the tap, or a vague smear of floor. */
    @Test fun everyPieceIsFoundOnceAndTheFloorIsNot() {
        val w = 96; val h = 128
        val pieces = listOf(intArrayOf(10, 10, 40, 50), intArrayOf(56, 12, 84, 60), intArrayOf(14, 70, 44, 116), intArrayOf(62, 90, 70, 108))
        fun at(x: Int, y: Int) = pieces.indexOfFirst { x >= it[0] && y >= it[1] && x < it[2] && y < it[3] }
        // The third is nearly the colour of the floor.
        val colors = listOf(0x2F4F8F, 0xB03030, 0xC6BEB2, 0x202020)
        val pixels = IntArray(w * h) { i -> at(i % w, i / w).let { if (it < 0) 0xDDDDD5 else colors[it] } }
        var taps = 0
        val found = Splitter.find(Grid(w, h), pixels) { fx, fy ->
            taps++
            val under = at((fx * w).toInt(), (fy * h).toInt())
            Soft(w, h, FloatArray(w * h) { if (at(it % w, it / w) == under) if (under < 0) 0.6f else 1f else 0f })
        }
        assertEquals(pieces.indices.toList(), found.map { f -> at((f.x * w).toInt(), (f.y * h).toInt()) }.sorted())
        assertTrue(taps <= 32)
    }

    // The week ahead

    private fun week(items: List<Item>, codes: String = DressCode.STANDARD, plans: List<Plan> = emptyList(), choice: Choice = none) =
        Morning.days(Data(items = items, codes = codes, plans = plans, choice = choice), today) { hot }

    @Test fun aPlanFollowsTheDressCodeAndNeverMixesADressIn() {
        val sandals = item("Sandals", Category.Shoes, closed = false); val loafers = item("Loafers", Category.Shoes); val top = item("T", Category.Top); val was = item("Now a dress", Category.Top); val pants = item("P", Category.Bottom)
        val day = week(listOf(sandals, loafers, top, was, pants), "CCCCCCC", listOf(Plan(today.plusDays(1), listOf(top.id, pants.id, sandals.id))))[1]
        assertTrue(day.outfit[Category.Top] == top.id && day.outfit[Category.Shoes] == loafers.id)
        val mixed = week(listOf(sandals, loafers, top, was.copy(category = Category.Dress), pants), plans = listOf(Plan(today.plusDays(1), listOf(was.id, pants.id, sandals.id))))[1].outfit
        assertTrue((Category.Dress in mixed) != (Category.Bottom in mixed))
    }

    @Test fun theWeekAheadFollowsPlansUniformsAndTodaysChoice() {
        val items = (0 until 4).flatMap { listOf(item("T$it", Category.Top, Warmth.Light), item("B$it", Category.Bottom, Warmth.Light)) } + item("S", Category.Shoes) + item("Dress", Category.Dress, Warmth.Light)
        val codes = DressCode.set(DressCode.Uniform, today.plusDays(3).dayOfWeek.value % 7, DressCode.STANDARD)
        val plan = Plan(today.plusDays(2), listOf(items[0].id, items[1].id, items[8].id))
        val days = week(items, codes, listOf(plan), Choice.keeping(mapOf(Category.Dress to items[9].id)))
        assertEquals(7, days.size)
        assertEquals(items[9].id, days[0].outfit[Category.Dress])
        assertEquals(plan.itemIDs.toSet(), days[2].outfit.values.toSet())
        assertTrue(days[3].uniform && days[3].outfit.isEmpty())
        // Each day rests what the day before wore.
        assertEquals(3, listOf(4, 5, 6).map { days[it].outfit[Category.Top] ?: days[it].outfit[Category.Dress] }.toSet().size)
        // What the first pick on Today would be, so the reminder matches the app.
        assertEquals(pick(items, hot).mapValues { it.value.id }, week(items)[0].outfit)
    }

    @Test fun remindersSkipThePastUniformsAndWornOutfits() {
        val both = mapOf(Category.Top to "t", Category.Bottom to "b")
        fun day(i: Long, uniform: Boolean = false, worn: Boolean = false, outfit: Outfit = both) = MorningDay(today.plusDays(i), outfit = outfit, uniform = uniform, worn = worn)
        // Only shoes isn't an outfit.
        val days = listOf(day(0), day(1), day(2, uniform = true), day(3, outfit = mapOf(Category.Shoes to "s")), day(4, outfit = mapOf(Category.Dress to "d")))
        val at6 = today.millis + 6 * hour
        assertEquals(listOf(days[1], days[4]), Morning.due(days, 390, today.millis + 7 * hour).map { it.first })
        assertEquals(3, Morning.due(days, 390, at6).size)
        assertTrue(Morning.due(listOf(day(0, worn = true)), 390, at6).isEmpty())
        assertEquals(at6 + hour / 2, Morning.due(days, 390, at6)[0].second)
    }

    @Test fun theReminderButtonLogsWhatItShowed() {
        val top = item("Tee", Category.Top); val jeans = item("Jeans", Category.Bottom); val knit = item("Knit", Category.Top)
        val outfit = mapOf(Category.Top to top.id, Category.Bottom to jeans.id)
        val p = Promise(MorningDay(today, symbol = "rain", outfit = outfit)); val at7 = today.millis + 7 * hour
        // Today was shuffled to something else before the button was tapped.
        val d = Data(items = listOf(top, jeans, knit), day = today.toString(), choice = Choice.showing(mapOf(Category.Top to knit.id)))
        val worn = d.wearing(p, at7)
        assertEquals(listOf(Wear(today, listOf(top.id, jeans.id), true)), worn.wears)
        assertTrue(worn.choice.fixed == outfit && worn.choice.without == setOf(Category.Jacket, Category.Bag))
        // Already logged: a second tap leaves a newer shuffle alone.
        val shuffled = worn.copy(choice = none, shuffles = 2)
        assertEquals(shuffled, shuffled.wearing(p, at7 + hour))

        // Logged, then a piece deleted, then tapped again: still the same outfit.
        val without = worn.copy(items = worn.items - worn.items[0])
        assertEquals(without, without.wearing(p, at7 + hour))

        // Tapped the next morning: it is still yesterday's outfit, and Today is left alone.
        val late = today.plusDays(1).millis + hour
        // The jeans were moved to another kind since. They were still worn.
        val next = d.copy(items = listOf(top.copy(lastWorn = late), jeans.copy(category = Category.Top), knit), day = today.plusDays(1).toString())
        val after = next.wearing(p, late)
        assertTrue(after.wears.single().let { it.day == today && it.itemIDs == listOf(top.id, jeans.id) } && after.items[0].lastWorn == late && after.choice == next.choice)

        // Everything it showed was deleted since.
        assertEquals(next, next.wearing(p.copy(ids = listOf("gone")), late))
    }

    @Test fun theSnapshotReadsBackAsWritten() {
        val day = MorningDay(today, "Light top for the heat.", "Blue oxford", "31°", "sun", "x.png", mapOf(Category.Top to "t", Category.Bottom to "b"))
        val back = MorningStore.read(MorningStore.write(listOf(day, MorningDay(today.plusDays(1), uniform = true))))
        assertEquals(day, back[0])
        assertTrue(back[0].isOutfit && !back[1].isOutfit && back[1].picture == null)
        assertNotNull(back[1].date)
    }
}
