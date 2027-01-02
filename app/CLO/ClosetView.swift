import SwiftData
import SwiftUI

struct ClosetView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Item.added) private var items: [Item]
    @Query private var looks: [Look]
    @AppStorage("closet.showLooks") private var showLooks = false
    @State private var filter: Category?
    @State private var open: Item?
    /// The pieces not worn lately, instead of a kind.
    @State private var resting = false
    @State private var glowing: Set<UUID> = []
    @State private var toast: Toast?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "My closet", subtitle: "\(items.count) \(items.count == 1 ? "piece" : "pieces") · \(looks.count) \(looks.count == 1 ? "look" : "looks")")
            Picker("Show", selection: $showLooks) {
                Text("Pieces").tag(false)
                Text("Looks").tag(true)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            if showLooks {
                LooksGrid()
            } else {
                pieces
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color.cream)
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .animation(.smooth, value: filter)
        .animation(.smooth, value: resting)
        .animation(.smooth, value: glowing)
        .onChange(of: app.adding.arrived, initial: true) { welcome() }
        .animation(.smooth, value: showLooks)
        .sheet(item: $open) { ItemSheet(item: $0) }
    }

    /// Shows what was just added, then lets it be.
    private func welcome() {
        let new = app.adding.arrived
        guard !new.isEmpty else { return }
        app.adding.arrived = []
        (showLooks, filter, resting, glowing) = (false, nil, false, new)
        toast = Toast(text: "\(new.count) \(new.count == 1 ? "piece" : "pieces") added.")
        Task {
            try? await Task.sleep(for: .seconds(3))
            if glowing == new { glowing = [] }
        }
    }

    /// Longest since worn first. Hidden while it would be the whole closet.
    private var waiting: [Item] {
        let rested = items.filter { ($0.lastWorn ?? .distantPast) < Date.now.addingTimeInterval(-14 * 86_400) }
        return rested.count == items.count ? [] : rested.sorted { ($0.lastWorn ?? .distantPast) < ($1.lastWorn ?? .distantPast) }
    }

    @ViewBuilder
    private var pieces: some View {
        let waiting = waiting
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "All", selected: filter == nil && !resting) { (filter, resting) = (nil, false) }
                ForEach(shelves) { c in
                    Chip(title: "\(c.rawValue) \(items.count { $0.category == c })", selected: filter == c) { (filter, resting) = (c, false) }
                }
                if !waiting.isEmpty { Chip(title: "Not worn lately \(waiting.count)", selected: resting) { (filter, resting) = (nil, true) } }
            }
        }
        if !app.adding.isEmpty { unfinished }
        if items.isEmpty {
            Cabinet { empty }
        } else if resting, !waiting.isEmpty {
            PieceGrid(items: waiting, onTap: { open = $0 })
        } else if let filter {
            PieceGrid(items: items.filter { $0.category == filter }, category: filter, onTap: { open = $0 }, onAdd: { app.add(filter) })
        } else {
            if items.count < 9, app.adding.isEmpty { progress }
            Cabinet(lit: false) {
                ScrollViewReader { reader in ScrollView {
                    VStack(spacing: 0) {
                        ForEach(shelves) { c in
                            ShelfRow(items: items.filter { $0.category == c }, category: c, glowing: glowing, onTap: { open = $0 }, onAdd: { app.add(c) }).id(c)
                        }
                        if let missing { AddSlot(title: "Add \(missing.phrase)") { app.add(missing.first) }.frame(height: 62).padding(14) }
                    }
                    .padding(.top, 6)
                }
                .scrollIndicators(.hidden)
                .onChange(of: glowing, initial: true) {
                    let shelf = shelves.first { c in items.contains { $0.category == c && glowing.contains($0.id) } }
                    if let shelf { withAnimation(.smooth) { reader.scrollTo(shelf, anchor: .center) } }
                } }
            }
        }
    }

    /// The three every outfit needs, then the others once there is one.
    private var shelves: [Category] {
        Category.allCases.filter { c in Category.core.contains(c) || items.contains { $0.category == c } }
    }

    /// "a dress, jacket or bag", for the kinds not owned yet.
    private var missing: (first: Category?, phrase: String)? {
        let kinds = Category.allCases.filter { !shelves.contains($0) }
        guard let first = kinds.first else { return nil }
        let words = kinds.map { $0.singular.lowercased() }
        let list = words.count == 1 ? words[0] : words.dropLast().joined(separator: ", ") + " or " + words.last!
        return (kinds.count == 1 ? first : nil, "a " + list)
    }

    private var progress: some View {
        let left = 9 - items.count
        return banner("plus.circle.fill") { app.add() } label: {
            Text("Add \(left) more \(left == 1 ? "piece" : "pieces") for better ideas").font(.dm(14, .semibold))
            ProgressView(value: Double(items.count), total: 9).tint(.oak)
        }
    }

    /// Photos left in the Add sheet.
    private var unfinished: some View {
        let n = app.adding.list.count
        return banner("chevron.right.circle.fill") { app.add() } label: {
            Text("Continue adding").font(.dm(14, .semibold))
            if n > 0 { Text("\(n) \(n == 1 ? "piece" : "pieces") to check").font(.dm(13)).foregroundStyle(Color.oak) }
        }
    }

    private func banner<L: View>(_ symbol: String, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6, content: label).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Color.walnut)
            }
            .padding(12)
            .background(Color.beige.opacity(0.7), in: RoundedRectangle(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text("Your closet is empty").font(.dm(20, .semibold)).foregroundStyle(Color.walnut)
            Text("Add a top, a bottom and shoes to get your first outfit.")
                .font(.dm(15)).multilineTextAlignment(.center)
            Button("Add your first piece") { app.add() }.buttonStyle(.filled)
        }
        .padding(24)
        .background(Color.cream, in: .rect(cornerRadius: Radius.sheet))
        .padding(24)
    }
}

