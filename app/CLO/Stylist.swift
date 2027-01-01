import Foundation

/// What the stylist needs to know about a piece. Copied once per pass: reading the database in the scoring loop is slow.
nonisolated struct Piece: Sendable {
    let id: UUID
    let category: Category
    let warmth: Warmth
    let closed: Bool
    let tones: [Tone]
    var lastWorn: Date?

    func worn(on day: Date) -> Piece {
        var p = self
        p.lastWorn = day
        return p
    }
}

/// Pairs the person has an opinion on.
nonisolated struct Taste: Sendable {
    var blocked: Set<Pair> = []
    /// Worn together in a saved look.
    var liked: Set<Pair> = []
}

/// Picks an outfit: a top and bottom or a dress, with shoes, and maybe a jacket and a bag.
/// Same day + same shuffle count = same outfit, so Today is stable across launches.
enum Stylist {
    typealias Outfit = [Category: UUID]

    nonisolated struct Result: Sendable {
        /// Best first, each unlike the ones just before it. Shuffle walks down.
        var outfits: [Outfit]
        /// Every outfit left has a pair the person blocked.
        var onlyBlocked = false
    }

    // MARK: One piece

    nonisolated static func score(_ item: Piece, weather: Weather?, today: Date) -> Double {
        var s = 0.0
        if let w = weather, item.category != .bag {
            if w.isHot {
                s += [.light: 2.5, .medium: 0.5, .warm: -2][item.warmth]!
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

    /// Best first. Pieces far below the best are dropped so Shuffle never offers a wool layer in 33°.
    nonisolated private static func ranked(_ pieces: [Piece], _ category: Category, weather: Weather?, day: String, today: Date, all: Bool) -> [(Piece, Double)] {
        let scored = pieces.filter { $0.category == category }
            .map { ($0, score($0, weather: weather, today: today) + jitter(day, $0.id)) }
            .sorted { $0.1 > $1.1 }
        guard let best = scored.first?.1 else { return [] }
        return all ? scored : scored.filter { $0.1 >= best - 3 }
    }

    // MARK: Whole outfits

    /// - Parameter wide: looks past the front of each rack, for when skipped pairs rule everything else out.
    nonisolated static func suggest(_ pieces: [Piece], weather: Weather?, choice: Choice = Choice(), day: String, today: Date,
                                    taste: Taste = Taste(), wide: Bool = false, most: Int = 40) -> Result {
        let fixed = choice.fixed
        func row(_ c: Category) -> [(Piece, Double)] {
            if let id = fixed[c], let p = pieces.first(where: { $0.id == id && $0.category == c }) { return [(p, 0)] }
            // 8 tops, 8 bottoms and 8 shoes is 512 outfits. 20 of each is 8,000, only when needed.
            let r = ranked(pieces, c, weather: weather, day: day, today: today, all: wide)
            guard wide else { return Array(r.prefix(8)) }
            // Least skipped first, or 20 skipped tops could hide the one that works.
            return Array(r.map { o in (o, taste.blocked.count { $0.has(o.0.id) }) }.sorted { $0.1 < $1.1 }.map(\.0).prefix(20))
        }
        let tops = row(.top), bottoms = row(.bottom), dresses = row(.dress), shoes = row(.shoes)

        struct Base { var pieces: [Piece]; var score: Double; var ids: [UUID] }
        var clothes: [Base] = []
        func add(_ p: [(Piece, Double)], _ score: Double) { clothes.append(Base(pieces: p.map(\.0), score: score, ids: p.map(\.0.id))) }
        let wantsDress = fixed[.dress] != nil, wantsSeparates = fixed[.top] != nil || fixed[.bottom] != nil
        if !wantsDress {
            for t in tops { for b in bottoms { add([t, b], t.1 + b.1 + sit(t.0, b.0, taste)) } }
        }
        // A dress does the work of two pieces, so it counts twice.
        if !wantsSeparates {
            for d in dresses { add([d], d.1 * 2 + 0.25) }
        }
        // Half an outfit is better than none while the closet is filling up.
        if clothes.isEmpty { for p in tops + bottoms { add([p], p.1) } }

        var all: [Base] = []
        if clothes.isEmpty || shoes.isEmpty {
            all = clothes + shoes.map { Base(pieces: [$0.0], score: $0.1, ids: [$0.0.id]) }
        } else {
            for c in clothes {
                for s in shoes {
                    // Shoes matter less than the clothes to each other.
                    let match = c.pieces.reduce(0) { $0 + sit($1, s.0, taste) } / Double(c.pieces.count) * 0.6
                    all.append(Base(pieces: c.pieces + [s.0], score: c.score + s.1 + match, ids: c.ids + [s.0.id]))
                }
            }
        }
        guard !all.isEmpty else { return Result(outfits: []) }

        var onlyBlocked = false
        if !taste.blocked.isEmpty {
            // A jacket or bag the person chose counts too.
            let chosen = Category.extras.compactMap { fixed[$0] }
            let fine = all.filter { !Pair.all(in: $0.ids + chosen).contains(where: taste.blocked.contains) }
            if fine.isEmpty {
                if !wide { return suggest(pieces, weather: weather, choice: choice, day: day, today: today, taste: taste, wide: true, most: most) }
                onlyBlocked = true
            } else {
                all = fine
            }
        }

        // Each next outfit gives up a little score to look different from the last three.
        all.sort { $0.score > $1.score }
        var left = Array(all.prefix(600)), order: [Base] = []
        while order.count < most, !left.isEmpty {
            let recent = order.suffix(3).map(\.ids)
            var best = 0, bestScore = -Double.infinity
            for (i, o) in left.enumerated() {
                let repeats = recent.reduce(0) { n, ids in n + ids.count { fixed.values.contains($0) ? false : o.ids.contains($0) } }
                let s = o.score - Double(repeats) * 1.2
                if s > bestScore { (best, bestScore) = (i, s) }
            }
            order.append(left.remove(at: best))
        }
        let extras = Category.extras.map { ($0, row($0)) }
        return Result(outfits: order.map { base in
            var worn = base.pieces
            for (c, options) in extras {
                if let e = extra(c, options, with: worn, weather: weather, choice: choice, taste: taste) { worn.append(e) }
            }
            return Dictionary(worn.map { ($0.category, $0.id) }, uniquingKeysWith: { a, _ in a })
        }, onlyBlocked: onlyBlocked)
    }

    /// A bag whenever there is one. A jacket only when it's cool, or when the person asks.
    nonisolated private static func extra(_ c: Category, _ options: [(Piece, Double)], with worn: [Piece], weather: Weather?, choice: Choice, taste: Taste) -> Piece? {
        if choice.without.contains(c) { return nil }
        if choice.fixed[c] != nil { return options.first?.0 }
        if c == .jacket, weather?.isCool != true { return nil }
        return options.filter { o in !worn.contains { taste.blocked.contains(Pair($0.id, o.0.id)) } }
            .map { o in (o.0, o.1 + worn.reduce(0) { $0 + sit($1, o.0, taste) } / Double(max(1, worn.count))) }
            .max { $0.1 < $1.1 }?.0
    }

    /// How two pieces sit together: their colours, plus a nudge if they share a saved look.
    nonisolated private static func sit(_ a: Piece, _ b: Piece, _ taste: Taste) -> Double {
        Tone.match(a.tones, b.tones) + (taste.liked.contains(Pair(a.id, b.id)) ? 0.4 : 0)
    }

    // MARK: From the closet

    /// Pieces the day's dress code lets you wear.
    static func allowed(_ items: [Item], code: DressCode) -> [Item] {
        code == .campus ? items.filter { $0.campusOK && ($0.category != .shoes || $0.closed) } : items
    }

    static func pick(_ items: [Item], weather: Weather?, choice: Choice = Choice(), shuffle: Int = 0,
                     day: String, today: Date, code: DressCode = .free, taste: Taste = Taste()) -> (outfit: [Category: Item], onlyBlocked: Bool) {
        if code == .uniform { return ([:], false) }
        let items = allowed(items, code: code)
        let r = suggest(items.map(\.piece), weather: weather, choice: choice, day: day, today: today, taste: taste)
        guard !r.outfits.isEmpty else { return ([:], false) }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return (r.outfits[shuffle % r.outfits.count].compactMapValues { byID[$0] }, r.onlyBlocked)
    }

    /// Why this outfit works. It never argues with CLO's own pick.
    /// - Parameters:
    ///   - options: what could be worn instead.
    ///   - picked: the person chose the top or dress, not CLO.
    ///   - onScreen: the weather is already showing next to this line. In the reminder it isn't.
    static func reason(_ outfit: [Category: Item], weather: Weather?, today: Date, code: DressCode = .free, onlyBlocked: Bool = false,
                       options: [Item] = [], picked: Bool = false, onScreen: Bool = false) -> String {
        if onlyBlocked { return "Only pairs you skipped are left." }
        let main = outfit[.dress] ?? outfit[.top], word = outfit[.dress] != nil ? "dress" : "top"
        let campus = code == .campus, end = campus ? ", OK for campus." : ".", tail = campus ? " OK for campus." : ""
        // Today has room for how it feels. The reminder is read without the clothes next to it.
        let feels = onScreen ? weather.map { $0.feelsText + ". " } ?? "" : ""
        if let w = weather {
            if let rain = w.rainText {
                let closed = outfit[.shoes]?.closed == true
                if !onScreen { return closed ? "\(rain). Closed shoes may help." : "\(rain). Bring an umbrella." }
                return "\(w.feelsText) with \(rain.lowercasedFirst)" + (closed ? ", so closed shoes." : ". Bring an umbrella.") + tail
            }
            if w.isHot, let main {
                if main.warmth == .light { return onScreen ? feels + "This \(word) is light\(campus ? " and OK for campus" : " enough for the heat")." : "Light \(word) for the heat" + end }
                let lighter = options.contains { $0.category == main.category && $0.warmth < main.warmth }
                if !lighter { return onScreen ? feels + "This is your lightest \(word)" + end : "Your lightest \(word) for the heat" + end }
                if picked { return feels + "This \(word) may be too warm." }
            }
            if w.isCool, outfit[.jacket] != nil || main?.warmth == .warm { return onScreen ? "\(w.feelsText), so a warm layer." + tail : "Warm layer for a cool day" + end }
        }
        if code == .campus { return onScreen ? feels + "All OK for campus." : "Campus rules today. Closed shoes, campus-OK pieces." }
        // In order, so the reminder and Today name the same piece.
        if let rested = Category.allCases.compactMap({ outfit[$0] }).first(where: { ($0.lastWorn.map { today.timeIntervalSince($0) > 14 * 86_400 }) ?? false }) {
            return feels + "You haven't worn the \(rested.name.lowercasedFirst) in a while."
        }
        if let a = main?.tones.first, let b = (outfit[.bottom] ?? outfit[.shoes])?.tones.first, a != b, Tone.match([a], [b]) >= 0.25 {
            return feels + "\(a.name) and \(b.name.lowercased()) go well together."
        }
        return onScreen ? feels + "Here is an idea for you." : "Here is an idea for today."
    }

    /// Small per-day tiebreak so the base outfit changes day to day.
    nonisolated static func jitter(_ day: String, _ id: UUID) -> Double {
        var rng = SplitMix(seed: fnv1a(day + id.uuidString))
        return rng.next(in: 0...0.6)
    }

    /// Stable across launches, unlike `hashValue`.
    nonisolated static func fnv1a(_ s: String) -> UInt64 {
        s.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }
}

extension Item {
    var tones: [Tone] { Tone.parse(color) }
    var piece: Piece { Piece(id: id, category: category, warmth: warmth, closed: closed, tones: tones, lastWorn: lastWorn) }
}

extension Taste {
    init(clashes: [Clash], looks: [Look]) {
        self.init(blocked: Set(clashes.map(\.pair)), liked: Set(looks.flatMap { Pair.all(in: $0.itemIDs) }))
    }
}

nonisolated struct SplitMix {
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
