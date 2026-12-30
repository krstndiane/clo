import CryptoKit
import ImageIO
import SwiftData
import UIKit

/// The closet as the server keeps it. Android reads and writes the same thing, so a change here needs a new `format`.
nonisolated struct SavedCloset: Codable, Equatable {
    static let format = 1

    /// Lowercase. Swift would write capitals, and Android compares ids as text.
    struct ID: Codable, Hashable, Comparable {
        let uuid: UUID
        init(_ uuid: UUID) { self.uuid = uuid }
        init(from decoder: Decoder) throws { uuid = try decoder.singleValueContainer().decode(UUID.self) }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(uuid.uuidString.lowercased())
        }
        static func < (a: ID, b: ID) -> Bool { a.uuid.uuidString < b.uuid.uuidString }
    }

    struct Piece: Codable, Equatable {
        let id: ID
        let name, category, color, warmth: String
        let closed, campusOK: Bool
        /// Milliseconds since 1970, like every time here.
        let added: Int
        let lastWorn: Int?
        let wornCount: Int
        /// One of these: the person's own photo, or the name of one of CLO's pieces.
        let photo, sample: String?
    }
    struct Outfit: Codable, Equatable { let id: ID; let items: [ID]; let saved: Int }
    struct Day: Codable, Equatable { let day: String; let items: [ID] }
    struct Worn: Codable, Equatable { let day: String; let items: [ID]; let rained: Bool }

    let items: [Piece]
    let looks: [Outfit]
    let plans: [Day]
    let clashes: [[ID]]
    let wears: [Worn]

    var photos: [String] { Array(Set(items.compactMap(\.photo))) }

    var isEmpty: Bool { items.isEmpty && looks.isEmpty && plans.isEmpty && clashes.isEmpty && wears.isEmpty }

    func digest() throws -> String { SHA256.hash(data: try encoded()).map { String(format: "%02x", $0) }.joined() }

    /// The same closet always gives the same bytes, so an unchanged one isn't sent again.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }
}

nonisolated private extension Date {
    var milliseconds: Int { Int((timeIntervalSince1970 * 1000).rounded()) }
    init(milliseconds: Int) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
}

@MainActor
extension SavedCloset {
    struct Unreadable: Error {}

    /// Every piece needs its `photoName` by now.
    init(from context: ModelContext) throws {
        items = try context.fetch(FetchDescriptor<Item>()).map {
            let isSample = $0.photoName.map(Sample.assets.contains) ?? false
            return Piece(id: ID($0.id), name: $0.name, category: $0.categoryRaw, color: $0.color, warmth: $0.warmthRaw, closed: $0.closed,
                         campusOK: $0.campusOK, added: $0.added.milliseconds, lastWorn: $0.lastWorn?.milliseconds, wornCount: $0.wornCount,
                         photo: isSample ? nil : $0.photoName, sample: isSample ? $0.photoName : nil)
        }.sorted { $0.id < $1.id }
        looks = try context.fetch(FetchDescriptor<Look>()).map { Outfit(id: ID($0.id), items: $0.itemIDs.map(ID.init), saved: $0.saved.milliseconds) }
            .sorted { $0.id < $1.id }
        plans = try context.fetch(FetchDescriptor<Plan>()).map { Day(day: Plan.key($0.day), items: $0.itemIDs.map(ID.init)) }.sorted { $0.day < $1.day }
        clashes = Set(try context.fetch(FetchDescriptor<Clash>()).map { [ID($0.first), ID($0.second)] }).sorted { $0.lexicographicallyPrecedes($1) }
        // The order within a day is the order they were worn.
        wears = try context.fetch(FetchDescriptor<Wear>()).map { Worn(day: $0.day, items: $0.itemIDs.map(ID.init), rained: $0.rained) }
            .enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element)
    }

    /// Swaps the phone's closet for this one, all of it or none of it.
    func replaceCloset(in context: ModelContext, photos: [String: Data]) throws {
        // Everything is checked and built before the old closet is touched.
        let pieces = try items.map { p in
            let sample = try p.sample.map { asset in
                guard Sample.assets.contains(asset), let png = UIImage(named: asset)?.pngData() else { throw Unreadable() }
                return png
            }
            guard let category = Category(rawValue: p.category), let warmth = Warmth(rawValue: p.warmth),
                  let image = sample ?? p.photo.flatMap({ photos[$0] }) else { throw Unreadable() }
            let item = Item(name: p.name, category: category, color: p.color, warmth: warmth, closed: p.closed, imageData: image)
            item.id = p.id.uuid
            item.campusOK = p.campusOK
            item.added = Date(milliseconds: p.added)
            item.lastWorn = p.lastWorn.map(Date.init(milliseconds:))
            item.wornCount = p.wornCount
            item.sample = sample != nil
            item.photoName = p.sample ?? p.photo
            return item
        }
        let days = try plans.map { p in
            guard let day = Plan.date(p.day) else { throw Unreadable() }
            return Plan(day: day, itemIDs: p.items.map(\.uuid))
        }
        guard clashes.allSatisfy({ $0.count == 2 }) else { throw Unreadable() }

        try context.save()
        do {
            // One by one: a batch delete saves on its own, before the new closet is in.
            try context.fetch(FetchDescriptor<Item>()).forEach(context.delete)
            try context.fetch(FetchDescriptor<Look>()).forEach(context.delete)
            try context.fetch(FetchDescriptor<Plan>()).forEach(context.delete)
            try context.fetch(FetchDescriptor<Clash>()).forEach(context.delete)
            try context.fetch(FetchDescriptor<Wear>()).forEach(context.delete)
            pieces.forEach(context.insert)
            days.forEach(context.insert)
            for l in looks {
                let look = Look(itemIDs: l.items.map(\.uuid))
                look.id = l.id.uuid
                look.saved = Date(milliseconds: l.saved)
                context.insert(look)
            }
            for c in clashes { context.insert(Clash(Pair(c[0].uuid, c[1].uuid))) }
            for w in wears { context.insert(Wear(day: w.day, itemIDs: w.items.map(\.uuid), rained: w.rained)) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

/// The smaller copy that goes to the account.
nonisolated enum BackupPhoto {
    static let limit = 1_000_000

    /// PNG, because cutouts are see-through. One that is small enough stays as it is, so a restored photo keeps its name.
    @concurrent static func make(from data: Data, side: Int = 800) async -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = size[kCGImagePropertyPixelWidth] as? Int, let height = size[kCGImagePropertyPixelHeight] as? Int else { return nil }
        if max(width, height) <= side, data.count <= limit, CGImageSourceGetType(source) as String? == "public.png" { return data }
        for side in [side, 640, 480, 320] {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceThumbnailMaxPixelSize: side] as [CFString: Any]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let png = UIImage(cgImage: image).pngData() else { return nil }
            if png.count <= limit { return png }
        }
        return nil
    }
}
