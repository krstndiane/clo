import Foundation
import SwiftData
import Testing
import UIKit
@testable import CLO

/// A piece as it was saved before `sample` existed. The stored entity is named after the class, so it has to be `Item`.
enum Before {
    @Model final class Item {
        var id = UUID()
        var name = ""
        var categoryRaw = ""
        var color = ""
        var warmthRaw = "Light"
        var closed = true
        @Attribute(.externalStorage) var imageData = Data()
        var added = Date.now
        var lastWorn: Date?
        var wornCount = 0
        var campusOK = true
        var uploaded = false
        init() {}
    }
}

@MainActor
struct StylistTests {
    typealias Kind = CLO.Category
    func pick(_ items: [Item], _ weather: Weather? = nil, _ choice: Choice = Choice(), shuffle: Int = 0, day: String = "d", code: DressCode = .free, taste: Taste = Taste()) -> [Kind: Item] {
        Stylist.pick(items, weather: weather, choice: choice, shuffle: shuffle, day: day, today: today, code: code, taste: taste).outfit
    }

    let container = {
        let c = try! ModelContainer(for: Item.self, Look.self, Plan.self, Clash.self, Wear.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        // SwiftData traps if the app goes inactive while a container with changes is being freed. Tests free one each; the app never does.
        c.mainContext.autosaveEnabled = false
        return c
    }()
    let today = Calendar.current.startOfDay(for: .now)

    func item(_ name: String, _ c: CLO.Category, _ w: Warmth = .medium, closed: Bool = true, color: String = "") -> Item {
        let i = Item(name: name, category: c, color: color, warmth: w, closed: closed, imageData: Data())
        container.mainContext.insert(i)
        return i
    }

    @Test func rainPicksClosedShoesAndSaysWhy() {
        let items = [item("Tee", .top, .light), item("Shorts", .bottom), item("Sandals", .shoes, closed: false), item("Loafers", .shoes)]
        let rain = Weather(tempC: 27, feelsC: 30, humidity: 90, rainAt: .now.addingTimeInterval(3 * 3600))
        for s in 0..<4 {
            let o = pick(items, rain, shuffle: s)
            #expect(o[.shoes]?.name == "Loafers")
            #expect(Stylist.reason(o, weather: rain, today: today).hasSuffix("Closed shoes may help."))
        }
    }

    @Test func theReasonFitsTheDayAndNeverArguesWithCLO() {
        let tee = item("Tee", .top, .light), knit = item("Knit", .top, .medium), jeans = item("Jeans", .bottom), loafers = item("Loafers", .shoes), sandals = item("Sandals", .shoes, closed: false)
        let cool = Weather(tempC: 19, feelsC: 18, humidity: 60), rain = Weather(tempC: 27, feelsC: 33, humidity: 90, rainLikely: true), mild = Weather(tempC: 26, feelsC: 27, humidity: 60)
        func why(_ top: Item, _ w: Weather, _ code: DressCode = .free, shoes: Item? = nil, from options: [Item] = [], picked: Bool = false) -> String {
            Stylist.reason([.top: top, .bottom: jeans, .shoes: shoes ?? loafers], weather: w, today: today, code: code, options: options, picked: picked, onScreen: true)
        }
        #expect(why(tee, hot) == "Feels like 39°. This top is light enough for the heat.")
        #expect(why(tee, hot, .campus) == "Feels like 39°. This top is light and OK for campus.")
        #expect(why(knit, hot, from: [tee, knit], picked: true) == "Feels like 39°. This top may be too warm.")
        #expect(why(knit, hot, from: [knit, jeans]) == "Feels like 39°. This is your lightest top.")
        #expect(why(knit, hot, from: [tee, knit]) == "Feels like 39°. Here is an idea for you.")
        #expect(why(tee, rain, .campus) == "Feels like 33° with rain likely, so closed shoes. OK for campus.")
        #expect(why(tee, rain, shoes: sandals) == "Feels like 33° with rain likely. Bring an umbrella.")
        #expect(why(item("Wool", .top, .warm), cool) == "Feels like 18°, so a warm layer.")
        #expect(why(tee, mild, .campus) == "Feels like 27°. All OK for campus.")
        #expect(Stylist.reason([.top: tee, .shoes: loafers], weather: mild, today: today, code: .campus).hasPrefix("Campus rules today."))
    }

    @Test func inTheHeatALightTopGoesFirstUntilItNeedsARest() {
        let tee = item("Red tee", .top, .light, color: "Red"), knits = (0..<3).map { item("Knit \($0)", .top, .medium, color: "Cream") }
        let items = [tee, item("Green jeans", .bottom, color: "Green"), item("S", .shoes)] + knits
        func wins() -> Int { (0..<30).count { pick(items, hot, day: "day\($0)")[.top]?.name == "Red tee" } }
        #expect(wins() >= 24)
        tee.lastWorn = today.addingTimeInterval(-86_400)
        #expect(wins() <= 6)
    }

    @Test func heatKeepsWarmLayersOut() {
        let items = [item("Tee", .top, .light), item("Knit", .top, .warm), item("Jeans", .bottom), item("Sneakers", .shoes)]
        let hot = Weather(tempC: 33, feelsC: 39, humidity: 75)
        for s in 0..<4 {
            #expect(pick(items, hot, shuffle: s)[.top]?.name == "Tee")
        }
    }

    @Test func keptPieceSurvivesShuffleAndOthersChange() {
        let items = [item("A", .top), item("B", .top), item("C", .bottom), item("D", .bottom), item("E", .shoes), item("F", .shoes)]
        let kept = Choice(keeping: [.top: items[0].id])
        let a = pick(items, nil, kept), b = pick(items, nil, kept, shuffle: 1)
        #expect(a[.top]?.name == "A" && b[.top]?.name == "A")
        #expect(a[.bottom]?.id != b[.bottom]?.id)
    }

    @Test func sameDayIsStable() {
        let items = [item("A", .top), item("B", .top), item("C", .bottom), item("E", .shoes)]
        let a = pick(items, day: "2026-12-17")
        let b = pick(items, day: "2026-12-17")
        #expect(a[.top]?.id == b[.top]?.id)
    }

    @Test func campusDayDropsShortsAndSandals() {
        let shorts = item("Shorts", .bottom); shorts.campusOK = false
        let items = [item("Tee", .top), shorts, item("Jeans", .bottom), item("Sandals", .shoes, closed: false), item("Loafers", .shoes)]
        for s in 0..<4 {
            let o = pick(items, shuffle: s, code: .campus)
            #expect(o[.bottom]?.name == "Jeans" && o[.shoes]?.name == "Loafers")
        }
        #expect(pick(items, code: .uniform).isEmpty)
    }

    @Test func dressCodeByWeekday() {
        let raw = DressCode.set(.uniform, weekday: 1, in: DressCode.standard)  // Monday
        let monday = Calendar.current.nextDate(after: .now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
        #expect(DressCode.of(monday, in: raw) == .uniform)
        #expect(DressCode.of(monday.addingTimeInterval(86_400), in: raw) == .free)
    }

    @Test func choiceRoundTrips() {
        var c = Choice(keeping: [.shoes: UUID()])
        c.pick(.top, UUID())
        c.leaveOut(.jacket)
        #expect(Choice(rawValue: c.rawValue) == c)
        #expect(Choice(rawValue: Choice().rawValue) == Choice())
        #expect(Choice(rawValue: "nonsense") == nil)
    }

    @Test func colorNames() {
        #expect(Tagger.colorName((0.05, 0.05, 0.05)) == "Black")
        #expect(Tagger.colorName((0.97, 0.95, 0.91)) == "Cream")
        #expect(Tagger.colorName((0.55, 0.68, 0.85)) == "Blue")
        #expect(Tagger.colorName((0.8, 0.1, 0.12)) == "Red")
        #expect(Tagger.colorName((0.15, 0.2, 0.35)) == "Navy")
        #expect(Tagger.colorName((0.79, 0.78, 0.8)) == "White")
        #expect(Tagger.colorName((0.74, 0.54, 0.18)) == "Yellow")
        #expect(Tagger.colorName((0.14, 0.22, 0.19)) == "Dark green")
    }

    @Test func mostOfThePieceDecidesItsColour() throws {
        // Black with a white sole along the bottom third.
        let shoe = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90)).image { c in
            UIColor(white: 0.1, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 90, height: 60))
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 60, width: 90, height: 30))
        }
        #expect(Tagger.mainColor(try #require(shoe.cgImage)) == "Black")
        #expect(Sample.pieces.filter { $0.asset != "sample-knit" }.allSatisfy { p in
            UIImage(named: p.asset)?.cgImage.flatMap(Tagger.mainColor) != nil
        })
        for (asset, name) in [("sample-red", "Red"), ("sample-dress", "Sage"), ("sample-hoodie", "Grey"), ("sample-skirt", "Black"), ("sample-oxford", "Blue")] {
            #expect(Tagger.mainColor(try #require(UIImage(named: asset)?.cgImage)) == name)
        }
    }

    @Test func lookStatusPrefersPlanThenWornThenSaved() {
        let a = item("A", .top), b = item("B", .bottom)
        let look = Look(itemIDs: [a.id, b.id])
        #expect(LookStatus(look, pieces: [a, b], plans: [], today: today) == .saved(look.saved))
        a.lastWorn = today
        #expect(LookStatus(look, pieces: [a, b], plans: [], today: today) == .saved(look.saved))
        b.lastWorn = today.addingTimeInterval(3600)
        #expect(LookStatus(look, pieces: [a, b], plans: [], today: today) == .worn(today))
        let past = Plan(day: today.addingTimeInterval(-3 * 86_400), itemIDs: [a.id, b.id])
        let next = Plan(day: today.addingTimeInterval(3 * 86_400), itemIDs: [b.id, a.id])
        #expect(LookStatus(look, pieces: [a, b], plans: [past], today: today) == .worn(today))
        #expect(LookStatus(look, pieces: [a, b], plans: [past, next], today: today) == .planned(next.day))
    }

    @Test(arguments: [1, 4]) func tagArrivesFastSwingsAndSettles(tab: Int) {
        var tag = TagSwing(tab: 0)
        var frames = 0, widest = 0.0, furthest = 0.0, arrived = 0
        while tag != TagSwing(tab: tab), frames < 600 {
            tag.step(toward: tab, dt: 1 / 60)
            frames += 1
            widest = max(widest, abs(tag.angle))
            furthest = max(furthest, tag.x)
            if arrived == 0, abs(tag.x - Double(tab) * TagSwing.tab) < 2 { arrived = frames }
        }
        #expect(arrived > 0 && arrived < 30)
        #expect(frames < 180)
        #expect(widest > 0.1 && widest <= 0.5)
        #expect(furthest < Double(tab) * TagSwing.tab + 2)
    }

    @Test func keptPieceInAnotherCategoryIsIgnored() {
        let shoes = item("Loafers", .shoes)
        let items = [item("A", .top), item("C", .bottom), shoes]
        let o = pick(items, nil, Choice(keeping: [.top: shoes.id]))
        #expect(o[.top]?.name == "A" && o[.shoes]?.name == "Loafers")
    }

    @Test func daysAgoCountsCalendarDays() {
        #expect(Date.now.daysAgo == "today")
        #expect(today.addingTimeInterval(-60).daysAgo == "yesterday")
        #expect(Calendar.current.date(byAdding: .day, value: -3, to: today)!.addingTimeInterval(82_000).daysAgo == "3 days ago")
    }

    // MARK: Dresses, jackets and bags

    let hot = Weather(tempC: 33, feelsC: 39, humidity: 75)
    let cool = Weather(tempC: 19, feelsC: 18, humidity: 60)

    func full() -> [Item] {
        [item("Tee", .top, .light), item("Jeans", .bottom), item("Dress", .dress, .light), item("Hoodie", .jacket, .warm), item("Sneakers", .shoes), item("Tote", .bag)]
    }

    @Test func aDressNeverSitsWithATopOrBottom() {
        let items = full()
        var seen = Set<String>()
        for s in 0..<12 {
            let o = pick(items, shuffle: s)
            #expect((o[.dress] == nil) == (o[.top] != nil && o[.bottom] != nil))
            #expect(o[.shoes] != nil)
            seen.insert(o[.dress] == nil ? "separates" : "dress")
        }
        #expect(seen.count == 2)
    }

    @Test func jacketsWaitForCoolDaysAndBagsAlwaysCome() {
        let items = full()
        #expect(pick(items, hot)[.jacket] == nil && pick(items, hot)[.bag] != nil)
        #expect(pick(items, cool)[.jacket]?.name == "Hoodie")
        var c = Choice()
        c.pick(.jacket, items[3].id)
        c.leaveOut(.bag)
        for s in 0..<3 {
            let o = pick(items, hot, c, shuffle: s)
            #expect(o[.jacket]?.name == "Hoodie" && o[.bag] == nil)
            c.shuffle()
        }
    }

    @Test func keepingEitherKindDecidesTheOutfit() {
        let items = full()
        for s in 0..<4 {
            #expect(pick(items, nil, Choice(keeping: [.dress: items[2].id]), shuffle: s)[.top] == nil)
            #expect(pick(items, nil, Choice(keeping: [.bottom: items[1].id]), shuffle: s)[.dress] == nil)
        }
    }

    @Test func choiceMakesRoomAndUndoPutsEverythingBack() {
        let top = UUID(), bottom = UUID(), dress = UUID(), shoes = UUID()
        var c = Choice(keeping: [.bottom: bottom])
        c.pick(.top, top)
        c.pick(.shoes, shoes)
        let before = c.fixed
        c.pick(.dress, dress)
        #expect(c.fixed == [.dress: dress, .shoes: shoes])
        c.leaveOut(.bag)
        // Showing an outfit without a jacket isn't the same as saying no to jackets.
        c.show(before)
        #expect(c.fixed == before && c.without == [.bag])
        c.restore(before, without: [])
        #expect(c.without.isEmpty)
        c.release(.bottom)
        #expect(c.fixed == before)
    }

    @Test func halfAClosetStillGetsAnOutfit() {
        #expect(pick([item("Tee", .top)]).count == 1)
        #expect(pick([item("Tee", .top), item("Shoes", .shoes)]).count == 2)
        #expect(pick([item("Dress", .dress), item("Shoes", .shoes), item("Tee", .top)])[.dress] != nil)
        #expect(pick([]).isEmpty)
        #expect(pick([item("Tote", .bag)]).isEmpty)
    }

    // MARK: Colours and pairs

    @Test func coloursKnowNeutralsAndClashes() {
        func m(_ a: String, _ b: String) -> Double { Tone.match(Tone.parse(a), Tone.parse(b)) }
        #expect(m("Navy", "Red") > 0 && m("Cream", "Black") > 0)
        #expect(m("Red", "Burgundy") > 0)
        #expect(m("Red", "Green") < 0 && m("Purple", "Yellow") < 0)
        #expect(m("Plaid thing", "Red") == 0 && m("", "") == 0)
        #expect(Tone.parse("Cream, black").map(\.name) == ["Cream", "Black"])
        #expect(Tone.parse("maroon").first?.name == "Burgundy")
        // Every name the camera can guess is one the stylist knows.
        for h in stride(from: 0.0, to: 1, by: 0.05) {
            for (r, g, b) in [(1, h, 0.0), (h, 1, 0.1), (0.1, h, 1), (h, 0.1, 1), (0.5, 0.5 * h, 0.2), (h, h, h)] {
                let name = Tagger.colorName((r, g, b))
                #expect(!Tone.parse(name).isEmpty, "\(name)")
            }
        }
    }

    @Test func coloursBreakTiesButWeatherWins() {
        let items = [item("Red tee", .top, .light, color: "Red"), item("Green jeans", .bottom, color: "Green"), item("Cream jeans", .bottom, color: "Cream"), item("Shoes", .shoes, color: "White")]
        var wins = 0
        for d in 0..<30 where pick(items, day: "day\(d)")[.bottom]?.name == "Cream jeans" { wins += 1 }
        #expect(wins >= 25)
        let warm = [item("Wool", .top, .warm, color: "Cream"), item("Tee", .top, .light, color: "Red"), item("Jeans", .bottom, color: "Green"), item("S", .shoes)]
        for d in 0..<10 { #expect(pick(warm, hot, day: "day\(d)")[.top]?.name == "Tee") }
    }

    @Test func aSkippedPairStaysApart() {
        let items = [item("A", .top), item("B", .top), item("C", .bottom), item("D", .bottom), item("S", .shoes)]
        let taste = Taste(blocked: [Pair(items[0].id, items[2].id)])
        for s in 0..<20 {
            let o = pick(items, shuffle: s, taste: taste)
            #expect(!(o[.top]?.name == "A" && o[.bottom]?.name == "C"))
        }
        #expect(Pair(items[0].id, items[2].id) == Pair(items[2].id, items[0].id))
    }

    @Test func skippedPairsLookPastTheFrontOfTheRackAndCountAChosenJacket() {
        // Every light top is skipped with the only bottom. The wool one is far down in this heat but still works.
        let bottom = item("B", .bottom), wool = item("Wool", .top, .warm), light = (0..<30).map { item("L\($0)", .top, .light) }
        let r = Stylist.pick([bottom, wool, item("S", .shoes)] + light, weather: hot, day: "d", today: today, taste: Taste(blocked: Set(light.map { Pair($0.id, bottom.id) })))
        #expect(r.outfit[.top]?.name == "Wool" && !r.onlyBlocked)

        let a = item("A", .top), b = item("B2", .top), jacket = item("J", .jacket), items = [a, b, item("P", .bottom), item("S", .shoes), jacket]
        for s in 0..<6 {
            #expect(pick(items, hot, Choice(keeping: [.jacket: jacket.id]), shuffle: s, taste: Taste(blocked: [Pair(a.id, jacket.id)]))[.top]?.name == "B2")
        }
    }

    @Test func aPlanFollowsTheDressCodeAndNeverMixesADressIn() {
        let sandals = item("Sandals", .shoes, closed: false), top = item("T", .top), was = item("Now a dress", .top), pants = item("P", .bottom)
        let items = [sandals, item("Loafers", .shoes), top, was, pants]
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!
        let campus = String(repeating: "C", count: 7)
        let day = week(items, codes: campus, plans: [Plan(day: tomorrow, itemIDs: [top.id, pants.id, sandals.id])], now: today)[1].day
        #expect(day.outfit[.top] == top.id && day.outfit[.shoes] == items[1].id)
        was.category = .dress
        let mixed = week(items, plans: [Plan(day: tomorrow, itemIDs: [was.id, pants.id, sandals.id])], now: today)[1].day.outfit
        #expect((mixed[.dress] == nil) != (mixed[.bottom] == nil))
    }

    @Test func whenOnlySkippedPairsAreLeftItSaysSo() {
        let items = [item("A", .top), item("C", .bottom), item("S", .shoes)]
        let r = Stylist.pick(items, weather: nil, day: "d", today: today, taste: Taste(blocked: [Pair(items[0].id, items[1].id)]))
        #expect(r.onlyBlocked && r.outfit.count == 3)
        #expect(Stylist.reason(r.outfit, weather: nil, today: today, onlyBlocked: true) == "Only pairs you skipped are left.")
    }

    @Test func shuffleShowsEveryPieceSoonAndIsQuick() {
        let items = (0..<60).map { item("T\($0)", .top) } + (0..<60).map { item("B\($0)", .bottom) } + (0..<20).map { item("S\($0)", .shoes) } + (0..<20).map { item("D\($0)", .dress) }
        let first = (0..<8).map { pick(items, shuffle: $0) }
        #expect(Set(first.compactMap { $0[.shoes]?.id }).count >= 4)
        for (a, b) in zip(first, first.dropFirst()) { #expect(a != b) }
        let start = ContinuousClock.now
        for s in 0..<10 { _ = pick(items, shuffle: s) }
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    // MARK: Days and older closets

    @Test func dayKeyIsTheLocalDay() {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: today)
        let local = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        #expect(Plan.key(today) == local)
        #expect(Plan.key(today.addingTimeInterval(6 * 3600)) == local)
        #expect(Plan.date(local) == today)
    }

    /// A closet saved by the version before dresses and skipped pairs opens with everything in it.
    @Test func anOlderClosetKeepsItsClothes() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "older-\(UUID()).store")
        let photo = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) }), top = UUID(), bottom = UUID()
        try autoreleasepool {
            let old = try ModelContainer(for: Before.Item.self, Look.self, Plan.self, configurations: ModelConfiguration(url: url))
            for (id, name, c) in [(top, "Purple top", Kind.top), (bottom, "Blue bottom", .bottom)] {
                let i = Before.Item()
                (i.id, i.name, i.categoryRaw, i.color, i.wornCount, i.imageData) = (id, name, c.rawValue, "Purple", 3, photo)
                old.mainContext.insert(i)
            }
            old.mainContext.insert(Look(itemIDs: [top, bottom]))
            old.mainContext.insert(Plan(day: today, itemIDs: [top, bottom]))
            try old.mainContext.save()
        }
        let new = try CLOApp.closet(at: url)
        let items = try new.mainContext.fetch(FetchDescriptor<Item>())
        #expect(Set(items.map(\.id)) == [top, bottom] && items.allSatisfy { $0.imageData == photo && $0.wornCount == 3 })
        #expect(try new.mainContext.fetchCount(FetchDescriptor<Look>()) == 1)
        #expect(try new.mainContext.fetchCount(FetchDescriptor<Plan>()) == 1)
        new.mainContext.insert(Clash(Pair(top, bottom)))
        try new.mainContext.save()
        #expect(try new.mainContext.fetchCount(FetchDescriptor<Clash>()) == 1)
        #expect(try new.mainContext.fetchCount(FetchDescriptor<Wear>()) == 0 && items.allSatisfy { !$0.sample })
    }

    @Test func warmthFollowsTheKindUntilChosen() {
        var d = Draft(source: Data())
        #expect(d.warmth == .medium)
        d.category = .top
        #expect(d.warmth == .light)
        d.category = .jacket
        #expect(d.warmth == .warm)
        d.warmth = .medium
        d.category = .dress
        #expect(d.warmth == .medium)
    }

    // MARK: Wear diary

    private func diary() throws -> [Wear] { try container.mainContext.fetch(FetchDescriptor<Wear>(sortBy: [SortDescriptor(\.day)])) }

    @Test func wearingIsLoggedOncePerOutfitPerDay() throws {
        let c = container.mainContext, tee = item("Tee", .top), knit = item("Knit", .top), jeans = item("Jeans", .bottom)
        let first = try #require(Wear.log([tee, jeans], rained: true, at: today, in: c))
        #expect(try diary().count == 1 && diary()[0].rained && diary()[0].day == Plan.key(today) && diary()[0].itemIDs == [tee.id, jeans.id])
        #expect(Wear.log([jeans, tee], rained: false, at: today, in: c) == nil && tee.wornCount == 1)
        // The first one's Undo is still up when another outfit with the same jeans is logged.
        let later = today.addingTimeInterval(60)
        let other = try #require(Wear.log([knit, jeans], rained: false, at: later, in: c))
        first()
        #expect(try diary().map(\.itemIDs) == [[knit.id, jeans.id]] && jeans.wornCount == 1 && jeans.lastWorn == later && tee.lastWorn == nil)
        other()
        #expect(try diary().isEmpty && [tee, knit, jeans].allSatisfy { $0.wornCount == 0 })
    }

    /// Closing CLO right after the tap must not lose the day.
    @Test func wearingAndUndoAreOnDiskAtOnce() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "diary-\(UUID()).store")
        let app = try CLOApp.closet(at: url), tee = Item(name: "Tee", category: .top, color: "", warmth: .light, imageData: Data())
        app.mainContext.insert(tee)
        func onDisk() throws -> [Int] {
            let c = ModelContext(try CLOApp.closet(at: url))
            return [try c.fetchCount(FetchDescriptor<Wear>()), try c.fetch(FetchDescriptor<Item>()).first?.wornCount ?? -1]
        }
        let undo = try #require(Wear.log([tee], rained: false, in: app.mainContext))
        #expect(try onDisk() == [1, 1])
        undo()
        #expect(try onDisk() == [0, 0])
    }

    @Test func aPickedWeatherIsNotAboutYesterday() {
        let store = WeatherStore(), was = store.mode, yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        defer { store.mode = was }
        store.mode = .rainy
        #expect(store.on(today)?.rainText != nil && store.on(yesterday) == store.days[Plan.key(yesterday)])
    }

    @Test func aPastDayCanBeLoggedAndTakenBack() throws {
        let c = container.mainContext, tee = item("Tee", .top), jeans = item("Jeans", .bottom), knit = item("Knit", .top)
        func day(_ i: Int) -> Date { Wear.noon(Calendar.current.date(byAdding: .day, value: i, to: today)!) }
        _ = Wear.log([tee, jeans], rained: false, at: day(-2), in: c)
        // Logged late, after today: today stays the last time the jeans were worn.
        _ = Wear.log([knit, jeans], rained: false, at: day(0), in: c)
        _ = Wear.log([tee, jeans], rained: true, at: day(-1), in: c)
        #expect(jeans.wornCount == 3 && jeans.lastWorn == day(0) && tee.lastWorn == day(-1))
        try Wear.remove(#require(diary().first { $0.day == Plan.key(day(-1)) }), in: c)
        #expect(try diary().count == 2 && tee.wornCount == 1 && tee.lastWorn == day(-2) && jeans.lastWorn == day(0))
        try Wear.remove(#require(diary().first), in: c)
        #expect(tee.wornCount == 0 && tee.lastWorn == nil && jeans.wornCount == 1)
        // Worn before the diary began, so the day before isn't known.
        knit.wornCount = 5
        try Wear.remove(#require(diary().first), in: c)
        #expect(try diary().isEmpty && knit.wornCount == 4 && knit.lastWorn == day(0))
    }

    @Test func theDiaryChangesDayAtLocalMidnight() throws {
        let outfit = [item("Dress", .dress), item("Flats", .shoes)]
        let newYear = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        for t in [newYear - 1, newYear, newYear + 7 * 3600] { _ = Wear.log(outfit, rained: false, at: t, in: container.mainContext) }
        #expect(try diary().map(\.day) == ["2026-12-31", "2027-01-01"])
    }

    @Test func aDeletedPieceLeavesItsDay() throws {
        let tee = item("Tee", .top), jeans = item("Jeans", .bottom)
        _ = Wear.log([tee, jeans], rained: false, in: container.mainContext)
        container.mainContext.delete(tee)
        try container.mainContext.save()
        #expect(try diary().count == 1 && diary()[0].itemIDs.contains(jeans.id))
    }

    @Test func onlyCLOsOwnPiecesAreMarkedAsSamples() throws {
        let c = container.mainContext, mine = item("Black skirt", .bottom, .light, color: "Black")
        Sample.load(into: c)
        // An older closet, with one of ours renamed.
        let ours = try c.fetch(FetchDescriptor<Item>()).filter { $0.id != mine.id }
        #expect(ours.count == Sample.pieces.count && ours.allSatisfy(\.sample))
        ours.forEach { $0.sample = false }
        ours[0].name = "Work shirt"
        try Sample.mark(in: c)
        #expect(ours.allSatisfy(\.sample) && !mine.sample)
    }

    // MARK: Splitting a photo

    @Test func shoesPairWithTheirNearestMatch() {
        func shoe(_ x: Double, _ y: Double, _ w: Double = 0.07) -> Shape { Shape(area: w * 0.14 * 0.8, box: CGRect(x: x, y: y, width: w, height: 0.14)) }
        #expect(Shape.pairs([(0, shoe(0.1, 0.8)), (1, shoe(0.19, 0.8)), (2, shoe(0.6, 0.8)), (3, shoe(0.69, 0.81))]) == [0: 1, 2: 3])
        #expect(Shape.pairs([(0, shoe(0.1, 0.1)), (1, shoe(0.8, 0.8))]).isEmpty)
        #expect(Shape.pairs([(0, shoe(0.1, 0.8)), (1, shoe(0.19, 0.8, 0.02))]).isEmpty)
    }

    @Test func theEmptiestPartOfAPhoto() throws {
        let w = try #require(Shape.emptiest(around: [CGRect(x: 0, y: 0, width: 1, height: 0.75)]))
        #expect(abs(w.minY - 0.75) < 0.05 && w.width > 0.95)
        #expect(Shape.emptiest(around: [CGRect(x: 0, y: 0, width: 1, height: 1)]) == nil)
    }

    @Test func outlinesTellClothesApart() {
        func bands(_ f: (Double) -> Double) -> [Double] { (0..<20).map { f(Double($0) / 19) } }
        #expect(Outline(tall: 1.3, fill: bands { _ in 0.65 }, legs: 0.9).kind == .bottom)
        #expect(Outline(tall: 1.0, fill: bands { 0.45 + 0.5 * $0 }, legs: 0).kind == .bottom)
        #expect(Outline(tall: 1.0, fill: bands { $0 < 0.4 ? 0.9 : 0.68 }, legs: 0).kind == .top)
        #expect(Outline(tall: 1.9, fill: bands { 0.3 + 0.5 * $0 }, legs: 0).kind == .dress)
        #expect(Splitter.kind(labels: ["clothing", "hoodie"], outline: nil) == .jacket)
        #expect(Splitter.kind(labels: ["clothing"], outline: nil) == nil)
        // From real photos: trousers folded in half, and people wearing shoes.
        #expect(Outline(tall: 1.62, fill: bands { 0.68 + 0.3 * $0 }, legs: 0).kind == .bottom)
        // An oversized tee is long too, but not that long.
        #expect(Outline(tall: 1.3, fill: bands { _ in 0.7 }, legs: 0).kind == .top)
        #expect(Splitter.kind(labels: ["adult", "people", "clothing", "shoes"], outline: nil) == nil)
    }

    // MARK: The week ahead

    func week(_ items: [Item], codes: String = DressCode.standard, plans: [Plan] = [], choice: Choice = Choice(), now: Date) -> [(day: MorningDay, pieces: [Item])] {
        Morning.days(.init(items: items, plans: plans, codes: codes, choice: choice, shuffles: 0, taste: Taste(), weather: { _ in self.hot }), now: now)
    }

    @Test func theWeekAheadFollowsPlansUniformsAndTodaysChoice() {
        let items = (0..<4).flatMap { [item("T\($0)", .top, .light), item("B\($0)", .bottom, .light)] } + [item("S", .shoes), item("Dress", .dress, .light)]
        let day2 = Calendar.current.date(byAdding: .day, value: 2, to: today)!, day3 = Calendar.current.date(byAdding: .day, value: 3, to: today)!
        let codes = DressCode.set(.uniform, weekday: Calendar.current.component(.weekday, from: day3) - 1, in: DressCode.standard)
        let plan = Plan(day: day2, itemIDs: [items[0].id, items[1].id, items[8].id])
        let days = week(items, codes: codes, plans: [plan], choice: Choice(keeping: [.dress: items[9].id]), now: today)
        #expect(days.count == 7)
        #expect(days[0].day.outfit[.dress] == items[9].id)
        #expect(Set(days[2].day.outfit.values) == Set(plan.itemIDs))
        #expect(days[3].day.uniform && days[3].pieces.isEmpty)
        // Each day rests what the day before wore.
        let tops = [4, 5, 6].compactMap { days[$0].day.outfit[.top] ?? days[$0].day.outfit[.dress] }
        #expect(Set(tops).count == 3)
        // What the first pick on Today would be, so the reminder matches the app.
        #expect(week(items, now: today)[0].day.outfit == pick(items, hot, day: Plan.key(today)).mapValues(\.id))
    }

    @Test func remindersSkipThePastUniformsAndWornOutfits() {
        func day(_ i: Int, uniform: Bool = false, worn: Bool = false, ids: [String: UUID] = ["Tops": UUID(), "Bottoms": UUID()]) -> MorningDay {
            MorningDay(date: Calendar.current.date(byAdding: .day, value: i, to: today)!, reason: "", names: "", ids: ids, uniform: uniform, worn: worn)
        }
        // Only shoes isn't an outfit. A missing picture doesn't matter.
        let days = [day(0), day(1), day(2, uniform: true), day(3, ids: ["Shoes": UUID()]), day(4, ids: ["Dresses": UUID()])]
        let at7 = today.addingTimeInterval(7 * 3600), at6 = today.addingTimeInterval(6 * 3600)
        #expect(Morning.due(days, at: 390, now: at7).map(\.day) == [days[1], days[4]])
        #expect(Morning.due(days, at: 390, now: at6).count == 3)
        #expect(Morning.due([day(0, worn: true)], at: 390, now: at6).isEmpty)
        let when = Morning.due(days, at: 390, now: at6)[0].when
        #expect(when.hour == 6 && when.minute == 30 && when.day == Calendar.current.component(.day, from: today))
    }

    @Test func theReminderButtonLogsWhatItShowed() throws {
        let c = container.mainContext, d = UserDefaults(suiteName: "wear-\(UUID())")!
        let top = item("Tee", .top), jeans = item("Jeans", .bottom), knit = item("Knit", .top)
        let day = MorningDay(date: today, reason: "", names: "", symbol: "cloud.rain", ids: ["Tops": top.id, "Bottoms": jeans.id])
        let p = try #require(Morning.Promise(Morning.Promise(day).info))
        #expect(p.rained && Set(p.ids) == [top.id, jeans.id])
        // Today was shuffled to something else before the button was tapped.
        d.set(Plan.key(today), forKey: "today.day")
        d.set(Choice(showing: [.top: knit.id]).rawValue, forKey: Choice.key)
        Morning.wear(p, now: today.addingTimeInterval(7 * 3600), in: c, defaults: d)
        #expect(try diary().count == 1 && diary()[0].rained && top.wornCount == 1)
        let shown = d.string(forKey: Choice.key).flatMap(Choice.init)
        #expect(shown?.fixed == [.top: top.id, .bottom: jeans.id] && shown?.without == [.jacket, .bag])
        // Already logged: a second tap leaves a newer shuffle alone.
        d.set("||", forKey: Choice.key)
        Morning.wear(p, now: today.addingTimeInterval(8 * 3600), in: c, defaults: d)
        #expect(try diary().count == 1 && top.wornCount == 1 && d.string(forKey: Choice.key) == "||")

        // Logged, then a piece deleted, then tapped again: still the same outfit.
        c.delete(top)
        Morning.wear(p, now: today.addingTimeInterval(9 * 3600), in: c, defaults: d)
        #expect(try diary().count == 1 && jeans.wornCount == 1)

        // Tapped the next morning: it is still yesterday's outfit, and Today is left alone.
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!, late = tomorrow.addingTimeInterval(3600)
        d.set(Plan.key(tomorrow), forKey: "today.day")
        d.set("||", forKey: Choice.key)
        knit.lastWorn = late
        var other = p
        other.ids = [knit.id, jeans.id]
        // Moved to another kind since. It was still worn.
        jeans.category = .top
        Morning.wear(other, now: late, in: c, defaults: d)
        #expect(try diary().map(\.day) == [p.day, p.day] && diary().contains { $0.itemIDs == [knit.id, jeans.id] } && knit.lastWorn == late && d.string(forKey: Choice.key) == "||")

        // Everything it showed was deleted since.
        other.ids = [UUID()]
        Morning.wear(other, now: late, in: c, defaults: d)
        #expect(try diary().count == 2 && Morning.Promise(["day": 3]) == nil)
    }

    @Test func theWidgetMovesOnAtMidnightThenAsksToOpen() {
        let days = (0..<3).map { MorningDay(date: Calendar.current.date(byAdding: .day, value: $0, to: today)!, reason: "\($0)", names: "", ids: ["Dresses": UUID()]) }
        let noon = today.addingTimeInterval(12 * 3600)
        let t = days.timeline(from: noon)
        #expect(t.map(\.date) == [noon, days[1].date, days[2].date, Calendar.current.date(byAdding: .day, value: 3, to: today)!])
        #expect(t.map(\.day) == [days[0], days[1], days[2], nil])
        // Two days later without opening CLO.
        #expect(days.timeline(from: days[2].date.addingTimeInterval(60)).first?.day == days[2])
        #expect([MorningDay]().timeline(from: noon).map(\.day) == [nil])
    }

    @Test func theSnapshotReadsBackAsWritten() throws {
        let day = MorningDay(date: today, reason: "Light top for the heat.", names: "Blue oxford", temperature: "31°", symbol: "sun.max",
                             picture: "x.png", ids: ["Tops": UUID(), "Bottoms": UUID()])
        let back = try JSONDecoder().decode([MorningDay].self, from: JSONEncoder().encode([day]))
        #expect(back == [day])
        #expect(back[0].card == "x.jpg" && back[0].isOutfit && back[0].outfit.count == 2)
        // The widget can't see `Category`, so its names have to match.
        #expect(Kind.dress.rawValue == "Dresses" && Kind.top.rawValue == "Tops" && Kind.bottom.rawValue == "Bottoms")
    }

    @Test func yesterdaysReadingGivesWayToTodaysForecast() {
        var live = Weather(tempC: 27, feelsC: 30, humidity: 90, rainAt: today.addingTimeInterval(-8 * 3600))
        live.fetched = today.addingTimeInterval(-9 * 3600)
        let forecast = Weather(tempC: 33, feelsC: 39, humidity: 0), noon = today.addingTimeInterval(12 * 3600)
        #expect(WeatherStore.today(live: live, days: [Plan.key(today): forecast], now: noon) == forecast)
        #expect(WeatherStore.today(live: live, days: [:], now: noon) == nil)
        live.fetched = today.addingTimeInterval(3600)
        #expect(WeatherStore.today(live: live, days: [Plan.key(today): forecast], now: noon) == live)
    }

    @Test func holdingAnOutfitKeepsItWhenTasteChanges() {
        let items = (0..<5).flatMap { [item("T\($0)", .top), item("B\($0)", .bottom)] } + [item("S", .shoes), item("S2", .shoes)]
        let worn = pick(items, shuffle: 3)
        var held = Choice()
        held.show(worn.mapValues(\.id))
        let liked = Taste(liked: Set(Pair.all(in: worn.values.map(\.id))))
        #expect(pick(items, nil, held, shuffle: 3, taste: liked) == worn)
    }
}
