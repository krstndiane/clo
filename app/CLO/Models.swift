import Foundation
import SwiftData
import UIKit

/// In the order an outfit is read out. Raw values are stored, so never rename them.
nonisolated enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
    case top = "Tops", bottom = "Bottoms", dress = "Dresses", jacket = "Jackets", shoes = "Shoes", bag = "Bags"
    var id: Self { self }
    /// What a first outfit needs.
    static let core: [Category] = [.top, .bottom, .shoes]
    /// Go with an outfit but never make one.
    static let extras: [Category] = [.jacket, .bag]

    var singular: String {
        switch self {
        case .top: "Top"; case .bottom: "Bottom"; case .dress: "Dress"
        case .jacket: "Jacket"; case .shoes: "Shoes"; case .bag: "Bag"
        }
    }
    /// "Add a top", "Add shoes".
    var addPhrase: String { self == .shoes ? "shoes" : "a \(singular.lowercased())" }
    /// On a hanger, not on a shelf.
    var hangs: Bool { self != .shoes && self != .bag }
    /// A new piece's warmth until the person says. Most tops here are for the heat.
    var usualWarmth: Warmth {
        switch self { case .top, .dress: .light; case .jacket: .warm; default: .medium }
    }
    /// What can't be worn with this: a dress replaces a top and a bottom.
    var replaces: [Category] {
        switch self { case .dress: [.top, .bottom]; case .top, .bottom: [.dress]; default: [] }
    }
}

nonisolated enum Warmth: String, Codable, CaseIterable, Identifiable, Sendable, Comparable {
    case light = "Light", medium = "Medium", warm = "Warm layer"
    var id: Self { self }
    static func < (a: Self, b: Self) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
}

@Model
final class Item {
    var id = UUID()
    var name = ""
    var categoryRaw = Category.top.rawValue
    var color = ""
    var warmthRaw = Warmth.medium.rawValue
    /// Shoes only: closed shoes are the rain-safe pick.
    var closed = true
    @Attribute(.externalStorage) var imageData = Data()
    var added = Date.now
    var lastWorn: Date?
    var wornCount = 0
    /// False for pieces campus rules don't allow (shorts, slippers, sleeveless).
    var campusOK = true
    /// What the account calls this picture: a photo's name, or one of CLO's pieces. Nil until the first backup.
    var photoName: String?
    /// CLO's own piece, not the person's. Never counts in a recap.
    var sample = false

    init(name: String, category: Category, color: String, warmth: Warmth, closed: Bool = true, imageData: Data) {
        self.name = name
        self.categoryRaw = category.rawValue
        self.color = color
        self.warmthRaw = warmth.rawValue
        self.closed = closed
        self.imageData = imageData
    }

    var category: Category {
        get { Category(rawValue: categoryRaw) ?? .top }
        set { categoryRaw = newValue.rawValue }
    }
    var warmth: Warmth {
        get { Warmth(rawValue: warmthRaw) ?? .medium }
        set { warmthRaw = newValue.rawValue }
    }
}

@Model
final class Look {
    var id = UUID()
    /// IDs, not relationships: a deleted piece just drops out of the look.
    var itemIDs: [UUID] = []
    var saved = Date.now

    init(itemIDs: [UUID]) { self.itemIDs = itemIDs }

    func pieces(from items: [Item]) -> [Item] {
        itemIDs.compactMap { id in items.first { $0.id == id } }
            .sorted { Category.allCases.firstIndex(of: $0.category)! < Category.allCases.firstIndex(of: $1.category)! }
    }
}

/// An outfit planned for a future day.
@Model
final class Plan {
    var day = Date.now
    var itemIDs: [UUID] = []

    init(day: Date, itemIDs: [UUID]) {
        self.day = Calendar.current.startOfDay(for: day)
        self.itemIDs = itemIDs
    }

    func pieces(from items: [Item]) -> [Item] {
        itemIDs.compactMap { id in items.first { $0.id == id } }
    }

