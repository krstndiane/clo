import SwiftUI

// Shared by the app and the widget.

nonisolated extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    static func dm(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: TextStyle = .body) -> Font {
        .custom("DM Sans", size: size, relativeTo: style).weight(weight)
    }
}

/// One day's outfit, worked out ahead so the reminder and the widget say the same thing as Today.
nonisolated struct MorningDay: Codable, Equatable, Sendable {
    /// Local start of the day.
    var date: Date
    /// "Light top for the heat."
    var reason: String
    /// "Blue oxford, wide denim, brown loafers"
    var names: String
    /// "31°"
    var temperature: String?
    var symbol: String?
    /// Cutouts on clear, for the widget. A file name in the shared folder.
    var picture: String?
    /// Piece IDs by category name.
    var ids: [String: UUID] = [:]
    var uniform = false
    var worn = false

    /// Enough to go out in. A closet with only shoes isn't worth a reminder.
    var isOutfit: Bool { ids["Dresses"] != nil || ids["Tops"] != nil && ids["Bottoms"] != nil }
    /// The same outfit on wood, for the reminder.
    var card: String? { picture.map { $0.replacingOccurrences(of: ".png", with: ".jpg") } }
}

nonisolated extension [MorningDay] {
    /// What the widget shows and from when: each day left, then nothing, which asks to open CLO.
    func timeline(from now: Date) -> [(date: Date, day: MorningDay?)] {
        let start = Calendar.current.startOfDay(for: now)
        let left = filter { $0.date >= start }.sorted { $0.date < $1.date }
        let end = left.last.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0.date) } ?? now
        return left.map { (Swift.max($0.date, now), $0.uniform || $0.isOutfit ? $0 : nil) } + [(end, nil)]
    }
}

nonisolated enum MorningStore {
    /// The app group, or the app's own folder if signing left the group out. Then the widget has nothing to show.
    static let folder: URL = {
        let group = (Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String).flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        return (group ?? .applicationSupportDirectory).appending(path: "Morning", directoryHint: .isDirectory)
    }()
    private static var file: URL { folder.appending(path: "days.json") }

    static func load() -> [MorningDay] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([MorningDay].self, from: $0) } ?? []
    }

    /// Pictures first, then the list that names them, then whatever nothing names any more.
    static func save(_ days: [MorningDay]) throws {
        try JSONEncoder().encode(days).write(to: file, options: .atomic)
        let used = Set(days.compactMap(\.picture) + days.compactMap(\.card) + ["days.json"])
        for f in (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? [] where !used.contains(f) {
            try? FileManager.default.removeItem(at: folder.appending(path: f))
        }
    }

    static func image(_ name: String?) -> UIImage? {
        name.flatMap { UIImage(contentsOfFile: folder.appending(path: $0).path(percentEncoded: false)) }
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}
