import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(WeatherStore.self) private var weather
    @Query(sort: \Item.added) private var items: [Item]
    @Query private var looks: [Look]
    @Query private var plans: [Plan]
    @AppStorage("today.day") private var day = ""
    @AppStorage("today.shuffles") private var shuffles = 0
    @AppStorage(Kept.key) private var keptRaw = ""
    @AppStorage(DressCode.key) private var codesRaw = DressCode.standard
    @State private var selected = Date.now.startOfDay
    @State private var planShuffle = 0
    @State private var anyway = false
    @State private var editing: Category?
    @State private var toast: Toast?

    private var today: Date { Date.now.startOfDay }
    private var isToday: Bool { Calendar.current.isDate(selected, inSameDayAs: .now) }
    private var code: DressCode { anyway ? .free : DressCode.of(selected, in: codesRaw) }
    private var plan: Plan? { plans.first { Calendar.current.isDate($0.day, inSameDayAs: selected) } }
    private var kept: [Category: UUID] { Kept.decode(keptRaw) }
    private var dayWeather: Weather? { weather.on(selected) }

    private var outfit: [Category: Item] {
        if isToday {
            return Stylist.pick(items, weather: dayWeather, kept: kept, shuffle: shuffles, day: day, today: today, code: code)
        }
        if let plan {
            return Dictionary(plan.pieces(from: items).map { ($0.category, $0) }, uniquingKeysWith: { a, _ in a })
        }
        return Stylist.pick(items, weather: dayWeather, kept: [:], shuffle: planShuffle, day: Plan.key(selected), today: today, code: code)
    }

    var body: some View {
        let outfit = outfit
        VStack(alignment: .leading, spacing: 12) {
            header
            WeekStrip(selected: $selected, planned: Set(plans.map { Plan.key($0.day) }))
            Cabinet {
                if code == .uniform {
                    uniform
                } else {
                    OutfitRack(outfit: outfit, kept: isToday ? Set(kept.keys) : [], onTap: { editing = $0 }, onAdd: { app.add($0) })
                }
            }
            .gesture(DragGesture(minimumDistance: 24).onEnded { v in
                if abs(v.translation.width) > 70, abs(v.translation.width) > abs(v.translation.height) { shuffle() }
            })
            .accessibilityAction(named: "Shuffle") { shuffle() }
            if code != .uniform {
                caption(outfit)
                if isToday, items.count < 9 { progress }
                actions(outfit)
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
        .onChange(of: selected) { planShuffle = 0; anyway = false }
        .task { await weather.refresh() }
        .sheet(item: $editing) { cat in
            SwapSheet(category: cat, current: outfit[cat], options: items.filter { $0.category == cat },
                      isKept: isToday ? kept[cat] != nil : plan != nil,
                      keepTitle: isToday ? "Keep" : "Plan",
                      onPick: { pick($0, outfit: outfit) },
                      onRelease: isToday && kept[cat] != nil ? { release(cat) } : nil)
                .presentationDetents([.height(320)])
        }
        .sensoryFeedback(.selection, trigger: shuffles + planShuffle)
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? greeting : "Planning ahead").font(.dm(13, .medium)).foregroundStyle(Color.oak)
                Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.wide)))
                    .font(.dm(32, .bold, relativeTo: .largeTitle)).foregroundStyle(Color.walnut)
                Label(code == .free ? "Free dress" : code.title, systemImage: code == .uniform ? "person.crop.rectangle" : "building.columns")
                    .font(.dm(13, .medium)).foregroundStyle(Color.oak)
            }
            Spacer()
            WeatherChip(day: selected)
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case ..<12: "Good morning"
        case ..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private var uniform: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.crop.rectangle").font(.system(size: 36, weight: .light)).foregroundStyle(Color.warmLight)
            Text("Uniform day").font(.dm(22, .semibold)).foregroundStyle(Color.cream)
            Text("Nothing to pick. Enjoy the easy morning.").font(.dm(15)).foregroundStyle(Color.beige)
            Button("Pick an outfit anyway") { withAnimation(.smooth) { anyway = true } }
                .font(.dm(15, .semibold))
                .foregroundStyle(Color.cream)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .overlay(Capsule().strokeBorder(Color.cream.opacity(0.6)))
                .padding(.top, 6)
        }
        .padding(24)
    }

    @ViewBuilder
    private func caption(_ outfit: [Category: Item]) -> some View {
        let pieces = Category.allCases.compactMap { outfit[$0] }
        VStack(alignment: .leading, spacing: 3) {
            if pieces.isEmpty {
                Text("Add a top, a bottom and shoes").font(.dm(17, .semibold))
                Text("Your first outfit is three pieces away.").font(.dm(14)).foregroundStyle(Color.oak)
            } else {
                Text(names(pieces))
                    .font(.dm(17, .semibold))
                    .lineLimit(2)
                Text(!isToday && plan != nil ? "Planned for \(selected.formatted(.dateTime.weekday(.wide)))."
                     : Stylist.reason(outfit, weather: dayWeather, today: today, code: code))
                    .font(.dm(14)).foregroundStyle(Color.oak)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var progress: some View {
        let thin = Category.allCases.min { a, b in items.count { $0.category == a } < items.count { $0.category == b } }
        return Button { app.add(thin) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Add \(9 - items.count) more pieces for better ideas").font(.dm(14, .semibold))
                    ProgressView(value: Double(items.count), total: 9).tint(.oak)
                }
                Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundStyle(Color.walnut)
            }
            .padding(12)
            .background(Color.beige.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func actions(_ outfit: [Category: Item]) -> some View {
        let worn = !outfit.isEmpty && outfit.values.allSatisfy { ($0.lastWorn ?? .distantPast) >= today }
        return HStack(spacing: 10) {
            if isToday {
                RoundIcon(systemName: "arrow.uturn.backward", label: "Previous outfit") {
                    withAnimation(.smooth(duration: 0.35)) { shuffles = max(0, shuffles - 1) }
                }
                .disabled(shuffles == 0)
                .opacity(shuffles == 0 ? 0.4 : 1)
                RoundIcon(image: Image(isSaved(outfit) ? "icon-saved-fill" : "icon-saved"), label: isSaved(outfit) ? "Remove from looks" : "Save this look") {
                    toggleSave(outfit)
                }
                Button(action: shuffle) { Label("Shuffle", image: "icon-shuffle") }
                    .buttonStyle(.outline)
                    .disabled(outfit.isEmpty)
                Button { wear(outfit) } label: {
                    Label {
                        Text(worn ? "Worn" : "Wear")
                    } icon: {
                        worn ? Image(systemName: "checkmark") : Image("icon-closet")
                    }
                }
                .buttonStyle(.filled)
                .disabled(outfit.isEmpty || worn)
                .opacity(worn ? 0.7 : 1)
            } else {
                Button(action: shuffle) { Label("Shuffle", image: "icon-shuffle") }
                    .buttonStyle(.outline)
                    .disabled(outfit.isEmpty)
                if let plan {
                    Button { context.delete(plan); toast = Toast(text: "Plan cleared.") } label: { Label("Clear plan", systemImage: "xmark") }
                        .buttonStyle(.filled)
                } else {
                    Button { savePlan(outfit) } label: { Label("Plan this", systemImage: "calendar.badge.plus") }
                        .buttonStyle(.filled)
                        .disabled(outfit.isEmpty)
                }
            }
        }
    }

    // MARK: Actions

    private func rollDay() {
        let key = Plan.key(.now)
        guard day != key else { return }
        day = key
        shuffles = 0
        keptRaw = ""
        if let plan = plans.first(where: { Calendar.current.isDateInToday($0.day) }) {
            let ids = plan.pieces(from: items).map { ($0.category, $0.id) }
            keptRaw = Kept.encode(Dictionary(ids, uniquingKeysWith: { a, _ in a }))
        }
    }

    private func shuffle() {
        withAnimation(.smooth(duration: 0.35)) {
            if isToday {
                shuffles += 1
            } else {
                if let plan { context.delete(plan) }
                planShuffle += 1
            }
        }
    }

    private func pick(_ item: Item, outfit: [Category: Item]) {
        if isToday {
            var k = kept
            k[item.category] = item.id
            withAnimation(.smooth) { keptRaw = Kept.encode(k) }
        } else {
            var o = outfit
            o[item.category] = item
            withAnimation(.smooth) { savePlan(o) }
        }
    }

    private func release(_ c: Category) {
        var k = kept
        k[c] = nil
        withAnimation(.smooth) { keptRaw = Kept.encode(k) }
    }

    private func savePlan(_ outfit: [Category: Item]) {
        if let plan { context.delete(plan) }
        context.insert(Plan(day: selected, itemIDs: Category.allCases.compactMap { outfit[$0]?.id }))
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

struct WeekStrip: View {
    @Binding var selected: Date
    let planned: Set<String>

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                let d = Calendar.current.date(byAdding: .day, value: i, to: Date.now.startOfDay)!
                let on = Calendar.current.isDate(d, inSameDayAs: selected)
                Button { selected = d } label: {
                    VStack(spacing: 4) {
                        Text(i == 0 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.dm(11, .medium))
                            .foregroundStyle(on ? Color.walnut : Color.oak)
                        Text(d.formatted(.dateTime.day()))
                            .font(.dm(15, .semibold))
                            .frame(width: 34, height: 34)
                            .foregroundStyle(on ? Color.cream : Color.ink)
                            .background(on ? Color.walnut : Color.clear, in: Circle())
                        Circle().fill(planned.contains(Plan.key(d)) ? Color.oak : .clear).frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).month().day()) + (planned.contains(Plan.key(d)) ? ", planned" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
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
                    Text("\(Int(w.tempC.rounded()))°" + (w.rainText.map { " · \($0)" } ?? ""))
                } else {
                    Text(weather.loading ? "…" : "Set weather")
                }
            }
            .font(.dm(13, .semibold))
            .foregroundStyle(Color.walnut)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Color.beige.opacity(0.7), in: Capsule())
        }
        .accessibilityLabel("Weather: \(w?.summary ?? "not set"). Change")
    }
}

/// Top on a hanger, bottom under it, shoes on the shelf. Layout follows the branding mock.
struct OutfitRack: View {
    let outfit: [Category: Item]
    let kept: Set<Category>
    let onTap: (Category) -> Void
    let onAdd: (Category) -> Void

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Rail().frame(width: w - 36).position(x: w / 2, y: 30)
                Shelf().frame(width: w).position(x: w / 2, y: h - 14)
                if outfit[.top] != nil {
                    Hanger().frame(width: 74, height: 30).position(x: w / 2, y: 40)
                }
                slot(.top, size: CGSize(width: w * 0.66, height: h * 0.40), center: CGPoint(x: w / 2, y: 54 + h * 0.20), align: .top)
                slot(.bottom, size: CGSize(width: w * 0.52, height: h * 0.42), center: CGPoint(x: w * 0.46, y: h * 0.70 - 6), align: .top)
                slot(.shoes, size: CGSize(width: w * 0.36, height: h * 0.15), center: CGPoint(x: w * 0.76, y: h - 20 - h * 0.075), align: .bottom)
            }
        }
    }

    @ViewBuilder
    private func slot(_ c: Category, size: CGSize, center: CGPoint, align: Alignment) -> some View {
        Group {
            if let item = outfit[c] {
                Button { onTap(c) } label: {
                    Garment(item: item, alignment: align)
                        .overlay(alignment: align == .top ? .topTrailing : .topLeading) {
                            if kept.contains(c) { KeptBadge() }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.name)\(kept.contains(c) ? ", kept" : "")")
                .accessibilityHint("Keep it or swap it")
                .id(item.id)
                .transition(.opacity.combined(with: .scale(0.94, anchor: align == .top ? .top : .bottom)))
            } else {
                Button { onAdd(c) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("Add \(c.addPhrase)").font(.dm(14, .medium))
                    }
                    .foregroundStyle(Color.cream.opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.cream.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                    .padding(6)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: size.width, height: size.height)
        .position(center)
    }
}

struct KeptBadge: View {
    var body: some View {
        Label("Kept", systemImage: "pin.fill")
            .font(.dm(12, .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(Color.walnut)
            .background(Color.cream, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
    }
}

struct SwapSheet: View {
    let category: Category
    let current: Item?
    let options: [Item]
    let isKept: Bool
    let keepTitle: String
    let onPick: (Item) -> Void
    let onRelease: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(category.rawValue).font(.dm(22, .bold)).foregroundStyle(Color.walnut)
                Spacer()
                Text("Tap one to \(keepTitle.lowercased()) it").font(.dm(14)).foregroundStyle(Color.oak)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(options) { item in
                        Button { onPick(item); dismiss() } label: {
                            VStack(spacing: 6) {
                                Garment(item: item)
                                    .padding(10)
                                    .frame(width: 104, height: 124)
                                    .background(Color.beige, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(item.id == current?.id ? Color.oak : .clear, lineWidth: 2))
                                Text(item.name).font(.dm(13)).lineLimit(1).frame(width: 104)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.id == current?.id ? .isSelected : [])
                    }
                }
            }
            if let onRelease {
                Button("Let CLO pick again") { onRelease(); dismiss() }.buttonStyle(.outline)
            } else if let current, !isKept || keepTitle == "Keep" {
                Button("\(keepTitle) the \(current.name.lowercasedFirst)") { onPick(current); dismiss() }.buttonStyle(.filled)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
    }
}
