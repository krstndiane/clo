import SwiftData
import SwiftUI

/// A month of the wear diary, made to share. Never a score, a share of the closet or a streak.
struct Recap {
    static let needed = 3
    static let seenKey = "recap.seen", dayKey = "recap.day"

    struct Outfit: Identifiable {
        let pieces: [Item]
        var days: Set<String>
        var id: Set<UUID> { Set(pieces.map(\.id)) }
    }

    /// "2027-01"
    let month: String
    /// Different outfits, in the order the picture shows them.
    let outfits: [Outfit]
    let pieces: Int
    /// The piece of clothing worn on the most days.
    let carried: UUID?
    let tones: [Tone]
    let rainyDays: Int

    var isReady: Bool { outfits.count >= Self.needed }
    var shown: [Outfit] { Array(outfits.prefix(6)) }

    /// CLO's own pieces and deleted ones drop out. What is left has to be an outfit by itself.
    init(_ month: String, wears: [Wear], items: [Item], hidden: Set<Set<UUID>> = []) {
        let mine = Dictionary(items.filter { !$0.sample }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var found: [Outfit] = [], rainy: Set<String> = []
        for wear in wears.filter({ $0.day.hasPrefix(month + "-") }).sorted(by: { ($0.day, Self.key($0)) < ($1.day, Self.key($1)) }) {
            let pieces = wear.itemIDs.compactMap { mine[$0] }, kinds = Set(pieces.map(\.category))
            guard kinds.contains(.dress) || kinds.isSuperset(of: [.top, .bottom]), !hidden.contains(Set(pieces.map(\.id))) else { continue }
            if wear.rained { rainy.insert(wear.day) }
            if let i = found.firstIndex(where: { $0.id == Set(pieces.map(\.id)) }) { found[i].days.insert(wear.day) }
            else { found.append(Outfit(pieces: pieces, days: [wear.day])) }
        }

        var days: [UUID: Set<String>] = [:], all: [UUID: Item] = [:]
        for o in found { for p in o.pieces { days[p.id, default: []].formUnion(o.days); all[p.id] = p } }
        func order(_ c: Category) -> Int { Category.allCases.firstIndex(of: c)! }
        // Shoes and bags go with everything, so they would win every month.
        let most = all.values.filter(\.category.hangs).min { a, b in
            (-days[a.id]!.count, order(a.category), a.id.uuidString) < (-days[b.id]!.count, order(b.category), b.id.uuidString)
        }
        let carried = most.flatMap { days[$0.id]!.count > 1 ? $0.id : nil }

        var weight: [Tone: Int] = [:]
        for p in all.values { if let t = p.tones.first { weight[t, default: 0] += days[p.id]!.count } }

        // The most worn piece first, then whatever shows the most clothes not seen yet.
        var left = found, sorted: [Outfit] = [], seen: Set<UUID> = []
        while !left.isEmpty {
            var best = 0, score = (-1, -1)
            for (i, o) in left.enumerated() {
                let s = sorted.isEmpty ? (carried.map { o.id.contains($0) } ?? false ? 1 : 0, o.days.count) : (o.id.subtracting(seen).count, o.days.count)
                if s > score { (best, score) = (i, s) }
            }
            let next = left.remove(at: best)
            sorted.append(next)
            seen.formUnion(next.id)
        }
        (self.month, outfits, pieces, self.carried, rainyDays) = (month, sorted, all.count, carried, rainy.count)
        tones = weight.sorted { ($1.value, $0.key.name) < ($0.value, $1.key.name) }.prefix(3).map(\.key)
    }

    /// The same order on both phones, whatever order the pieces were saved in.
    private static func key(_ w: Wear) -> String { w.itemIDs.map { $0.uuidString.lowercased() }.sorted().joined() }

    // MARK: Words

    private var first: Date { Plan.date(month + "-01") ?? .now }
    var name: String { first.formatted(.dateTime.month(.wide)) }
    var title: String { first.formatted(.dateTime.month(.wide).year()) }
    var headline: [String] {
        let n = "\(outfits.count) outfits"
        // Said only when it is something to be proud of.
        return outfits.count > pieces ? [n, "from \(pieces) pieces"] : [n, "in \(name)"]
    }
    var line: String? {
        if rainyDays > 0 { return rainyDays == 1 ? "Dressed for a rainy day" : "Dressed for \(rainyDays) rainy days" }
        let names = tones.map { $0.name.lowercased() }
        guard let last = names.last else { return nil }
        return "Mostly " + (names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last)
    }

    /// For a screen reader: what the picture says, and what it only shows.
    var spoken: String {
        let kept = carried.flatMap { id in outfits.lazy.flatMap(\.pieces).first { $0.id == id } }.map { "\($0.name) carried \(name)" }
        return ([title] + headline + [line, kept, tones.isEmpty ? nil : "Colours: " + tones.map(\.name).joined(separator: ", ")].compactMap { $0 }).joined(separator: ", ")
    }

    // MARK: Months

    static func month(_ day: Date) -> String { String(Plan.key(day).prefix(7)) }

    /// The month that just ended, for its first days after.
    static func fresh(wears: [Wear], items: [Item], seen: String, today: Date = .now) -> Recap? {
        guard Calendar.current.component(.day, from: today) <= 3, let last = Calendar.current.date(byAdding: .month, value: -1, to: today) else { return nil }
        let r = Recap(month(last), wears: wears, items: items)
        return r.isReady && seen < r.month ? r : nil
    }

    /// This month first, then finished months that have enough, newest first.
    static func all(wears: [Wear], items: [Item], today: Date = .now) -> [Recap] {
        let now = month(today), past = Set(wears.map { String($0.day.prefix(7)) }).filter { $0 < now }.sorted(by: >)
        return [Recap(now, wears: wears, items: items)] + past.map { Recap($0, wears: wears, items: items) }.filter(\.isReady)
    }
}

// MARK: - Picture

/// Where things are on the 360 x 640 picture. The same numbers as Recap.kt.
enum RecapLayout {
    static let size = CGSize(width: 360, height: 640)
    static let rail: CGFloat = 5

