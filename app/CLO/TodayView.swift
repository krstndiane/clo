import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(WeatherStore.self) private var weather
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Query(sort: \Item.added) private var items: [Item]
    @Query private var looks: [Look]
    @Query private var plans: [Plan]
    @Query private var clashes: [Clash]
    @Query private var wears: [Wear]
    @AppStorage("today.day") private var day = ""
    @AppStorage("today.shuffles") private var shuffles = 0
    @AppStorage(Choice.key) private var stored = Choice()
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard
    /// Changes to a later day that aren't planned yet. Nil shows the plan, or CLO's idea.
    @State private var draft: Choice?
    @State private var draftShuffle = 0
    @State private var history: [(ids: Stylist.Outfit, without: Set<Category>)] = []
    /// The piece the person swiped to last. Changing the shoes holds CLO's top too, so the choice alone can't tell.
    @State private var swiped: UUID?
    @State private var anyway = false
    @State private var planning = false
    @State private var toast: Toast?
    @AppStorage(Morning.askedKey) private var asked = false
    @AppStorage(Morning.onKey) private var reminds = false
    @AppStorage(Morning.promisedKey) private var promised = false
    @State private var ask = false
    @State private var askNext = false
    @AppStorage(Recap.seenKey) private var recapSeen = ""
    @State private var recap: String?

    private var today: Date { Date.now.startOfDay }
    private var selected: Date { app.rackDay }
    private var isToday: Bool { Calendar.current.isDate(selected, inSameDayAs: .now) }
    private var isYesterday: Bool { Calendar.current.isDateInYesterday(selected) }
    /// Yesterday or the day before, to log what was worn.
    private var isPast: Bool { selected < today }
    private var code: DressCode {
        let c = DressCode.of(selected, in: codesRaw)
        // What was worn was worn, whatever the rules said.
        return anyway || isPast && c == .campus ? .free : c
    }
    private var logged: [Wear] { isPast ? wears.filter { $0.day == Plan.key(selected) } : [] }
    private var plan: Plan? { plans.first { Calendar.current.isDate($0.day, inSameDayAs: selected) } }
    private var showsPlan: Bool { selected > today && draft == nil && plan != nil }
    private var dayWeather: Weather? { weather.on(selected) }
    private var taste: Taste { Taste(clashes: clashes, looks: looks) }

    private struct Rack {
        var outfit: [Category: Item] = [:]
        var choice = Choice()
        /// What the dress code allows.
        var choices: [Item] = []
        var onlyBlocked = false
        func options(_ c: Category) -> [Item] {
            let mine = choices.filter { $0.category == c }
            guard let current = outfit[c], !mine.contains(where: { $0.id == current.id }) else { return mine }
            return [current] + mine
        }
    }

    /// Everything the screen shows, worked out once per pass.
    private func rack(_ choice: Choice? = nil, shuffle: Int? = nil) -> Rack {
        let choices = Stylist.allowed(items, code: code)
        if showsPlan, choice == nil, let plan, code != .uniform {
            let planned = plan.pieces(from: items)
            if !planned.isEmpty {
                // Shown as planned even if the dress code will skip a piece. The caption says so.
                let c = Choice(wearing: planned)
                let outfit = Stylist.pick(items, weather: dayWeather, choice: c, day: Plan.key(selected), today: today, taste: taste).outfit
                return Rack(outfit: outfit, choice: c, choices: choices)
            }
        }
        let ids = Dictionary(grouping: choices, by: \.category).mapValues { Set($0.map(\.id)) }
        // A later day shows what the reminder will say, until it is changed here.
        let idea = isPast ? plan.map { held($0.pieces(from: items)) }
            : isToday || draft != nil || !promised ? nil : app.week.on(selected).map { Choice(showing: $0.outfit) }
        let choice = (choice ?? (isToday ? stored : draft ?? idea ?? Choice())).only(ids)
        let picked = Stylist.pick(items, weather: dayWeather, choice: choice, shuffle: shuffle ?? (isToday ? shuffles : draftShuffle),
                                  day: Plan.key(selected), today: today, code: code, taste: taste)
        return Rack(outfit: picked.outfit, choice: choice, choices: choices, onlyBlocked: picked.onlyBlocked)
    }

    var body: some View {
        let rack = rack(), outfit = rack.outfit
        VStack(alignment: .leading, spacing: 12) {
            header(rack)
            if isToday, let news = Recap.fresh(wears: wears, items: items, seen: recapSeen) {
                RecapNews(recap: news, onOpen: { recap = news.month }, onClose: { recapSeen = news.month })
            }
            if let entry = logged.last {
                diary(entry)
            } else {
                Cabinet {
                    if code == .uniform { uniform } else { rows(rack) }
                }
                if code != .uniform {
                    strip(rack)
                    if outfit.isEmpty {
                        Button(items.isEmpty ? "Add your first piece" : "Add pieces") { app.add() }.buttonStyle(.filled)
                    } else {
                        actions(rack)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color.cream)
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .animation(.smooth, value: selected)
        .onAppear(perform: rollDay)
        .onChange(of: phase) { if phase == .active { rollDay() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in rollDay() }
        .onChange(of: day) { history = [] }
        .onChange(of: selected) {
            draftShuffle = 0
            draft = nil
            swiped = nil
            anyway = false
        }
        .task { await weather.refresh() }
        .sheet(isPresented: $planning) {
            WeekPlanner(items: items, plans: plans, wears: wears, today: isToday ? outfit : [:]) { app.rackDay = $0 }
        }
        .onChange(of: toast?.id) {
            guard toast == nil, askNext, app.screen == .today else { return }
            (askNext, asked, ask) = (false, true, true)
        }
        .sheet(isPresented: $ask) { MorningAsk() }
        .sheet(isPresented: Binding { recap != nil } set: { if !$0 { recap = nil } }) { if let recap { RecapSheet(month: recap) } }
        .sensoryFeedback(.impact(weight: .light), trigger: shuffles + draftShuffle)
    }

    // MARK: Parts

    private func header(_ rack: Rack) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if !isToday {
                    Button { app.rackDay = today } label: {
                        HStack(spacing: 4) { Image(systemName: "chevron.left").imageScale(.small); Text("Today") }
                            .font(.dm(13, .semibold)).foregroundStyle(Color.walnut)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(Color.beige, in: .capsule)
                            .frame(minHeight: Height.tap)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityLabel("Back to today")
                }
                Button { planning = true } label: {
                    HStack(spacing: 5) {
                        Text(dayLine).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.75)
                        if isToday { Image(systemName: "chevron.right").imageScale(.small) }
                    }
                    .font(.dm(14, .medium)).foregroundStyle(Color.oak)
                    .frame(minHeight: Height.tap)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(isToday)
                .accessibilityLabel("\(isToday ? "Today, " : "")\(selected.formatted(.dateTime.weekday(.wide).month(.wide).day()))\(isPast ? "" : ", \(code.title)")")
                .accessibilityHint(isToday ? "Opens your week" : "")
                .accessibilityRemoveTraits(isToday ? [] : .isButton)
                Spacer(minLength: 0)
                if !isPast { WeatherChip(day: selected) }
            }
            // Easy to tap, without the space that would take.
            .padding(.vertical, -8)
            Text(headline(rack))
                .font(.dm(24, .bold, relativeTo: .title2)).foregroundStyle(Color.walnut)
                // Two lines even when one is enough, so the rack doesn't resize with every shuffle.
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2, reservesSpace: !typeSize.isAccessibilitySize)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var dayLine: String {
        if isYesterday { return "Yesterday, \(selected.formatted(.dateTime.month(.abbreviated).day()))" }
        let day = selected.formatted(.dateTime.weekday(isToday ? .wide : .abbreviated).month(.abbreviated).day())
        return isPast ? day : "\(day) · \(code.title)"
    }

    /// A dress takes the space of a top and a bottom, so shoes stay put.
    private func rows(_ rack: Rack) -> some View {
        let dress = rack.outfit[.dress] != nil
        let rows: [(Category, CGFloat)] = dress ? [(.dress, 0.805), (.shoes, 0.195)] : [(.top, 0.42), (.bottom, 0.385), (.shoes, 0.195)]
        return GeometryReader { g in
            VStack(spacing: 0) {
                ForEach(rows, id: \.0) { c, share in
                    RackRow(category: c,
                            options: rack.options(c),
                            current: rack.outfit[c],
                            kept: isToday ? rack.choice.kept[c] != nil : nil,
                            onPick: { choose($0, in: rack) },
                            onKeep: { toggleKeep(c, in: rack) },
                            onAdd: { app.add(c) })
                        .frame(height: g.size.height * share)
                        .transition(.opacity)
                }
            }
        }
    }

    private var uniform: some View {
        VStack(spacing: 8) {
            Text("Uniform day").font(.cloHeading).foregroundStyle(Color.walnut)
            Button(isPast ? "I wore something else" : "Pick an outfit anyway") { withAnimation(.smooth) { anyway = true } }
                .buttonStyle(.pill)
                .padding(.top, 6)
        }
        .padding(24)
        .background(Color.cream, in: .rect(cornerRadius: Radius.sheet))
        .padding(24)
    }

    /// The dress, jacket and bag, then the small things to do with this outfit.
    @ViewBuilder
    private func strip(_ rack: Rack) -> some View {
        let strip = ExtrasStrip(outfit: rack.outfit, choices: rack.choices,
                                onDress: { switchDress(rack) },
                                onPick: { choose($0, in: rack) },
                                onLeaveOut: { leaveOut($0, in: rack) })
        let skips = !isPast && rack.outfit.keys.count(where: { $0 != .bag }) > 1, undo = isToday && !history.isEmpty
        if !strip.isEmpty || skips || undo {
            // A full closet gives up Undo's word, then the names of pieces that have a picture.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { strip; more(rack, skips: skips, undo: undo, words: strip.isEmpty).labelStyle(.tight) }
                HStack(spacing: 8) { strip; more(rack, skips: skips, undo: undo, words: strip.isEmpty).labelStyle(.iconOnly) }
                HStack(spacing: 8) { strip.narrow; more(rack, skips: skips, undo: undo, words: strip.isEmpty).labelStyle(.iconOnly) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    @ViewBuilder
    private func more(_ rack: Rack, skips: Bool, undo: Bool, words: Bool) -> some View {
        if skips, words { skipMenu(rack) { Text("Skip a pair") } }
        if words { Spacer(minLength: 0) }
        if undo {
            Button { goBack() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.pill)
                .accessibilityLabel("Previous outfit")
                .transition(.scale.combined(with: .opacity))
        }
        if skips, !words { skipMenu(rack) { Image(systemName: "ellipsis").frame(minWidth: 20) }.accessibilityLabel("Skip a pair") }
    }

    private func headline(_ rack: Rack) -> String {
        if !logged.isEmpty {
            let more = logged.count - 1
            return more < 1 ? "You wore this." : "You wore this, and \(more) more."
        }
        if code == .uniform { return isPast ? "Nothing to log." : "Nothing to pick. Enjoy the easy morning." }
        if rack.outfit.isEmpty, code == .campus, !items.isEmpty { return "Nothing in your closet is OK for campus yet." }
        if rack.outfit.isEmpty { return "Add a top, a bottom and shoes for your first outfit." }
        if isPast { return "What did you wear?" + (canShuffle(rack) ? " Swipe until it matches." : "") }
        if showsPlan {
            let off = Category.allCases.compactMap { rack.outfit[$0] }.first { p in !rack.choices.contains { $0.id == p.id } }
            if let off { return "Campus rules: check the \(off.name.lowercasedFirst)." }
            return "Planned for \(selected.formatted(.dateTime.weekday(.wide)))." + (dayWeather.map { " \($0.rainText ?? $0.feelsText)." } ?? "")
        }
        let picked = swiped != nil && swiped == (rack.outfit[.dress] ?? rack.outfit[.top])?.id
        return Stylist.reason(rack.outfit, weather: dayWeather, today: today, code: code, onlyBlocked: rack.onlyBlocked,
                              options: rack.choices, picked: picked, onScreen: true)
    }

    /// The pairs showing now. Bags are left out: nobody skips an outfit over a tote.
    private func skipMenu(_ rack: Rack, @ViewBuilder label: () -> some View) -> some View {
        let worn = Category.allCases.filter { $0 != .bag }.compactMap { rack.outfit[$0] }
        let pairs = worn.enumerated().flatMap { i, a in worn.dropFirst(i + 1).map { (a, $0) } }
        return Menu {
            Section("Skip a pair from now on") {
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                    Button("\(pair.0.name) + \(pair.1.name.lowercasedFirst)") { skip(pair.0, pair.1, in: rack) }
                }
            }
        } label: { label() }
            .menuStyle(.button)
            .buttonStyle(.pill)
    }

    /// A past day that is logged: exactly what was worn, and a way to take it back.
    @ViewBuilder
    private func diary(_ entry: Wear) -> some View {
        let pieces = entry.itemIDs.compactMap { id in items.first { $0.id == id } }
        Cabinet {
            if pieces.isEmpty { Text("These clothes were deleted.").font(.dm(15)).foregroundStyle(Color.walnut).padding(14).background(Color.cream, in: .capsule) }
            else { MiniLook(pieces: pieces).padding(24).accessibilityHidden(true) }
        }
        Text(names(pieces)).font(.dm(14)).foregroundStyle(Color.oak).fixedSize(horizontal: false, vertical: true)
        Button("Remove") { unlog(entry, pieces) }.buttonStyle(.outline)
    }

    private func actions(_ rack: Rack) -> some View {
        let outfit = rack.outfit
        let ids = Set(outfit.values.map(\.id)), key = Plan.key(today), worn = wears.contains { $0.isFor(ids, on: key) }
        return HStack(spacing: 10) {
            Button { shuffle(rack) } label: {
                ViewThatFits(in: .horizontal) { Label("Shuffle", image: "icon-shuffle").fixedSize(); Image("icon-shuffle") }
            }
                .accessibilityLabel("Shuffle")
                .buttonStyle(.outline)
                .containerRelativeFrame(.horizontal) { w, _ in isToday ? (w - 112) * 0.43 : (w - 50) * 0.4 }
                .disabled(!canShuffle(rack))
            if isPast {
                Button("I wore this") { log(rack) }.buttonStyle(.filled)
            } else if isToday {
                Button { wear(outfit) } label: {
                    if worn { Label("Worn today", systemImage: "checkmark") } else { Text("Wear this") }
                }
                .buttonStyle(.filled)
                .disabled(worn)
                .opacity(worn ? 0.7 : 1)
                let saved = isSaved(outfit)
                Button { toggleSave(rack) } label: {
                    Image(saved ? "icon-saved-fill" : "icon-saved").resizable().scaledToFit().frame(height: 20)
                }
                .buttonStyle(.outline)
                .frame(width: Height.button)
                .accessibilityLabel(saved ? "Remove from looks" : "Save this look")
            } else if showsPlan, let plan {
                Button("Clear plan") {
                    context.delete(plan)
                    toast = Toast(text: "Plan cleared.")
                }
                .buttonStyle(.filled)
            } else {
                Button("Plan this") { savePlan(outfit) }
                    .buttonStyle(.filled)
            }
        }
    }

    /// Something not kept has another piece to change to.
    private func canShuffle(_ rack: Rack) -> Bool {
        let kept = isToday ? rack.choice.kept : [:]
        func many(_ c: Category) -> Bool { kept[c] == nil && rack.choices.count { $0.category == c } > 1 }
        if many(.shoes) { return true }
        if kept[.dress] != nil { return false }
        let separates = many(.top) || many(.bottom)
        if kept[.top] != nil || kept[.bottom] != nil { return separates }
        let hasBoth = [Category.top, .bottom].allSatisfy { c in rack.choices.contains { $0.category == c } }
        return separates || many(.dress) || hasBoth && rack.choices.contains { $0.category == .dress }
    }

    // MARK: Actions

    private func rollDay() {
        let key = Plan.key(.now)
        if app.today != today {
            app.today = today
            if selected < today { app.rackDay = today }
        }
        guard day != key else { return }
        day = key
        shuffles = 0
        stored = Choice()
        if let plan = plans.first(where: { Calendar.current.isDateInToday($0.day) }) {
            stored = Choice(wearing: plan.pieces(from: items))
        } else if promised, let outfit = app.week.on(today)?.outfit, !outfit.isEmpty {
            // The reminder or the widget already said this one.
            stored = Choice(showing: outfit)
        }
    }

    private func ids(_ outfit: [Category: Item]) -> Stylist.Outfit { outfit.mapValues(\.id) }

    /// Changes the day's choice: today's is stored, a later day's waits for "Plan this".
    private func change(_ rack: Rack, _ edit: (inout Choice) -> Void) {
        // Hold what is showing first, or matching colours to the new piece would move the other rows.
        var c = rack.choice
        c.show(ids(rack.outfit))
        edit(&c)
        withAnimation(.smooth(duration: 0.35)) {
            if isToday { stored = c } else { draft = c }
        }
    }

    private func remember(_ rack: Rack) {
        if isToday { withAnimation(.smooth) { history.append((ids(rack.outfit), rack.choice.without)) } }
    }

    /// Skips shuffles that would land on the outfit already showing.
    private func shuffle(_ rack: Rack) {
        let before = ids(rack.outfit)
        var c = rack.choice
        if showsPlan { c = Choice() }
        c.shuffle()
        swiped = nil
        var n = isToday ? shuffles : draftShuffle
        for _ in 0..<4 {
            n += 1
            if ids(self.rack(c, shuffle: n).outfit) != before { break }
        }
        remember(rack)
        withAnimation(.smooth(duration: 0.35)) {
            if isToday { stored = c; shuffles = n } else { draft = c; draftShuffle = n }
        }
    }

    private func choose(_ item: Item, in rack: Rack) {
        guard rack.outfit[item.category]?.id != item.id else { return }
        remember(rack)
        if [.top, .dress].contains(item.category) { swiped = item.id }
        change(rack) { $0.pick(item.category, item.id) }
    }

    private func leaveOut(_ c: Category, in rack: Rack) {
        guard rack.outfit[c] != nil else { return }
        remember(rack)
        change(rack) { $0.leaveOut(c) }
    }

    /// Between a dress and a top with a bottom. Says so when that lets go of something kept.
    private func switchDress(_ rack: Rack) {
        let toDress = rack.outfit[.dress] == nil
        let gone: [Category] = toDress ? [.top, .bottom] : [.dress]
        let options = rack.choices.filter { !gone.contains($0.category) }
        let next = Stylist.pick(options, weather: dayWeather, day: Plan.key(selected), today: today, taste: taste).outfit
        let wanted: [Category] = toDress ? [.dress] : [.top, .bottom]
        guard wanted.contains(where: { next[$0] != nil }) else { return }
        let before = rack.choice, released = gone.compactMap { c in rack.choice.kept[c].flatMap { id in items.first { $0.id == id } } }
        remember(rack)
        change(rack) { c in for w in wanted { if let item = next[w] { c.pick(w, item.id) } } }
        if isToday, let first = released.first {
            toast = Toast(text: "Let go of the \(first.name.lowercasedFirst).") {
                history = Array(history.dropLast())
                stored = before
            }
        }
    }

    private func toggleKeep(_ c: Category, in rack: Rack) {
        guard let id = rack.outfit[c]?.id else { return }
        change(rack) { if $0.kept[c] == nil { $0.keep(c, id) } else { $0.release(c) } }
    }

    private func goBack() {
        withAnimation(.smooth(duration: 0.35)) {
            guard let last = history.popLast() else { return }
            stored.restore(last.ids, without: last.without)
        }
    }

    private func skip(_ a: Item, _ b: Item, in rack: Rack) {
        let before = rack.choice, shuffled = shuffles, planned = draft, clash = Clash(Pair(a.id, b.id))
        context.insert(clash)
        // Let go of one of the two: the one that isn't kept, else the later one.
        change(rack) { c in c.drop(c.kept[a.category] == nil && c.kept[b.category] != nil ? a.category : b.category, orPicked: [a.category, b.category]) }
        toast = Toast(text: "CLO will skip that pair.") {
            context.delete(clash)
            if isToday { stored = before; shuffles = shuffled } else { draft = planned }
        }
    }

    private func savePlan(_ outfit: [Category: Item]) {
        if let plan { context.delete(plan) }
        context.insert(Plan(day: selected, itemIDs: Category.allCases.compactMap { outfit[$0]?.id }))
        draft = nil
        toast = Toast(text: "Planned for \(selected.formatted(.dateTime.weekday(.wide))).")
    }

    private func wear(_ outfit: [Category: Item]) {
        let undo = Wear.log(Category.allCases.compactMap { outfit[$0] }, rained: dayWeather?.rainText != nil, in: context)
        // Waits for the toast, so its Undo isn't covered.
        askNext = !asked && !reminds
        toast = Toast(text: "Have a good day.") {
            askNext = false
            undo?()
        }
    }

    /// These pieces with nothing added, all free to shuffle.
    private func held(_ pieces: [Item]) -> Choice {
        let ids = Dictionary(pieces.map { ($0.category, $0.id) }, uniquingKeysWith: { a, _ in a })
        var c = Choice()
        c.restore(ids, without: Set(Category.extras.filter { ids[$0] == nil }))
        return c
    }

    private var dayName: String { isYesterday ? "yesterday" : selected.formatted(.dateTime.weekday(.wide)) }

    private func log(_ rack: Rack) {
        let pieces = Category.allCases.compactMap { rack.outfit[$0] }
        // Undo comes back to the same outfit.
        draft = held(pieces)
        let undo = Wear.log(pieces, rained: dayWeather?.rainText != nil, at: Wear.noon(selected), in: context)
        toast = Toast(text: "Logged for \(dayName).") { undo?() }
    }

    private func unlog(_ wear: Wear, _ pieces: [Item]) {
        let shown = wear.itemIDs, rained = wear.rained, day = Wear.noon(selected)
        // Stays on the rack: more often one piece was wrong than all of it.
        if !pieces.isEmpty { draft = held(pieces) }
        Wear.remove(wear, in: context)
        toast = Toast(text: "Removed from \(dayName).", undo: pieces.isEmpty ? nil : { _ = Wear.log(pieces, shown: shown, rained: rained, at: day, in: context) })
    }

    private func isSaved(_ outfit: [Category: Item]) -> Bool {
        let ids = Set(outfit.values.map(\.id))
        return !ids.isEmpty && looks.contains { Set($0.itemIDs) == ids }
    }

    private func toggleSave(_ rack: Rack) {
        let ids = Category.allCases.compactMap { rack.outfit[$0]?.id }
        guard !ids.isEmpty else { return }
        // Saved looks count towards matching, so hold the outfit or saving it could change it.
        change(rack) { _ in }
        if let existing = looks.first(where: { Set($0.itemIDs) == Set(ids) }) {
            context.delete(existing)
            toast = Toast(text: "Removed from looks.")
        } else {
            context.insert(Look(itemIDs: ids))
            toast = Toast(text: "Saved to Looks in your closet.")
        }
    }
}

/// Pieces side by side with one in the middle. Placed by offset: by ID, SwiftUI misplaces either the first piece or the middle ones.
private struct Carousel<Content: View>: View {
    let options: [Item]
    let current: UUID?
    let slot: CGFloat
    let margin: CGFloat
    let onPick: (Item) -> Void
    @ViewBuilder let content: (Item) -> Content
    @State private var position: ScrollPosition
    /// The piece in the middle right now, while swiping.
    @State private var middle: Int
    /// Only a finger picks. The row also comes to rest after CLO moves it.
    @State private var swiped = false

    init(options: [Item], current: UUID?, slot: CGFloat, margin: CGFloat, onPick: @escaping (Item) -> Void, @ViewBuilder content: @escaping (Item) -> Content) {
        (self.options, self.current, self.slot, self.margin, self.onPick, self.content) = (options, current, slot, margin, onPick, content)
        let i = options.firstIndex { $0.id == current } ?? 0
        _position = State(initialValue: ScrollPosition(x: CGFloat(i) * slot))
        _middle = State(initialValue: i)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(options) { item in
                    content(item)
                        .contentShape(.rect)
                        .onTapGesture { onPick(item) }
                        .scrollTransition(.interactive.threshold(.visible(0.95)), axis: .horizontal) { view, phase in
                            view.opacity(1 - min(0.65, abs(phase.value)))
                        }
                }
            }
            .padding(.horizontal, margin)
        }
        .scrollTargetBehavior(SlotSnap(slot: slot))
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Int.self) { Int(($0.contentOffset.x / slot).rounded()) } action: { middle = $1 }
        // The first layout, a new size, or a piece added or removed.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.width } action: { _, _ in centre() }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { swiped = true }
            guard phase == .idle, swiped else { return }
            swiped = false
            if options.indices.contains(middle), options[middle].id != current { onPick(options[middle]) }
        }
        .sensoryFeedback(.selection, trigger: middle)
        // A swipe under way is over: the piece it was heading for may have moved.
        .onChange(of: options.map(\.id)) { swiped = false; centre() }
        .onChange(of: current) {
            swiped = false
            withAnimation(.smooth(duration: 0.35)) { centre() }
        }
    }

    private func centre() {
        guard let i = options.firstIndex(where: { $0.id == current }) else { return }
        position.scrollTo(x: CGFloat(i) * slot)
    }
}

