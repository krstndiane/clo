import Foundation
import SwiftData
import Testing
import UIKit
@testable import CLO

@MainActor
struct RecapTests {
    let container = {
        let c = try! ModelContainer(for: Item.self, Look.self, Plan.self, Clash.self, Wear.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        c.mainContext.autosaveEnabled = false
        return c
    }()

    func item(_ name: String, _ c: CLO.Category, _ color: String = "") -> Item {
        let i = Item(name: name, category: c, color: color, warmth: .light, imageData: Data())
        container.mainContext.insert(i)
        return i
    }
    func wear(_ day: String, _ pieces: [Item], rained: Bool = false) -> Wear { Wear(day: day, itemIDs: pieces.map(\.id), rained: rained) }

    @Test func aMonthIsCountedByOutfitsNotDays() {
        let a = item("A", .top, "Blue"), b = item("B", .top, "Red"), x = item("X", .bottom, "Indigo"), y = item("Y", .bottom, "Black"), shoes = item("S", .shoes, "Brown"), dress = item("D", .dress, "Sage")
        let wears = [
            wear("2027-01-04", [a, x, shoes], rained: true), wear("2027-01-05", [a, x, shoes]), wear("2027-01-06", [a, y, shoes], rained: true),
            wear("2027-01-06", [b, x, shoes], rained: true), wear("2027-01-07", [b, y, shoes]), wear("2027-01-08", [dress, shoes]), wear("2027-01-09", [a, x]),
            wear("2026-12-31", [b, y]), wear("2027-02-01", [b, y]),
        ]
        let all = [a, b, x, y, shoes, dress], r = Recap("2027-01", wears: wears, items: all)
        // 6 outfits from 6 pieces isn't more, so the pieces aren't boasted about.
        #expect(r.outfits.count == 6 && r.pieces == 6 && r.headline == ["6 outfits", "in January"])
        // Two outfits on one rainy day are one day.
        #expect(r.rainyDays == 2 && r.line == "Dressed for 2 rainy days")
        // The shoes were worn more often, but clothes carry a month.
        #expect(r.carried == a.id && r.outfits[0].id == [a.id, x.id, shoes.id])
        #expect(Set(r.shown.prefix(3).flatMap { $0.pieces.map(\.id) }).count >= 5)
        #expect(Recap("2027-01", wears: wears, items: [a, b, x, y, dress]).headline == ["5 outfits", "in January"])
        #expect(Recap("2027-01", wears: Array(wears.prefix(5)), items: [a, b, x, y]).headline == ["4 outfits", "in January"])
        let c = item("C", .top)
        let more = wears + [wear("2027-01-10", [c, x, shoes]), wear("2027-01-11", [c, y, shoes])]
        #expect(Recap("2027-01", wears: more, items: all + [c]).headline == ["8 outfits", "from 7 pieces"])
    }

    @Test func samplesAndHalfOutfitsDropOut() {
        let top = item("T", .top, "Cream, black"), bottom = item("B", .bottom, "Cream"), ours = item("Ours", .bottom, "Red"), bag = item("Bag", .bag)
        ours.sample = true
        let gone = UUID()
        let wears = [wear("2027-01-02", [top, bottom, bag]), wear("2027-01-03", [top, ours]), Wear(day: "2027-01-04", itemIDs: [top.id, gone], rained: true), Wear(day: "2027-01-05", itemIDs: [top.id, bottom.id, gone], rained: false)]
        let r = Recap("2027-01", wears: wears, items: [top, bottom, ours, bag])
        #expect(r.outfits.count == 2 && r.pieces == 3 && r.rainyDays == 0 && !r.isReady && r.line == "Mostly cream")
        #expect(Recap("2027-01", wears: [], items: []).line == nil)
    }

    @Test func leavingAnOutfitOutMovesTheNumbers() {
        let tops = (0..<4).map { item("T\($0)", .top) }, b = item("B", .bottom)
        let wears = tops.enumerated().map { wear("2027-01-1\($0)", [$1, b], rained: $0 == 0) }, all = tops + [b]
        let r = Recap("2027-01", wears: wears, items: all, hidden: [[tops[0].id, b.id]])
        #expect(r.outfits.count == 3 && r.pieces == 4 && r.rainyDays == 0 && r.carried == b.id && r.isReady)
    }

    @Test func theNewsShowsForThreeDaysUntilSeen() throws {
        let tops = (0..<3).map { item("T\($0)", .top) }, b = item("B", .bottom), all = tops + [b]
        let wears = tops.enumerated().map { wear("2027-01-1\($0)", [$1, b]) } + [wear("2026-11-02", [tops[0], b])]
        func on(_ m: Int, _ d: Int) throws -> Date { try #require(Calendar.current.date(from: DateComponents(year: 2027, month: m, day: d, hour: 9))) }
        #expect(try Recap.fresh(wears: wears, items: all, seen: "", today: on(2, 1))?.month == "2027-01")
        #expect(try Recap.fresh(wears: wears, items: all, seen: "2027-01", today: on(2, 1)) == nil)
        // A clock set back doesn't bring an older one up again.
        #expect(try Recap.fresh(wears: wears, items: all, seen: "2027-03", today: on(2, 1)) == nil)
        #expect(try Recap.fresh(wears: wears, items: all, seen: "", today: on(2, 4)) == nil)
        #expect(try Recap.fresh(wears: wears, items: all, seen: "", today: on(1, 2)) == nil)
        // November had one outfit, so it isn't listed.
        #expect(try Recap.all(wears: wears, items: all, today: on(2, 5)).map(\.month) == ["2027-02", "2027-01"])
    }

    @Test(arguments: [3, 4, 5, 6]) func everyOutfitHasAPlaceInsideTheCabinet(n: Int) {
        let cells = RecapLayout.cells(n), box = RecapLayout.cabinet(n)
        #expect(cells.count == n && cells.allSatisfy { box.contains($0) })
        for (i, a) in cells.enumerated() { for b in cells.dropFirst(i + 1) { #expect(!a.insetBy(dx: 1, dy: 1).intersects(b)) } }
    }

    @Test func thePictureIsTheSizeOfAStory() throws {
        for p in Sample.pieces { _ = item(p.name, p.category, p.color) }
        let items = try container.mainContext.fetch(FetchDescriptor<Item>())
        for i in items { i.imageData = UIImage(named: Sample.pieces.first { $0.name == i.name }!.asset)!.pngData()! }
        func of(_ c: CLO.Category) -> [Item] { items.filter { $0.category == c }.sorted { $0.name < $1.name } }
        let bodies = of(.top).flatMap { t in of(.bottom).map { [t, $0] } } + of(.dress).map { [$0] }
        let outfits = (0..<20).map { i in bodies[i * 7 % bodies.count] + [of(.shoes)[i / 2 % 3]] + (i % 3 == 0 ? of(.bag) : []) + (i % 5 == 4 ? of(.jacket) : []) }
        for n in [3, 5, 7, 18] {
            let r = Recap("2027-01", wears: outfits.prefix(n).enumerated().map { wear(String(format: "2027-01-%02d", $0 + 1), $1, rained: n > 5 && $0 % 3 == 0) }, items: items)
            let picture = try #require(RecapCard.render(r, night: n != 5))
            #expect(picture.size.width * picture.scale == 1080 && picture.size.height * picture.scale == 1920)
            if let folder = ProcessInfo.processInfo.environment["RECAP_PICTURES"] { try picture.pngData()?.write(to: URL(filePath: "\(folder)/ios-\(n).png")) }
        }
    }
}