    static func cabinet(_ n: Int) -> CGRect { CGRect(x: 25, y: n > 3 ? 196 : 238, width: 310, height: n > 3 ? 306 : 213) }

    /// One place for each outfit, a row at a time.
    static func cells(_ n: Int) -> [CGRect] {
        let box = cabinet(n).insetBy(dx: 12, dy: 5), rows = n > 3 ? [(n + 1) / 2, n / 2] : [n]
        let tall = box.height / CGFloat(rows.count)
        return rows.enumerated().flatMap { r, count in
            let wide = box.width / CGFloat(max(count, 2))
            // Two outfits stand closer than the whole width, so they don't look lost.
            return (0..<count).map { CGRect(x: box.minX + CGFloat($0) * wide, y: box.minY + CGFloat(r) * tall, width: wide, height: tall) }
        }
    }
}

struct RecapCard: View {
    let recap: Recap
    let night: Bool
    /// Measured before drawing: a picture can't wait for them.
    var hangs: [UUID: HangGeometry] = [:]

    private var ink: Color { night ? .cream : .walnut }

    var body: some View {
        let shown = Self.arranged(recap.shown), cells = RecapLayout.cells(shown.count), box = RecapLayout.cabinet(shown.count)
        ZStack(alignment: .topLeading) {
            if night {
                Color.night
                RadialGradient(colors: [.nightGlow, .nightGlow.opacity(0)], center: UnitPoint(x: 0.5, y: 0.54), startRadius: 0, endRadius: 270)
            } else {
                Color.cream
            }
            VStack(spacing: 4) {
                Text(recap.title).font(.dm(15, .semibold)).foregroundStyle(night ? Color.brass : .oak)
                VStack(spacing: -4) {
                    ForEach(recap.headline, id: \.self) { Text($0).font(.dm(35, .bold)).tracking(-1.4).lineLimit(1).minimumScaleFactor(0.6) }
                }
            }
            .frame(width: 320)
            .position(x: 180, y: box.minY - 66)

            Cabinet { Color.clear }.frame(width: box.width, height: box.height)
                // The frame is as dark as the night around it.
                .overlay { if night { RoundedRectangle(cornerRadius: Radius.cabinet).strokeBorder(Color.oak.opacity(0.7), lineWidth: 1.5) } }
                .position(x: box.midX, y: box.midY)
            ForEach(Array(Set(cells.map(\.minY))), id: \.self) { y in
                Rectangle().fill(LinearGradient(colors: WoodTone.rail, startPoint: .top, endPoint: .bottom))
                    .frame(width: box.width - 10, height: RecapLayout.rail)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                    .position(x: box.midX, y: y + 24.5)
            }
            ForEach(Array(zip(shown, cells)), id: \.0.id) { outfit, cell in
                RecapFit(pieces: outfit.pieces, hangs: hangs, size: CGSize(width: cell.width - 8, height: cell.height - 24))
                    .frame(width: cell.width - 8, height: cell.height - 24)
                    .position(x: cell.midX, y: cell.midY + 10)
            }
            // On top of everything, above the first outfit that has the piece.
            if let carried = recap.carried, let i = shown.firstIndex(where: { $0.id.contains(carried) }) {
                Text("Carried \(recap.name)").font(.dm(9, .semibold)).foregroundStyle(Color.cream)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Color.walnut, in: .rect(cornerRadius: 5))
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                    .rotationEffect(.degrees(-3))
                    .position(x: cells[i].midX, y: cells[i].minY + 15)
            }

            VStack(spacing: 15) {
                HStack(spacing: 9) {
                    HStack(spacing: -4) {
                        ForEach(recap.tones) { Circle().fill($0.color).frame(width: 15, height: 15).overlay { Circle().strokeBorder(night ? Color.oak : .tan, lineWidth: 1.2) } }
                    }
                    if let line = recap.line { Text(line).font(.dm(13, .semibold)).lineLimit(1).minimumScaleFactor(0.7) }
                }
                HStack(spacing: 6) {
                    Image("logo-mark").resizable().scaledToFit().frame(height: 22)
                    Text("CLO").font(.dm(17, .light)).tracking(4.4)
                }
            }
            .frame(width: 320)
            .position(x: 180, y: box.maxY + 42)
        }
        .foregroundStyle(ink)
        .frame(width: RecapLayout.size.width, height: RecapLayout.size.height)
        .clipped()
        // The picture is the same whatever text size the phone uses.
        .dynamicTypeSize(.large)
    }