/// Stops with a piece in the middle. Every slot is the same width and the row is padded to centre the first.
nonisolated struct SlotSnap: ScrollTargetBehavior {
    let slot: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.x = (target.rect.minX / slot).rounded() * slot
    }
}

/// One swipeable row of the open closet. The centred piece is the one you wear.
struct RackRow: View {
    let category: Category
    let options: [Item]
    let current: Item?
    /// Nil hides the Keep button.
    let kept: Bool?
    let onPick: (Item) -> Void
    let onKeep: () -> Void
    let onAdd: () -> Void
    private var hangs: Bool { category.hangs }
    private var railTop: CGFloat { category == .bottom ? 6 : 18 }

    var body: some View {
        GeometryReader { g in
            let slot = g.size.width * 0.58
            ZStack(alignment: .top) {
                if hangs { Rail().padding(.top, railTop) } else { Shelf() }
                if options.isEmpty {
                    AddSlot(title: "Add \(category.addPhrase)", action: onAdd)
                        .frame(width: slot)
                        .padding(.top, hangs ? railTop + 18 : 20)
                        .padding(.bottom, 12)
                } else {
                    Carousel(options: options, current: current?.id, slot: slot, margin: (g.size.width - slot) / 2, onPick: onPick) { item in
                        piece(item).frame(width: slot, height: g.size.height)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(category.singular)
                    .accessibilityValue(current?.name ?? "None")
                    .accessibilityAdjustableAction { step($0) }
                }
            }
            .overlay(alignment: .bottomTrailing) { if let kept, current != nil { keepButton(kept) } }
        }
    }

    private func piece(_ item: Item) -> some View {
        VStack(spacing: hangs ? -13 : 0) {
            if hangs { Hanger().frame(width: 92, height: 36) }
            Garment(item: item, alignment: hangs ? .top : .bottom)
        }
        .padding(.top, hangs ? railTop - 3 : 20)
        .padding(.bottom, 8)
        .padding(.horizontal, 6)
    }

    private func keepButton(_ on: Bool) -> some View {
        Button(action: onKeep) {
            Label(on ? "Kept" : "Keep", systemImage: on ? "pin.fill" : "pin")
                .font(.dm(12, .semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .foregroundStyle(on ? Color.cream : Color.walnut)
                .background(on ? Color.walnut : Color.cream, in: Capsule())
                .frame(minHeight: Height.tap)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 10)
        .padding(.bottom, 2)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.impact(weight: .light), trigger: on)
        .accessibilityLabel("Keep \(current?.name.lowercasedFirst ?? "")")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func step(_ direction: AccessibilityAdjustmentDirection) {
        guard let i = options.firstIndex(where: { $0.id == current?.id }) else {
            if let first = options.first { onPick(first) }
            return
        }
        let next = i + (direction == .increment ? 1 : -1)
        if options.indices.contains(next) { onPick(options[next]) }
    }
}

/// Under the rack: switch to a dress, or add a jacket and a bag. Only shows what the person owns.
struct ExtrasStrip: View {
    let outfit: [Category: Item]
    let choices: [Item]
    let onDress: () -> Void
    let onPick: (Item) -> Void
    let onLeaveOut: (Category) -> Void

    /// What is on shows as its picture alone.
    private(set) var isNarrow = false
    var narrow: Self { var s = self; s.isNarrow = true; return s }
    private var dress: Bool { has(.dress) && (has(.top) || has(.bottom)) }
    private var extras: [Category] { Category.extras.filter(has) }
    var isEmpty: Bool { !dress && extras.isEmpty }

    private func has(_ c: Category) -> Bool { outfit[c] != nil || choices.contains { $0.category == c } }

    var body: some View {
        if !isEmpty {
            HStack(spacing: 8) {
                if dress {
                    let on = outfit[.dress] != nil
                    Button(action: onDress) {
                        Text("Dress").modifier(StripPill(on: on))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(on ? "Switches to a top and bottom" : "Switches to a dress")
                }
                ForEach(extras) { menu($0) }
            }
        }
    }

    private func menu(_ c: Category) -> some View {
        let current = outfit[c]
        return Menu {
            Picker(c.singular, selection: Binding { current?.id } set: { id in
                if let item = choices.first(where: { $0.id == id }) { onPick(item) } else { onLeaveOut(c) }
            }) {
                Text("No \(c.singular.lowercased())").tag(UUID?.none)
                ForEach(choices.filter { $0.category == c || $0.id == current?.id }) { Text($0.name).tag(Optional($0.id)) }
            }
        } label: {
            HStack(spacing: 6) {
                let ui = current.flatMap { ItemImages.image(for: $0) }
                if let ui {
                    Image(uiImage: ui).resizable().scaledToFit().frame(width: 28, height: 32)
                } else if !isNarrow {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                }
                if !isNarrow || ui == nil { Text(c.singular) }
            }
            .modifier(StripPill(on: false))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.singular)
        .accessibilityValue(current?.name ?? "None")
    }
}

private struct StripPill: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content
            .font(.dm(14, .semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: Height.tap)
            .foregroundStyle(on ? Color.cream : Color.walnut)
            .background(on ? Color.walnut : Color.beige.opacity(0.6), in: Capsule())
            .contentShape(.capsule)
    }
}

/// The next seven days. Tap one to plan it on the rack.
struct WeekPlanner: View {
    let items: [Item]
    let plans: [Plan]
    let wears: [Wear]
    let today: [Category: Item]
    let onOpen: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(WeatherStore.self) private var weather
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScreenHeader(title: "Your week", subtitle: "Tap a day to plan or log it") {
                Button("Done") { dismiss() }.buttonStyle(.pill)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(-2..<7, id: \.self) { i in
                        row(Calendar.current.date(byAdding: .day, value: i, to: Date.now.startOfDay)!, i)
                    }
                    Button("Edit campus week") { editing = true }.buttonStyle(.outline).padding(.vertical, 16)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .background(Color.cream)
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $editing) {
            ScrollView {
                VStack(spacing: 14) {
                    ScreenHeader(title: "Campus week") { Button("Done") { editing = false }.buttonStyle(.pill) }
                    DressCodeEditor()
                }
                .padding(20)
                .padding(.top, 4)
            }
            .background(Color.cream)
        }
    }

    private func row(_ day: Date, _ i: Int) -> some View {
        let isToday = i == 0, isPast = i < 0, key = Plan.key(day), worn = isPast ? wears.filter { $0.day == key } : []
        // A uniform day with an outfit logged wasn't one.
        let code = isPast && !worn.isEmpty ? .free : DressCode.of(day, in: codesRaw)
        let planned = plans.first { Calendar.current.isDate($0.day, inSameDayAs: day) }?.pieces(from: items) ?? []
        let pieces = isPast ? (worn.last?.itemIDs ?? []).compactMap { id in items.first { $0.id == id } }
            : isToday && !today.isEmpty ? Category.allCases.compactMap { today[$0] } : planned
        let title = code == .uniform ? "Uniform day" : isPast && worn.isEmpty ? "What did you wear?" : pieces.isEmpty ? (isPast ? "Pieces deleted" : "CLO will pick") : shortName(pieces)
        let detail = isPast ? (worn.count > 1 ? "Worn, and \(worn.count - 1) more" : worn.count == 1 ? "Worn" : code == .uniform ? "Nothing to log" : "Tap to log it")
            : code == .uniform ? "Nothing to pick" : code.title
        return Button { onOpen(day); dismiss() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.abbreviated).day())).font(.dm(15, .semibold)).foregroundStyle(isPast ? Color.oak : Color.ink)
                    if let w = weather.on(day) {
                        Label("\(Int(w.tempC.rounded()))°", systemImage: w.symbol).font(.dm(13)).foregroundStyle(Color.oak)
                    }
                }
                .frame(width: 66, alignment: .leading)
                Group {
                    if code == .uniform {
                        RoundedRectangle(cornerRadius: Radius.card).fill(Color.beige.opacity(0.7))
                            .overlay { Image(systemName: "person.crop.rectangle").foregroundStyle(Color.oak) }
                    } else if pieces.isEmpty {
                        RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.tan, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                            .overlay { Image(systemName: "plus").foregroundStyle(Color.oak) }
                    } else {
                        Cabinet(radius: Radius.card) {
                            HStack(spacing: 2) { ForEach(pieces) { Garment(item: $0) } }.padding(5).padding(.top, 7)
                        }
                    }
                }
                .frame(width: 136, height: 82)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.dm(15, .semibold)).lineLimit(2)
                    Text(detail).font(.dm(13)).foregroundStyle(Color.oak)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.4)).frame(height: 1) }
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())), \(title), \(detail)")
    }
}