    /// The day where the person is. The plain ISO style is UTC, which is still yesterday in Manila until 8 AM.
    nonisolated private static var dayStyle: Date.ISO8601FormatStyle { Date.ISO8601FormatStyle(timeZone: .current).year().month().day() }
    nonisolated static func key(_ d: Date) -> String { d.formatted(dayStyle) }
    nonisolated static func date(_ key: String) -> Date? { try? Date(key, strategy: dayStyle).startOfDay }
}

/// An outfit worn on a day. The recap is built from these: a piece only knows its last day and its count.
@Model
final class Wear {
    /// "2027-01-05" where the person was. A stored moment would move to another day, or month, in another time zone.
    var day = ""
    /// IDs, not relationships: a deleted piece drops out, the day stays.
    var itemIDs: [UUID] = []
    var rained = false

    init(day: String, itemIDs: [UUID], rained: Bool) { (self.day, self.itemIDs, self.rained) = (day, itemIDs, rained) }

    func isFor(_ ids: Set<UUID>, on key: String) -> Bool { day == key && Set(itemIDs) == ids }

    /// The middle of a day, for a piece put on some time that day.
    static func noon(_ day: Date) -> Date { Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day }

    /// Takes an entry back, however old. A piece goes back to the day before that it was worn, if the diary knows one.
    static func remove(_ wear: Wear, in context: ModelContext) {
        let others = ((try? context.fetch(FetchDescriptor<Wear>())) ?? []).filter { $0 !== wear }
        for item in (try? context.fetch(FetchDescriptor<Item>())) ?? [] where wear.itemIDs.contains(item.id) {
            item.wornCount = max(0, item.wornCount - 1)
            if item.wornCount == 0 { item.lastWorn = nil }
            // Worn again since: that stays the last time.
            guard let last = item.lastWorn, Plan.key(last) <= wear.day else { continue }
            if let day = others.filter({ $0.itemIDs.contains(item.id) }).map(\.day).max().flatMap(Plan.date) { item.lastWorn = noon(day) }
        }
        context.delete(wear)
        try? context.save()
    }

    /// Counts the pieces as worn and writes the diary, once per outfit per day.
    /// - Returns: takes back exactly this, whatever was logged since. Nil when there was nothing to log.
    /// - Parameter shown: what the outfit was, if some of it may have been deleted since.
    static func log(_ pieces: [Item], shown: [UUID]? = nil, rained: Bool, at now: Date = .now, in context: ModelContext) -> (() -> Void)? {
        let day = Plan.key(now), ids = shown ?? pieces.map(\.id)
        let known = (try? context.fetch(FetchDescriptor<Wear>())) ?? []
        guard !pieces.isEmpty, !known.contains(where: { $0.isFor(Set(ids), on: day) }) else { return nil }
        let before = pieces.map { ($0, $0.lastWorn) }
        for item in pieces {
            item.lastWorn = max(item.lastWorn ?? now, now)
            item.wornCount += 1
        }
        let wear = Wear(day: day, itemIDs: ids, rained: rained)
        context.insert(wear)
        // SwiftData saves by itself, but seconds later. A lost day can't be rebuilt.
        try? context.save()
        return {
            for (item, last) in before {
                if item.lastWorn == now { item.lastWorn = last }
                item.wornCount -= 1
            }
            context.delete(wear)
            try? context.save()
        }
    }
}

/// Two pieces the person doesn't want suggested together.
@Model
final class Clash {
    /// Sorted, so a pair is the same either way round.
    var first = UUID()
    var second = UUID()
    var added = Date.now

    init(_ pair: Pair) { (first, second) = (pair.a, pair.b) }
    var pair: Pair { Pair(first, second) }
}

nonisolated struct Pair: Hashable, Sendable {
    let a: UUID, b: UUID
    init(_ x: UUID, _ y: UUID) { (a, b) = x.uuidString < y.uuidString ? (x, y) : (y, x) }
    func has(_ id: UUID) -> Bool { a == id || b == id }
    func other(than id: UUID) -> UUID { a == id ? b : a }

    static func all(in ids: [UUID]) -> [Pair] {
        ids.enumerated().flatMap { i, a in ids.dropFirst(i + 1).map { Pair(a, $0) } }
    }
}

