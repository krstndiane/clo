import Foundation
import SwiftData
import Testing
@testable import CLO

@MainActor
struct StylistTests {
    let container = try! ModelContainer(for: Item.self, Look.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let today = Calendar.current.startOfDay(for: .now)

    func item(_ name: String, _ c: CLO.Category, _ w: Warmth = .medium, closed: Bool = true) -> Item {
        let i = Item(name: name, category: c, color: "", warmth: w, closed: closed, imageData: Data())
        container.mainContext.insert(i)
        return i
    }

    @Test func rainPicksClosedShoesAndSaysWhy() {
        let items = [item("Tee", .top, .light), item("Shorts", .bottom), item("Sandals", .shoes, closed: false), item("Loafers", .shoes)]
        let rain = Weather(tempC: 27, feelsC: 30, humidity: 90, rainAt: .now.addingTimeInterval(3 * 3600))
        for s in 0..<4 {
            let o = Stylist.pick(items, weather: rain, kept: [:], shuffle: s, day: "d", today: today)
            #expect(o[.shoes]?.name == "Loafers")
            #expect(Stylist.reason(o, weather: rain, today: today).hasSuffix("Closed shoes may help."))
        }
    }

    @Test func heatKeepsWarmLayersOut() {
        let items = [item("Tee", .top, .light), item("Knit", .top, .warm), item("Jeans", .bottom), item("Sneakers", .shoes)]
        let hot = Weather(tempC: 33, feelsC: 39, humidity: 75)
        for s in 0..<4 {
            #expect(Stylist.pick(items, weather: hot, kept: [:], shuffle: s, day: "d", today: today)[.top]?.name == "Tee")
        }
    }

    @Test func keptPieceSurvivesShuffleAndOthersChange() {
        let items = [item("A", .top), item("B", .top), item("C", .bottom), item("D", .bottom), item("E", .shoes), item("F", .shoes)]
        let kept = [CLO.Category.top: items[0].id]
        let a = Stylist.pick(items, weather: nil, kept: kept, shuffle: 0, day: "d", today: today)
        let b = Stylist.pick(items, weather: nil, kept: kept, shuffle: 1, day: "d", today: today)
        #expect(a[.top]?.name == "A" && b[.top]?.name == "A")
        #expect(a[.bottom]?.id != b[.bottom]?.id)
    }

    @Test func sameDayIsStable() {
        let items = [item("A", .top), item("B", .top), item("C", .bottom), item("E", .shoes)]
        let a = Stylist.pick(items, weather: nil, kept: [:], shuffle: 0, day: "2026-12-17", today: today)
        let b = Stylist.pick(items, weather: nil, kept: [:], shuffle: 0, day: "2026-12-17", today: today)
        #expect(a[.top]?.id == b[.top]?.id)
    }

    @Test func campusDayDropsShortsAndSandals() {
        let shorts = item("Shorts", .bottom); shorts.campusOK = false
        let items = [item("Tee", .top), shorts, item("Jeans", .bottom), item("Sandals", .shoes, closed: false), item("Loafers", .shoes)]
        for s in 0..<4 {
            let o = Stylist.pick(items, weather: nil, kept: [:], shuffle: s, day: "d", today: today, code: .campus)
            #expect(o[.bottom]?.name == "Jeans" && o[.shoes]?.name == "Loafers")
        }
        #expect(Stylist.pick(items, weather: nil, kept: [:], shuffle: 0, day: "d", today: today, code: .uniform).isEmpty)
    }

    @Test func dressCodeByWeekday() {
        let raw = DressCode.set(.uniform, weekday: 1, in: DressCode.standard)  // Monday
        let monday = Calendar.current.nextDate(after: .now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
        #expect(DressCode.of(monday, in: raw) == .uniform)
        #expect(DressCode.of(monday.addingTimeInterval(86_400), in: raw) == .free)
    }

    @Test func keptRoundTrips() {
        let id = UUID()
        #expect(Kept.decode(Kept.encode([.shoes: id])) == [.shoes: id])
    }

    @Test func colorNames() {
        #expect(Tagger.colorName((0.05, 0.05, 0.05)) == "Black")
        #expect(Tagger.colorName((0.97, 0.95, 0.91)) == "Cream")
        #expect(Tagger.colorName((0.55, 0.68, 0.85)) == "Blue")
        #expect(Tagger.colorName((0.8, 0.1, 0.12)) == "Red")
        #expect(Tagger.colorName((0.15, 0.2, 0.35)) == "Navy")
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
        let o = Stylist.pick(items, weather: nil, kept: [.top: shoes.id], shuffle: 0, day: "d", today: today)
        #expect(o[.top]?.name == "A" && o[.shoes]?.name == "Loafers")
    }

    @Test func daysAgoCountsCalendarDays() {
        #expect(Date.now.daysAgo == "today")
        #expect(today.addingTimeInterval(-60).daysAgo == "yesterday")
        #expect(Calendar.current.date(byAdding: .day, value: -3, to: today)!.addingTimeInterval(82_000).daysAgo == "3 days ago")
    }
}
