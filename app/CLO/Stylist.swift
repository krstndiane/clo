import Foundation

/// Picks one top, bottom and shoes. Same day + same shuffle count = same outfit, so Today is stable across launches.
enum Stylist {
    static func score(_ item: Item, weather: Weather?, today: Date) -> Double {
        var s = 0.0
        if let w = weather {
            if w.isHot {
                s += [.light: 2, .medium: 0.5, .warm: -2][item.warmth]!
            } else if w.isCool {
                s += [.light: -1, .medium: 0.5, .warm: 1.5][item.warmth]!
            }
            if w.rainText != nil, item.category == .shoes { s += item.closed ? 2 : -3 }
        }
        // Rotate: rest what was just worn, nudge what was skipped. Today's own wear doesn't count.
        if let last = item.lastWorn, last < today {
            let days = today.timeIntervalSince(last) / 86_400
            if days < 3 { s -= (3 - days) * 0.8 } else if days > 14 { s += 0.5 }
        }
        return s
    }

    /// Best first. Items far below the best are dropped so Shuffle never offers a wool layer in 33°.
    static func ranked(_ items: [Item], _ category: Category, weather: Weather?, day: String, today: Date) -> [Item] {
        let scored = items.filter { $0.category == category }.map { item in
            (item, score(item, weather: weather, today: today) + jitter(day, item.id))
        }.sorted { $0.1 > $1.1 }
        guard let best = scored.first?.1 else { return [] }
        return scored.filter { $0.1 >= best - 3 }.map(\.0)
    }

    /// Pieces the day's dress code lets you wear.
    static func allowed(_ items: [Item], code: DressCode) -> [Item] {
        code == .campus ? items.filter { $0.campusOK && ($0.category != .shoes || $0.closed) } : items
    }

    static func pick(_ items: [Item], weather: Weather?, kept: [Category: UUID], shuffle: Int,
                     day: String, today: Date, code: DressCode = .free) -> [Category: Item] {
        if code == .uniform { return [:] }
        let items = allowed(items, code: code)
        var out: [Category: Item] = [:]
        var period = Int.max
        for c in Category.allCases {
            if let id = kept[c], let k = items.first(where: { $0.id == id && $0.category == c }) {
                out[c] = k
                continue
            }
            let r = ranked(items, c, weather: weather, day: day, today: today)
            guard !r.isEmpty else { continue }
            // Offset each category differently so one Shuffle changes several pieces.
            out[c] = r[(shuffle + shuffle / period) % r.count]
            period = period == .max ? r.count : period * r.count
        }
        return out
    }

    static func reason(_ outfit: [Category: Item], weather: Weather?, today: Date, code: DressCode = .free) -> String {
        if code == .campus, weather?.rainText == nil { return "Campus rules today. Closed shoes, campus-OK pieces." }
        if let w = weather {
            if let rain = w.rainText {
                return outfit[.shoes]?.closed == true ? "\(rain). Closed shoes may help." : "\(rain). Bring an umbrella."
            }
            if w.isHot {
                return outfit[.top]?.warmth == .light ? "Light top for the heat." : "Hot today. A light top would help."
            }
            if w.isCool, outfit[.top]?.warmth == .warm { return "Cooler today. A warm layer helps." }
        }
        if let rested = outfit.values.first(where: { ($0.lastWorn.map { today.timeIntervalSince($0) > 14 * 86_400 }) ?? false }) {
            return "You haven't worn the \(rested.name.lowercasedFirst) in a while."
        }
        return "Here is an idea for today."
    }

    /// Small per-day tiebreak so the base outfit changes day to day.
    static func jitter(_ day: String, _ id: UUID) -> Double {
        var rng = SplitMix(seed: fnv1a(day + id.uuidString))
        return rng.next(in: 0...0.9)
    }

    /// Stable across launches, unlike `hashValue`.
    static func fnv1a(_ s: String) -> UInt64 {
        s.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func nextUInt() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(nextUInt() >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
}