    /// The first outfit hangs in the middle of a row of three, where its tag has room.
    static func arranged(_ outfits: [Recap.Outfit]) -> [Recap.Outfit] {
        guard outfits.count == 3 || outfits.count > 4 else { return outfits }
        var o = outfits
        o.swapAt(0, 1)
        return o
    }

    static func measure(_ recap: Recap) async -> [UUID: HangGeometry] {
        var found: [UUID: HangGeometry] = [:]
        for item in recap.shown.flatMap(\.pieces) where item.category.hangs && found[item.id] == nil {
            found[item.id] = await HangGeometries.measure(item.id, data: item.imageData)
        }
        return found
    }

    @MainActor
    static func render(_ recap: Recap, night: Bool, hangs: [UUID: HangGeometry] = [:]) -> UIImage? {
        let r = ImageRenderer(content: RecapCard(recap: recap, night: night, hangs: hangs))
        r.scale = 3
        r.isOpaque = true
        return r.uiImage
    }
}

/// One outfit on a hanger, shoes at its feet.
private struct RecapFit: View {
    let pieces: [Item]
    let hangs: [UUID: HangGeometry]
    let size: CGSize
    private static let topWide: CGFloat = 0.74, topTall: CGFloat = 0.52

    /// Where the top ends, as a part of the height. A wide top is shorter than its space.
    private var hem: CGFloat {
        guard let top = pieces.first(where: { $0.category == .top }), let ui = ItemImages.image(for: top) else { return 1 }
        let space = CGSize(width: size.width * Self.topWide, height: size.height * Self.topTall)
        return HangerFit(ui.size, in: space, category: .top, geometry: nil, rail: RecapLayout.rail).garment.maxY / size.height
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            hang(.jacket, 0, 0.5, 0.53)
            // Tucked under the top, on the same hanger.
            place(.bottom, 0.16, min(0.46, hem - 0.05), 0.68, 0.53)
            hang(.dress, 0.12, 0.76, 0.99)
            hang(.top, 0.13, Self.topWide, Self.topTall)
            place(.shoes, 0.69, 0.79, 0.31, 0.21, .bottomTrailing)
            place(.bag, 0, 0.73, 0.25, 0.27, .bottomLeading)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// From the rail, which is at the top.
    @ViewBuilder
    private func hang(_ c: Category, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> some View {
        if let item = pieces.first(where: { $0.category == c }), let ui = ItemImages.image(for: item) {
            Hung(image: ui, category: c, geometry: hangs[item.id], rail: RecapLayout.rail, shadow: 3)
                .frame(width: size.width * w, height: size.height * h)
                .offset(x: size.width * x)
        }
    }

    @ViewBuilder
    private func place(_ c: Category, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ alignment: Alignment = .top) -> some View {
        if let item = pieces.first(where: { $0.category == c }), let ui = ItemImages.image(for: item) {
            Image(uiImage: ui).resizable().scaledToFit()
                .shadow(color: .black.opacity(0.35), radius: 3, y: 3)
                .frame(width: size.width * w, height: size.height * h, alignment: alignment)
                .offset(x: size.width * x, y: size.height * y)
        }
    }
}

// MARK: - Screens

/// The picture before it is shared. Tapping an outfit leaves it out, and the numbers follow.
struct RecapSheet: View {
    let month: String
    @Environment(\.dismiss) private var dismiss
    @Query private var wears: [Wear]
    @Query private var items: [Item]
    @AppStorage(Recap.dayKey) private var day = false
    @AppStorage(Recap.seenKey) private var seen = ""
    @State private var hidden: Set<Set<UUID>> = []
    /// The picture and what it was drawn from. Only a picture that is up to date can be shared.
    @State private var drawn: (image: UIImage, of: Look)?

    var body: some View {
        let recap = Recap(month, wears: wears, items: items, hidden: hidden), look = Look(recap, day: day)
        VStack(spacing: 14) {
            ScreenHeader(title: recap.name) { Button("Done") { dismiss() }.buttonStyle(.pill) }
            GeometryReader { g in
                let k = min(g.size.width / RecapLayout.size.width, g.size.height / RecapLayout.size.height)
                picture(recap, k, fresh: drawn?.of == look)
                    .frame(width: RecapLayout.size.width * k, height: RecapLayout.size.height * k)
                    .clipShape(.rect(cornerRadius: Radius.cabinet))
                    .shadow(color: Color.walnut.opacity(0.25), radius: 12, y: 6)
                    .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            HStack {
                Text(recap.outfits.count > Recap.needed ? "Tap an outfit to leave it out." : "A recap needs \(Recap.needed) outfits.").font(.dm(14)).foregroundStyle(Color.oak)
                if !hidden.isEmpty { Button("Show all") { hidden = [] }.buttonStyle(.pill) }
            }
            .frame(minHeight: Height.tap)
            Picker("Look", selection: $day) {
                Text("Night").tag(false)
                Text("Day").tag(true)
            }
            .pickerStyle(.segmented)
            if let image = drawn?.image, drawn?.of == look, recap.isReady {
                ShareLink(item: Image(uiImage: image), preview: SharePreview("My \(recap.name) in clothes", image: Image(uiImage: image))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.filled)
            } else {
                Button("Share") {}.buttonStyle(.filled).disabled(true)
            }
        }
        .padding(20)
        .background(Color.cream)
        .presentationDragIndicator(.visible)
        .task(id: look) {
            let hangs = await RecapCard.measure(recap)
            // Another outfit was left out meanwhile, and that picture is on its way.
            guard !Task.isCancelled else { return }
            drawn = RecapCard.render(recap, night: !day, hangs: hangs).map { ($0, look) }
        }
        // Only a finished month counts as seen, and never an older one over a newer.
        .onAppear { if month < Recap.month(.now), month > seen { seen = month } }
    }

    private struct Look: Equatable {
        let day: Bool, says: String, outfits: [Set<UUID>]
        init(_ r: Recap, day: Bool) { (self.day, says, outfits) = (day, r.spoken, r.shown.map(\.id)) }
    }

    private func picture(_ recap: Recap, _ k: CGFloat, fresh: Bool) -> some View {
        let shown = RecapCard.arranged(recap.shown)
        return ZStack(alignment: .topLeading) {
            if let drawn { Image(uiImage: drawn.image).resizable() } else { day ? Color.cream : Color.night }
            ForEach(Array(zip(shown, RecapLayout.cells(shown.count))), id: \.0.id) { outfit, cell in
                Button { hidden.insert(outfit.id) } label: { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .frame(width: cell.width * k, height: cell.height * k)
                    .offset(x: cell.minX * k, y: cell.minY * k)
                    // Until the new picture is up, a tap would land on another outfit.
                    .disabled(!fresh || recap.outfits.count <= Recap.needed)
                    .accessibilityLabel("Leave out \(names(outfit.pieces))")
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(recap.spoken)
    }
}

/// On You: this month once something counts, then the finished ones.
struct RecapRows: View {
    @Query private var wears: [Wear]
    @Query private var items: [Item]
    @Environment(AppModel.self) private var app
    /// A month shown bigger elsewhere.
    var hiding: String?
    let onOpen: (String) -> Void

    var body: some View {
        let now = Recap.month(app.today)
        let recaps = Recap.all(wears: wears, items: items, today: app.today).filter { !$0.outfits.isEmpty && $0.month != hiding }
        if !recaps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your months").font(.dm(17, .semibold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                rows(recaps, now)
            }
        }
    }

    private func rows(_ recaps: [Recap], _ now: String) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(recaps.enumerated()), id: \.element.month) { i, r in
                if i > 0 { Rectangle().fill(Color.tan.opacity(0.4)).frame(height: 1) }
                Button { onOpen(r.month) } label: {
                    HStack(spacing: 8) {
                        Text(r.month == now ? "\(r.name) so far" : r.month.prefix(4) == now.prefix(4) ? r.name : r.title).font(.dm(15, .medium)).foregroundStyle(Color.ink)
                        Spacer()
                        Text(r.isReady ? "\(r.outfits.count) outfits" : "\(r.outfits.count) of \(Recap.needed) outfits").font(.dm(14)).foregroundStyle(Color.oak)
                        if r.isReady { Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.oak) }
                    }
                    .frame(minHeight: 50)
                    .contentShape(.rect)
                }
                .disabled(!r.isReady)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.cabinet))
    }
}

/// On Today for the first days of a month.
struct RecapNews: View {
    let recap: Recap
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack {
                    Text("Your \(recap.name) is ready.").font(.dm(15, .semibold))
                    Spacer()
                    Text("See it").font(.dm(14, .semibold)).foregroundStyle(Color.brass)
                }
                .padding(.leading, 16)
                .frame(minHeight: Height.tap)
                .contentShape(.rect)
            }
            Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: Height.tap, height: Height.tap) }
                .accessibilityLabel("Dismiss")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.cream)
        .background(Color.walnut, in: .rect(cornerRadius: Radius.button))
    }
}
