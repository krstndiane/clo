import SwiftData
import SwiftUI
import Testing
@testable import CLO

/// Closing the Add sheet keeps the work, and Closet is told only about what really went in.
@MainActor struct DraftsTests {
    private func draft(_ category: CLO.Category?) -> Draft {
        var d = Draft(source: Data())
        d.fill(from: Tagger.Result(original: Data([1]), cutout: nil, category: category, color: "Blue", people: .clear))
        return d
    }
    private let container = {
        let c = try! ModelContainer(for: Item.self, Look.self, Plan.self, Clash.self, Wear.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        c.mainContext.autosaveEnabled = false
        return c
    }()

    @Test func addingAll() throws {
        let context = container.mainContext, work = Drafts()
        work.open(for: .shoes)
        work.list = [draft(.top), draft(nil), draft(.shoes)]
        #expect(work.add(work.list.map(\.id), to: context, store: Store()))
        #expect(work.list.count == 1 && work.isOpen, "The one without a kind stays, and so does the sheet")
        work.list[0].category = .bag
        #expect(work.add(work.list.map(\.id), to: context, store: Store()))
        #expect(work.isEmpty && !work.isOpen && work.category == nil)
        let all = Set(try context.fetch(FetchDescriptor<Item>()).map(\.id))
        #expect(work.land() && work.arrived == all && all.count == 3)
        #expect(!work.land(), "Only once")
    }

    @Test func leaving() {
        let context = container.mainContext, work = Drafts()
        work.open(for: nil)
        work.list = [draft(.top), draft(.bottom)]
        #expect(work.add([work.list[0].id], to: context, store: Store()))
        work.isOpen = false
        #expect(!work.isEmpty && work.land() && work.arrived.count == 1, "One is in, one is still waiting")

        work.open(for: .shoes)
        #expect(work.category == nil, "Photos on their way keep the kind they were picked for")
        work.remove(work.list[0].id)
        #expect(work.isEmpty && work.isOpen, "Nothing went in, so it asks for photos again")

        work.list = [draft(.top)]
        #expect(work.add([work.list[0].id], to: context, store: Store()))
        work.close()
        #expect(!work.land(), "A reminder opens Today, not Closet")
    }

    @Test func fullCloset() {
        let context = container.mainContext, work = Drafts()
        for i in 1..<Store.freeLimit { context.insert(Item(name: "\(i)", category: .top, color: "", warmth: .light, imageData: Data())) }
        work.open(for: nil)
        work.list = [draft(.top), draft(.top)]
        #expect(!work.add(work.list.map(\.id), to: context, store: Store()))
        #expect(work.list.count == 1 && work.isOpen)
    }
}