nonisolated extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
}

/// Campus dress code for each weekday, stored as 7 letters starting Sunday: F free, C campus rules, U uniform.
nonisolated enum DressCode: String, CaseIterable, Identifiable, Sendable {
    case free = "F", campus = "C", uniform = "U"
    var id: Self { self }
    var title: String {
        switch self { case .free: "Wear anything"; case .campus: "Campus rules"; case .uniform: "Uniform" }
    }
    var short: String {
        switch self { case .free: "Free"; case .campus: "Campus"; case .uniform: "Uniform" }
    }
    var detail: String {
        switch self {
        case .free: "No dress code that day."
        case .campus: "Closed shoes, and only pieces marked OK for campus."
        case .uniform: "No outfit to pick. CLO stays quiet."
        }
    }

    static let key = "dressCode"
    static let standard = "FFFFFFF"

    static func of(_ date: Date, in raw: String) -> DressCode {
        let i = Calendar.current.component(.weekday, from: date) - 1
        let chars = Array(raw.count == 7 ? raw : standard)
        return DressCode(rawValue: String(chars[i])) ?? .free
    }

    static func set(_ code: DressCode, weekday i: Int, in raw: String) -> String {
        var chars = Array(raw.count == 7 ? raw : standard)
        chars[i] = Character(code.rawValue)
        return String(chars)
    }
}

/// What the person settled for today. Everything else is CLO's suggestion.
/// The only place that decides what can be worn together, so a dress never sits beside a top.
nonisolated struct Choice: Equatable, RawRepresentable, Sendable {
    static let key = "today.choice"

    /// Held through Shuffle.
    private(set) var kept: [Category: UUID] = [:]
    /// Showing now, let go by Shuffle.
    private(set) var picks: [Category: UUID] = [:]
    /// "No jacket", "No bag". Only when the person said so.
    private(set) var without: Set<Category> = []

    init() {}

    /// Starts a day from a plan, a look or a promised outfit.
    init(keeping ids: [Category: UUID]) { for c in Category.allCases { if let id = ids[c] { keep(c, id) } } }
    init(showing ids: [Category: UUID]) { show(ids) }
    /// Exactly these pieces, all kept: a plan or a saved look has no jacket because the person chose none.
    @MainActor init(wearing pieces: [Item]) {
        for p in pieces.reversed() { keep(p.category, p.id) }
        without = Set(Category.extras.filter { kept[$0] == nil })
    }

    var fixed: [Category: UUID] { picks.merging(kept) { _, k in k } }

    /// Shows a piece. A kept row stays kept, now holding the new piece.
    mutating func pick(_ c: Category, _ id: UUID) {
        makeRoom(for: c)
        if kept[c] != nil || Category.extras.contains(c) { kept[c] = id } else { picks[c] = id }
    }

    mutating func keep(_ c: Category, _ id: UUID) {
        makeRoom(for: c)
        picks[c] = nil
        kept[c] = id
    }

    /// Lets go without changing what shows.
    mutating func release(_ c: Category) {
        if let id = kept.removeValue(forKey: c) { picks[c] = id }
    }

    mutating func leaveOut(_ c: Category) {
        kept[c] = nil
        picks[c] = nil
        without.insert(c)
    }

    /// Forgets one row so CLO suggests it again. The other picked rows stay as they are.
    mutating func drop(_ c: Category, orPicked: [Category]) {
        kept[c] = nil
        for o in orPicked { picks[o] = nil }
    }

    /// Holds exactly this outfit. Rows that are kept stay kept.
    mutating func show(_ ids: [Category: UUID]) {
        let held = Set(kept.keys)
        kept = ids.filter { held.contains($0.key) }
        picks = ids.filter { !held.contains($0.key) }
    }

    /// Undo: this outfit, and what had been left out with it.
    mutating func restore(_ ids: [Category: UUID], without: Set<Category>) {
        show(ids)
        self.without = without
    }

    mutating func shuffle() { picks = [:] }

    /// Drops pieces that were deleted, moved to another category or aren't allowed today.
    func only(_ allowed: [Category: Set<UUID>]) -> Choice {
        var c = self
        c.kept = kept.filter { allowed[$0.key]?.contains($0.value) ?? false }
        c.picks = picks.filter { allowed[$0.key]?.contains($0.value) ?? false }
        return c
    }

    private mutating func makeRoom(for c: Category) {
        for other in c.replaces { kept[other] = nil; picks[other] = nil }
        without.remove(c)
    }

    // Stored as "Tops=<uuid>,Shoes=<uuid>|Bottoms=<uuid>|Bags": kept, picks, without.
    init?(rawValue: String) {
        let parts = rawValue.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        func read(_ s: Substring) -> [Category: UUID] {
            s.split(separator: ",").reduce(into: [:]) { out, pair in
                let kv = pair.split(separator: "=")
                if kv.count == 2, let c = Category(rawValue: String(kv[0])), let id = UUID(uuidString: String(kv[1])) { out[c] = id }
            }
        }
        kept = read(parts[0])
        picks = read(parts[1])
        without = Set(parts[2].split(separator: ",").compactMap { Category(rawValue: String($0)) })
    }

    var rawValue: String {
        func write(_ d: [Category: UUID]) -> String {
            Category.allCases.compactMap { c in d[c].map { "\(c.rawValue)=\($0.uuidString)" } }.joined(separator: ",")
        }
        return [write(kept), write(picks), Category.allCases.filter(without.contains).map(\.rawValue).joined(separator: ",")].joined(separator: "|")
    }
}

