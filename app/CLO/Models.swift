import Foundation
import SwiftData
import UIKit

enum Category: String, Codable, CaseIterable, Identifiable {
    case top = "Tops", bottom = "Bottoms", shoes = "Shoes"
    var id: Self { self }
    var singular: String {
        switch self { case .top: "Top"; case .bottom: "Bottom"; case .shoes: "Shoes" }
    }
    /// "Add a top", "Add shoes".
    var addPhrase: String { self == .shoes ? "shoes" : "a \(singular.lowercased())" }
}

enum Warmth: String, Codable, CaseIterable, Identifiable {
    case light = "Light", medium = "Medium", warm = "Warm layer"
    var id: Self { self }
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
    /// Photo is in the account backup.
    var uploaded = false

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

    nonisolated static func key(_ d: Date) -> String { d.formatted(.iso8601.year().month().day()) }
    nonisolated static func date(_ key: String) -> Date? { try? Date(key + "T12:00:00Z", strategy: .iso8601).startOfDay }
}

nonisolated extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
}

/// Campus dress code for each weekday, stored as 7 letters starting Sunday: F free, C campus rules, U uniform.
enum DressCode: String, CaseIterable, Identifiable {
    case free = "F", campus = "C", uniform = "U"
    var id: Self { self }
    var title: String {
        switch self { case .free: "Free dress"; case .campus: "Campus rules"; case .uniform: "Uniform" }
    }
    var short: String {
        switch self { case .free: "Free"; case .campus: "Campus"; case .uniform: "Uniform" }
    }
    var detail: String {
        switch self {
        case .free: "Anything from your closet."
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

/// Pieces kept on Today, persisted in AppStorage as "Tops=<uuid>,Shoes=<uuid>".
enum Kept {
    static let key = "today.kept"
    static func decode(_ raw: String) -> [Category: UUID] {
        var out: [Category: UUID] = [:]
        for pair in raw.split(separator: ",") {
            let kv = pair.split(separator: "=")
            if kv.count == 2, let c = Category(rawValue: String(kv[0])), let id = UUID(uuidString: String(kv[1])) { out[c] = id }
        }
        return out
    }
    static func encode(_ kept: [Category: UUID]) -> String {
        Category.allCases.compactMap { c in kept[c].map { "\(c.rawValue)=\($0.uuidString)" } }.joined(separator: ",")
    }
}

enum Sample {
    // Cutouts from team mockups; rights unconfirmed. Local testing only, replace before any release.
    static let pieces: [(asset: String, name: String, category: Category, color: String, warmth: Warmth)] = [
        ("sample-oxford", "Blue oxford", .top, "Blue", .light),
        ("sample-knit", "Striped knit", .top, "Cream, black", .warm),
        ("sample-cardigan", "Black cardigan", .top, "Black", .warm),
        ("sample-red", "Red cardigan", .top, "Red", .warm),
        ("sample-jeans", "Wide denim", .bottom, "Indigo", .medium),
        ("sample-trousers", "Cream trousers", .bottom, "Cream", .light),
        ("sample-cargo", "Cargo pants", .bottom, "Charcoal", .medium),
        ("sample-loafers", "Brown loafers", .shoes, "Brown", .medium),
        ("sample-sneakers", "Cream sneakers", .shoes, "Cream", .light),
    ]

    static func load(into context: ModelContext) {
        for p in pieces {
            guard let data = UIImage(named: p.asset)?.pngData() else { continue }
            context.insert(Item(name: p.name, category: p.category, color: p.color, warmth: p.warmth, imageData: data))
        }
    }

    /// Sample items store a copy of the image; swap in the current asset when the art changes.
    static func refreshImages(in context: ModelContext) {
        guard let items = try? context.fetch(FetchDescriptor<Item>()) else { return }
        for item in items {
            if let p = pieces.first(where: { $0.name == item.name && $0.category == item.category }),
               let data = UIImage(named: p.asset)?.pngData() {
                item.imageData = data
            }
        }
    }
}