struct WeatherChip: View {
    @Environment(WeatherStore.self) private var weather
    let day: Date

    var body: some View {
        let w = weather.on(day)
        Menu {
            Section("Next days") {
                ForEach(1..<7, id: \.self) { i in
                    let d = Calendar.current.date(byAdding: .day, value: i, to: Date.now.startOfDay)!
                    if let f = weather.days[Plan.key(d)] {
                        Label("\(d.formatted(.dateTime.weekday(.abbreviated)))  \(Int(f.tempC.rounded()))°\(f.rainLikely ? " · Rain likely" : "")", systemImage: f.symbol)
                    }
                }
            }
            Button { Task { await weather.refresh(askForLocation: true) } } label: {
                Label("Use my location", image: "icon-location")
            }
            Picker("Weather", selection: Bindable(weather).mode) {
                ForEach(WeatherStore.Mode.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: w?.symbol ?? "cloud.sun").font(.system(size: 17, weight: .medium))
                Text(w?.degrees ?? (weather.loading ? "…" : "Set weather"))
            }
            .font(.dm(16, .semibold))
            .foregroundStyle(Color.walnut)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: Height.tap, minHeight: Height.tap, alignment: .trailing)
            .contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .accessibilityLabel("Weather: \(w?.summary ?? "not set"). Change")
    }
}