/// One category, two across, with names. The cabinet is only as tall as its shelves.
struct PieceGrid: View {
    let items: [Item]
    /// Nil for a mix of kinds, which has no slot to add one.
    var category: Category?
    let onTap: (Item) -> Void
    var onAdd: () -> Void = {}
    private let row: CGFloat = 200

    var body: some View {
        let rows = (items.count + (category == nil ? 1 : 2)) / 2
        GeometryReader { g in
            Cabinet {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { r in
                            HStack(spacing: 0) {
                                cell(r * 2)
                                cell(r * 2 + 1)
                            }
                            .frame(height: row)
                            .overlay(alignment: .bottom) { if r < rows - 1 { Shelf().frame(height: 8) } }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(height: min(CGFloat(rows) * row, g.size.height))
        }
    }

    @ViewBuilder
    private func cell(_ i: Int) -> some View {
        if i < items.count {
            Button { onTap(items[i]) } label: {
                VStack(spacing: 6) {
                    Garment(item: items[i], alignment: .bottom)
                    Text(items[i].name).font(.dm(13, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.top, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(items[i].name)
        } else if i == items.count, let category {
            AddSlot(title: "Add \(category.addPhrase)", action: onAdd).padding(18)
        } else {
            Color.clear
        }
    }
}

/// One lit section: rail + hangers for clothes, a plain shelf for shoes and bags.
struct ShelfRow: View {
    let items: [Item]
    let category: Category
    /// Just added, so they light up.
    var glowing: Set<UUID> = []
    let onTap: (Item) -> Void
    let onAdd: () -> Void

    private var hangs: Bool { category.hangs }

    var body: some View {
        ZStack(alignment: .top) {
            LightStrip(inset: 14)
            if hangs { Rail().padding(.horizontal, 10).padding(.top, 24) }
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) { row.padding(.horizontal, 12) }
                    .onChange(of: glowing, initial: true) {
                        if let new = items.last(where: { glowing.contains($0.id) }) { withAnimation(.smooth) { reader.scrollTo(new.id, anchor: .center) } }
                    }
            }
            .padding(.top, hangs ? 20 : 26)
        }
        .frame(height: hangs ? 160 : 112, alignment: .top)
        .overlay(alignment: .bottom) { Shelf() }
    }

    private var row: some View {
        HStack(alignment: hangs ? .top : .bottom, spacing: 6) {
            ForEach(items) { item in
                Button { onTap(item) } label: {
                    Group {
                        // The rail is 4 below the top of the row.
                        if hangs { HungItem(item: item).padding(.top, 4) } else { Garment(item: item, alignment: .bottom) }
                    }
                    .frame(width: 94, height: hangs ? 128 : 74)
                    .contentShape(.rect)
                    .background {
                        if glowing.contains(item.id) {
                            RoundedRectangle(cornerRadius: Radius.card).fill(Color.warmLight.opacity(0.35))
                                .stroke(Color.warmLight, lineWidth: 2)
                                .shadow(color: .warmLight, radius: 8)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
            }
            if items.isEmpty {
                AddSlot(title: "Add \(category.addPhrase)", action: onAdd)
                    .frame(width: 150, height: 70)
                .padding(.top, hangs ? 30 : 0)
            }
        }
        .frame(height: hangs ? 132 : 74, alignment: hangs ? .top : .bottom)
    }
}

struct TagFields: View {
    @Binding var name: String
    @Binding var category: Category
    @Binding var color: String
    @Binding var warmth: Warmth
    @Binding var closed: Bool
    @Binding var campusOK: Bool

    private var columns: [GridItem] { [GridItem(.flexible(), spacing: 8), GridItem(.flexible())] }

    var body: some View {
        VStack(spacing: 4) {
            LazyVGrid(columns: columns, spacing: 8) {
                card("Name") { TextField("Name", text: $name) }
                picker("Color", value: color.isEmpty ? "Pick one" : color, dot: Tone.parse(color).first?.color) {
                    Picker("Color", selection: $color) {
                        // "Cream, black" and anything typed before the list stays.
                        if !Tone.all.contains(where: { $0.name == color }) { Text(color.isEmpty ? "Not set" : color).tag(color) }
                        ForEach(Tone.all) { t in
                            Label { Text(t.name) } icon: { Image(uiImage: t.swatch) }.tag(t.name)
                        }
                    }
                }
                picker("Category", value: category.singular) {
                    Picker("Category", selection: $category) {
                        ForEach(Category.allCases) { Text($0.singular).tag($0) }
                    }
                }
                picker("Warmth", value: warmth.rawValue) {
                    Picker("Warmth", selection: $warmth) {
                        ForEach(Warmth.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }
            if category == .shoes { Toggle("Closed shoes", isOn: $closed).frame(minHeight: 46) }
            Toggle("OK for campus", isOn: $campusOK).frame(minHeight: 46)
        }
        .font(.dm(15, .medium))
        .tint(.oak)
    }

    private func picker<C: View>(_ label: String, value: String, dot: Color? = nil, @ViewBuilder _ options: () -> C) -> some View {
        Menu(content: options) {
            card(label) {
                HStack {
                    if let dot { Circle().fill(dot).stroke(Color.tan, lineWidth: 1).frame(width: 14, height: 14) }
                    Text(value).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private func card<C: View>(_ label: String, @ViewBuilder _ control: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.dm(12, .medium)).foregroundStyle(Color.oak)
            control().font(.dm(15, .semibold)).foregroundStyle(Color.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.card))
    }
}

struct ItemSheet: View {
    @Bindable var item: Item
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \Look.saved, order: .reverse) private var looks: [Look]
    @Query private var items: [Item]
    @Query private var clashes: [Clash]
    @AppStorage(Choice.key) private var choice = Choice()
    @State private var confirmDelete = false
    @State private var look: Look?

    private var wornText: String {
        guard let last = item.lastWorn else { return "Not worn yet" }
        let times = item.wornCount == 1 ? "once" : "\(item.wornCount) times"
        return "Worn \(times), last \(last.formatted(.relative(presentation: .named)))"
    }

    private var skipped: [(clash: Clash, other: Item)] {
        clashes.filter { $0.pair.has(item.id) }.compactMap { c in
            let id = c.pair.other(than: item.id)
            return items.first { $0.id == id }.map { (c, $0) }
        }
    }

    var body: some View {
        let mine = looks.filter { $0.itemIDs.contains(item.id) }
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(title: item.name.isEmpty ? item.category.singular : item.name, subtitle: wornText) {
                        Button("Done") { dismiss() }.buttonStyle(.pill)
                    }
                    Cabinet { Garment(item: item).padding(.horizontal, 40).padding(.top, 28).padding(.bottom, 20) }
                        .frame(height: 250)
                    TagFields(name: $item.name, category: $item.category, color: $item.color, warmth: $item.warmth, closed: $item.closed, campusOK: $item.campusOK)
                    if !mine.isEmpty {
                        Text("Looks with this piece").font(.dm(15, .semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(mine) { l in
                                    let pieces = l.pieces(from: items)
                                    Button { look = l } label: {
                                        Cabinet(radius: Radius.card) { MiniLook(pieces: pieces) }.frame(width: 104, height: 136)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(names(pieces))
                                }
                            }
                        }
                        .scrollClipDisabled()
                    }
                    if !skipped.isEmpty {
                        Text("Never suggested with").font(.dm(15, .semibold))
                        VStack(spacing: 0) {
                            ForEach(skipped, id: \.clash.id) { clash, other in
                                HStack(spacing: 12) {
                                    Garment(item: other).frame(width: 40, height: 44)
                                    Text(other.name).font(.dm(15, .medium)).lineLimit(1)
                                    Spacer(minLength: 0)
                                    Button("Allow") { withAnimation(.smooth) { context.delete(clash) } }
                                        .buttonStyle(.pill)
                                        .accessibilityLabel("Allow with \(other.name.lowercasedFirst)")
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 10) {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Text("Delete")
                        .font(.cloButton)
                        .foregroundStyle(Color.danger)
                        .padding(.horizontal, 24)
                        .frame(minHeight: Height.button)
                        .background(Color.dangerSoft, in: RoundedRectangle(cornerRadius: Radius.button))
                }
                .buttonStyle(.plain)
                Button("Build today around this") {
                    choice.keep(item.category, item.id)
                    app.showToday()
                    dismiss()
                }
                .buttonStyle(.filled)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Color.cream)
        .confirmationDialog("Delete \(item.name.lowercasedFirst)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                for c in clashes where c.pair.has(item.id) { context.delete(c) }
                context.delete(item)
            }
        } message: {
            Text("Saved looks keep the other pieces.")
        }
        .sheet(item: $look) { l in
            LookSheet(look: l, pieces: l.pieces(from: items)) { context.delete(l) }
        }
        // A look opened from here can send the person to Today.
        .onChange(of: app.screen) { dismiss() }
    }
}