enum Sample {
    // AI-generated. The first nine are the website's pieces, and the starter set in onboarding.
    static let pieces: [(asset: String, name: String, category: Category, color: String, warmth: Warmth)] = [
        ("sample-oxford", "Blue oxford", .top, "Blue", .light),
        ("sample-knit", "Striped knit", .top, "Cream, black", .medium),
        ("sample-red", "Red cardigan", .top, "Red", .warm),
        ("sample-jeans", "Wide denim", .bottom, "Indigo", .medium),
        ("sample-trousers", "Cream trousers", .bottom, "Cream", .light),
        ("sample-skirt", "Black skirt", .bottom, "Black", .light),
        ("sample-loafers", "Brown loafers", .shoes, "Brown", .medium),
        ("sample-sneakers", "Cream sneakers", .shoes, "Cream", .light),
        ("sample-maryjanes", "Black Mary Janes", .shoes, "Black", .light),
        ("sample-dress", "Sage dress", .dress, "Sage", .light),
        ("sample-hoodie", "Grey hoodie", .jacket, "Grey", .warm),
        ("sample-tote", "Canvas tote", .bag, "Cream", .light),
    ]

    static let assets = Set(pieces.map(\.asset))
    static var starter: ArraySlice<(asset: String, name: String, category: Category, color: String, warmth: Warmth)> { pieces.prefix(9) }

    /// Skips the ones already there. Returns how many were added.
    @discardableResult
    static func load(into context: ModelContext) -> Int {
        let have = Set(((try? context.fetch(FetchDescriptor<Item>())) ?? []).map(\.imageData))
        var added = 0
        for p in pieces {
            guard let data = UIImage(named: p.asset)?.pngData(), !have.contains(data) else { continue }
            let item = Item(name: p.name, category: p.category, color: p.color, warmth: p.warmth, imageData: data)
            item.sample = true
            context.insert(item)
            added += 1
        }
        return added
    }

    private static let art = Dictionary(pieces.compactMap { p in UIImage(named: p.asset)?.pngData().map { ($0, p.asset) } }) { a, _ in a }
    /// Which of CLO's pieces this is, going by the picture.
    static func asset(of item: Item) -> String? { item.sample ? art[item.imageData] : nil }

    /// For closets from before `sample` existed. Goes by the picture: a name can be changed, or be the same as one of the person's own.
    static func mark(in context: ModelContext) throws {
        let art = Set(pieces.compactMap { UIImage(named: $0.asset)?.pngData() })
        for item in try context.fetch(FetchDescriptor<Item>()) where art.contains(item.imageData) { item.sample = true }
        try context.save()
    }
}
