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
    @AppStorage("today.day") private var day = ""
    @AppStorage("today.shuffles") private var shuffles = 0
    /// Pieces swiped to but not kept, so letting go of Keep doesn't change the outfit.
    @AppStorage("today.picks") private var picksRaw = ""
    @AppStorage(Kept.key) private var keptRaw = ""
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard
    @State private var planPicks: [Category: UUID] = [:]
    @State private var planShuffle = 0
    @State private var history: [[Category: UUID]] = []
    @State private var anyway = false
    @State private var planning = false
    @State private var toast: Toast?

    private var today: Date { Date.now.startOfDay }
    private var selected: Date { app.rackDay }
    private var isToday: Bool { Calendar.current.isDate(selected, inSameDayAs: .now) }
    private var code: DressCode { anyway ? .free : DressCode.of(selected, in: codesRaw) }
    private var plan: Plan? { plans.first { Calendar.current.isDate($0.day, inSameDayAs: selected) } }
    /// Skips pieces that were deleted, moved to another category or aren't allowed today.
    private var kept: [Category: UUID] {
        let choices = Stylist.allowed(items, code: code)
        return Kept.decode(keptRaw).filter { c, id in choices.contains { $0.id == id && $0.category == c } }
    }
    private var canShuffle: Bool {
        let kept = kept, choices = Stylist.allowed(items, code: code)
        return Category.allCases.contains { c in (!isToday || kept[c] == nil) && choices.count { $0.category == c } > 1 }
    }
    private var dayWeather: Weather? { weather.on(selected) }

    private var outfit: [Category: Item] {
        if isToday {
            let fixed = Kept.decode(picksRaw).merging(kept) { _, k in k }
            return Stylist.pick(items, weather: dayWeather, kept: fixed, shuffle: shuffles, day: day, today: today, code: code)
        }
        if code == .uniform { return [:] }
        var out = suggestion(planShuffle)
        // A planned piece shows even if the dress code would skip it.
        for item in plan?.pieces(from: items) ?? [] { out[item.category] = item }
        for (c, id) in planPicks { if let item = items.first(where: { $0.id == id }) { out[c] = item } }
        return out
    }

    private func suggestion(_ shuffle: Int) -> [Category: Item] {
        Stylist.pick(items, weather: dayWeather, kept: [:], shuffle: shuffle, day: Plan.key(selected), today: today, code: code)
    }

    var body: some View {
        let outfit = outfit
        VStack(alignment: .leading, spacing: 12) {
            header
            Cabinet {
                if code == .uniform { uniform } else { rack(outfit) }
            }
            if code != .uniform {
                caption(outfit)
                if outfit.isEmpty {
                    Button("Add your first piece") { app.add() }.buttonStyle(.filled)
                } else {
                    actions(outfit)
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
        .onChange(of: selected) {
            planShuffle = 0
            planPicks = [:]
            anyway = false
        }
        .task { await weather.refresh() }
        .sheet(isPresented: $planning) {
            WeekPlanner(items: items, plans: plans, today: isToday ? outfit : [:]) { app.rackDay = $0 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: shuffles + planShuffle)
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            if !isToday {
                RoundIcon(systemName: "chevron.left", label: "Back to today") { app.rackDay = today }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.wide)))
                    .font(.dm(30, .bold, relativeTo: .largeTitle)).foregroundStyle(Color.walnut)
                    .accessibilityAddTraits(.isHeader)
                Text("\(selected.formatted(isToday ? .dateTime.weekday(.abbreviated).month(.abbreviated).day() : .dateTime.month(.abbreviated).day())) · \(code.title)")
                    .font(.dm(13, .medium)).foregroundStyle(Color.oak)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            WeatherChip(day: selected)
            if isToday { RoundIcon(systemName: "calendar", label: "Plan your week") { planning = true } }
        }
    }

    private func rack(_ outfit: [Category: Item]) -> some View {
        let choices = Stylist.allowed(items, code: code)
        return GeometryReader { g in
            VStack(spacing: 0) {
                ForEach(Category.allCases) { c in
                    RackRow(category: c,
                            options: options(c, from: choices, current: outfit[c]),
                            current: outfit[c],
                            kept: isToday ? kept[c] != nil : nil,
                            onPick: { choose($0, over: outfit) },
                            onKeep: { toggleKeep(c, outfit) },
                            onAdd: { app.add(c) })
                        .frame(height: g.size.height * (c == .top ? 0.42 : c == .bottom ? 0.385 : 0.195))
                }
            }
        }
    }

    private func options(_ c: Category, from choices: [Item], current: Item?) -> [Item] {
        let mine = choices.filter { $0.category == c }
        guard let current, !mine.contains(where: { $0.id == current.id }) else { return mine }
        return [current] + mine
    }

    private var uniform: some View {
        VStack(spacing: 8) {
            Text("Uniform day").font(.cloHeading).foregroundStyle(Color.walnut)
            Text("Nothing to pick. Enjoy the easy morning.").font(.dm(15)).multilineTextAlignment(.center)
            Button("Pick an outfit anyway") { withAnimation(.smooth) { anyway = true } }
                .buttonStyle(.pill)
                .padding(.top, 6)
        }
        .padding(24)
        .background(Color.cream, in: .rect(cornerRadius: Radius.sheet))
        .padding(24)
    }

    private func caption(_ outfit: [Category: Item]) -> some View {
        let pieces = Category.allCases.compactMap { outfit[$0] }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if pieces.isEmpty {
                    Text("Add a top, a bottom and shoes").font(.dm(17, .semibold))
                    Text("Your first outfit is three pieces away.").font(.dm(14)).foregroundStyle(Color.oak)
                } else {
                    Text(!isToday && plan != nil && planPicks.isEmpty ? "Planned for \(selected.formatted(.dateTime.weekday(.wide)))."
                         : Stylist.reason(outfit, weather: dayWeather, today: today, code: code))
                        .font(.dm(17, .semibold)).foregroundStyle(Color.walnut)
                    Text(names(pieces)).font(.dm(14)).foregroundStyle(Color.oak)
                }
            }
            // One line keeps the rack from resizing when Undo appears.
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isToday, !history.isEmpty {
                RoundIcon(systemName: "arrow.uturn.backward", label: "Previous outfit") { goBack() }
                    .transition(.scale.combined(with: .opacity))
            }
            if isToday, !pieces.isEmpty {
                RoundIcon(image: Image(isSaved(outfit) ? "icon-saved-fill" : "icon-saved"), label: isSaved(outfit) ? "Remove from looks" : "Save this look") {
                    toggleSave(outfit)
                }
            }
        }
    }

    private func actions(_ outfit: [Category: Item]) -> some View {
        let worn = !outfit.isEmpty && outfit.values.allSatisfy { ($0.lastWorn ?? .distantPast) >= today }
        return HStack(spacing: 10) {
            Button { shuffle(outfit) } label: { Label("Shuffle", image: "icon-shuffle") }
                .buttonStyle(.outline)
                .containerRelativeFrame(.horizontal) { w, _ in (w - 50) * 0.4 }
                .disabled(!canShuffle)
            if isToday {
                Button { wear(outfit) } label: {
                    if worn { Label("Worn today", systemImage: "checkmark") } else { Text("Wear this") }
                }
                .buttonStyle(.filled)
                .disabled(worn)
                .opacity(worn ? 0.7 : 1)
            } else if let plan, planPicks.isEmpty {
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

    // MARK: Actions

    private func rollDay() {
        let key = Plan.key(.now)
        if selected < today { app.rackDay = today }
        guard day != key else { return }
        day = key
        shuffles = 0
        keptRaw = ""
        picksRaw = ""
        history = []
        if let plan = plans.first(where: { Calendar.current.isDateInToday($0.day) }) {
            keptRaw = Kept.encode(ids(Dictionary(plan.pieces(from: items).map { ($0.category, $0) }, uniquingKeysWith: { a, _ in a })))
        }
    }

    private func ids(_ outfit: [Category: Item]) -> [Category: UUID] { outfit.mapValues(\.id) }

    /// Skips shuffles that would land on the outfit already showing.
    private func shuffle(_ outfit: [Category: Item]) {
        let before = ids(outfit)
        withAnimation(.smooth(duration: 0.35)) {
            if isToday {
                picksRaw = ""
                for _ in 0..<12 {
                    shuffles += 1
                    if ids(self.outfit) != before { history.append(before); break }
                }
            } else {
                for _ in 0..<12 {
                    planShuffle += 1
                    let next = ids(suggestion(planShuffle))
                    if next != before { planPicks = next; break }
                }
            }
        }
    }

    private func choose(_ item: Item, over outfit: [Category: Item]) {
        guard outfit[item.category]?.id != item.id else { return }
        guard isToday else { planPicks[item.category] = item.id; return }
        withAnimation(.smooth) { history.append(ids(outfit)) }
        pin(item.category, item.id)
    }

    /// Shows a piece today without changing whether that row is kept.
    private func pin(_ c: Category, _ id: UUID) {
        var k = kept, p = Kept.decode(picksRaw)
        if k[c] != nil { k[c] = id; keptRaw = Kept.encode(k) } else { p[c] = id; picksRaw = Kept.encode(p) }
    }

    private func toggleKeep(_ c: Category, _ outfit: [Category: Item]) {
        guard let id = outfit[c]?.id else { return }
        var k = kept, p = Kept.decode(picksRaw)
        if k[c] == nil { k[c] = id; p[c] = nil } else { k[c] = nil; p[c] = id }
        keptRaw = Kept.encode(k)
        picksRaw = Kept.encode(p)
    }

    private func goBack() {
        withAnimation(.smooth(duration: 0.35)) {
            guard let last = history.popLast() else { return }
            for (c, id) in last { pin(c, id) }
        }
    }

    private func savePlan(_ outfit: [Category: Item]) {
        if let plan { context.delete(plan) }
        context.insert(Plan(day: selected, itemIDs: Category.allCases.compactMap { outfit[$0]?.id }))
        planPicks = [:]
        toast = Toast(text: "Planned for \(selected.formatted(.dateTime.weekday(.wide))).")
    }

    private func wear(_ outfit: [Category: Item]) {
        let before = outfit.values.map { ($0, $0.lastWorn, $0.wornCount) }
        for item in outfit.values {
            item.lastWorn = .now
            item.wornCount += 1
        }
        toast = Toast(text: "Have a good day.") {
            for (item, last, count) in before {
                item.lastWorn = last
                item.wornCount = count
            }
        }
    }

    private func isSaved(_ outfit: [Category: Item]) -> Bool {
        let ids = Set(outfit.values.map(\.id))
        return !ids.isEmpty && looks.contains { Set($0.itemIDs) == ids }
    }

    private func toggleSave(_ outfit: [Category: Item]) {
        let ids = Category.allCases.compactMap { outfit[$0]?.id }
        guard !ids.isEmpty else { return }
        if let existing = looks.first(where: { Set($0.itemIDs) == Set(ids) }) {
            context.delete(existing)
            toast = Toast(text: "Removed from looks.")
        } else {
            context.insert(Look(itemIDs: ids))
            toast = Toast(text: "Saved to Looks in your closet.")
        }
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
    @State private var centred: UUID?

    init(category: Category, options: [Item], current: Item?, kept: Bool?,
         onPick: @escaping (Item) -> Void, onKeep: @escaping () -> Void, onAdd: @escaping () -> Void) {
        self.category = category
        self.options = options
        self.current = current
        self.kept = kept
        self.onPick = onPick
        self.onKeep = onKeep
        self.onAdd = onAdd
        _centred = State(initialValue: current?.id)
    }

    private var hangs: Bool { category != .shoes }
    private var railTop: CGFloat { category == .top ? 18 : 6 }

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
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(options) { item in
                                piece(item)
                                    .frame(width: slot, height: g.size.height)
                                    .contentShape(.rect)
                                    .onTapGesture { onPick(item) }
                                    .scrollTransition(.interactive.threshold(.visible(0.95)), axis: .horizontal) { view, phase in
                                        view.opacity(1 - min(0.65, abs(phase.value)))
                                    }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, (g.size.width - slot) / 2, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $centred, anchor: .center)
                    .scrollIndicators(.hidden)
                    .onScrollPhaseChange { _, phase in
                        if phase == .idle, let item = options.first(where: { $0.id == centred }), item.id != current?.id { onPick(item) }
                    }
                    .sensoryFeedback(.selection, trigger: centred)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(category.singular)
                    .accessibilityValue(current?.name ?? "None")
                    .accessibilityAdjustableAction { step($0) }
                }
            }
            .overlay(alignment: .bottomTrailing) { if let kept, current != nil { keepButton(kept) } }
        }
        .onChange(of: current?.id) { _, id in withAnimation(.smooth(duration: 0.35)) { centred = id } }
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
        guard let i = options.firstIndex(where: { $0.id == current?.id }) else { return }
        let next = i + (direction == .increment ? 1 : -1)
        if options.indices.contains(next) { onPick(options[next]) }
    }
}

/// The next seven days. Tap one to plan it on the rack.
struct WeekPlanner: View {
    let items: [Item]
    let plans: [Plan]
    let today: [Category: Item]
    let onOpen: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(WeatherStore.self) private var weather
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScreenHeader(title: "Your week", subtitle: "Tap a day to plan it yourself") {
                Button("Done") { dismiss() }.buttonStyle(.pill)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        row(Calendar.current.date(byAdding: .day, value: i, to: Date.now.startOfDay)!, isToday: i == 0)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .background(Color.cream)
        .presentationDragIndicator(.visible)
    }

    private func row(_ day: Date, isToday: Bool) -> some View {
        let code = DressCode.of(day, in: codesRaw)
        let planned = plans.first { Calendar.current.isDate($0.day, inSameDayAs: day) }?.pieces(from: items) ?? []
        let pieces = isToday && !today.isEmpty ? Category.allCases.compactMap { today[$0] } : planned
        let title = code == .uniform ? "Uniform day" : pieces.isEmpty ? "CLO will pick" : shortName(pieces)
        return Button { onOpen(day); dismiss() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.abbreviated).day())).font(.dm(15, .semibold))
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
                    Text(code == .uniform ? "Nothing to pick" : code.title).font(.dm(13)).foregroundStyle(Color.oak)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.4)).frame(height: 1) }
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())), \(title), \(code.title)")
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
            HStack(spacing: 5) {
                Image(systemName: w?.symbol ?? "cloud.sun")
                if let w {
                    Text("\(Int(w.tempC.rounded()))°" + (w.rainText.map { " · \($0.replacing("Rain at", with: "Rain"))" } ?? ""))
                } else {
                    Text(weather.loading ? "…" : "Set weather")
                }
            }
            .font(.dm(13, .semibold))
            .foregroundStyle(Color.walnut)
            .padding(.horizontal, 13)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: Height.tap)
            .background(Color.beige, in: Capsule())
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .accessibilityLabel("Weather: \(w?.summary ?? "not set"). Change")
    }
}
