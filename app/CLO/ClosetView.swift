import SwiftData
import SwiftUI

struct ClosetView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Item.added) private var items: [Item]
    @Query private var looks: [Look]
    @AppStorage("closet.showLooks") private var showLooks = false
    @State private var filter: Category?
    @State private var open: Item?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "My closet", subtitle: "\(items.count) \(items.count == 1 ? "piece" : "pieces") · \(looks.count) \(looks.count == 1 ? "look" : "looks")") {
                RoundIcon(image: Image("icon-add"), label: "Add a piece") { app.add(filter) }
            }
            Picker("Show", selection: $showLooks) {
                Text("Pieces").tag(false)
                Text("Looks").tag(true)
            }
            .pickerStyle(.segmented)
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
        .animation(.smooth, value: filter)
        .animation(.smooth, value: showLooks)
        .sheet(item: $open) { ItemSheet(item: $0) }
    }

    @ViewBuilder
    private var pieces: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: "All", selected: filter == nil) { filter = nil }
                    ForEach(Category.allCases) { c in
                        Chip(title: "\(c.rawValue) \(items.count { $0.category == c })", selected: filter == c) { filter = c }
                    }
                }
            }
            Cabinet {
                if items.isEmpty {
                    empty
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            if let filter {
                                let mine = items.filter { $0.category == filter }
                                if mine.isEmpty {
                                    ShelfRow(items: [], category: filter, scrolls: false, onTap: { _ in }, onAdd: { app.add(filter) })
                                }
                                ForEach(Array(stride(from: 0, to: mine.count, by: 3)), id: \.self) { i in
                                    ShelfRow(items: Array(mine[i..<min(i + 3, mine.count)]), category: filter, scrolls: false, onTap: { open = $0 }, onAdd: { app.add(filter) })
                                }
                            } else {
                                ForEach(Category.allCases) { c in
                                    ShelfRow(items: items.filter { $0.category == c }, category: c, scrolls: true, onTap: { open = $0 }, onAdd: { app.add(c) })
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                    .scrollIndicators(.hidden)
                }
            }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("Your closet is empty.").font(.dm(20, .semibold)).foregroundStyle(Color.cream)
            Text("Add a top, a bottom and shoes to get your first outfit.")
                .font(.dm(15)).foregroundStyle(Color.beige).multilineTextAlignment(.center)
            Button("Add your first piece") { app.add() }
                .buttonStyle(.filledLight)
                .frame(maxWidth: 260)
        }
        .padding(30)
    }
}

/// One lit section: rail + hangers for tops and bottoms, a plain shelf for shoes.
struct ShelfRow: View {
    let items: [Item]
    let category: Category
    let scrolls: Bool
    let onTap: (Item) -> Void
    let onAdd: () -> Void

    private var hangs: Bool { category != .shoes }

    var body: some View {
        ZStack(alignment: .top) {
            LightStrip(inset: 14)
            if hangs { Rail().padding(.horizontal, 10).padding(.top, 24) }
            Group {
                if scrolls {
                    ScrollView(.horizontal, showsIndicators: false) { row.padding(.horizontal, 12) }
                } else {
                    row.frame(maxWidth: .infinity)
                }
            }
            .padding(.top, hangs ? 16 : 30)
        }
        .frame(height: hangs ? 176 : 130, alignment: .top)
        .overlay(alignment: .bottom) { Shelf() }
    }

    private var row: some View {
        HStack(alignment: hangs ? .top : .bottom, spacing: 6) {
            ForEach(items) { item in
                Button { onTap(item) } label: {
                    VStack(spacing: 0) {
                        if hangs { Hanger().frame(width: 48, height: 22) }
                        Garment(item: item, alignment: hangs ? .top : .bottom)
                            .frame(width: 92, height: hangs ? 124 : 80)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
            }
            if items.isEmpty {
                Button(action: onAdd) {
                    Label("Add \(category.addPhrase)", systemImage: "plus")
                        .font(.dm(14, .medium))
                        .foregroundStyle(Color.cream.opacity(0.9))
                        .frame(width: 150, height: 70)
                        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.cream.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                }
                .padding(.top, hangs ? 30 : 0)
            }
        }
        .frame(height: hangs ? 148 : 84, alignment: hangs ? .top : .bottom)
    }
}

struct TagFields: View {
    @Binding var name: String
    @Binding var category: Category
    @Binding var color: String
    @Binding var warmth: Warmth
    @Binding var closed: Bool
    @Binding var campusOK: Bool

    var body: some View {
        VStack(spacing: 0) {
            row("Name") {
                TextField("Name", text: $name).multilineTextAlignment(.trailing).font(.dm(16, .medium))
            }
            row("Category") {
                Picker("Category", selection: $category) {
                    ForEach(Category.allCases) { Text($0.singular).tag($0) }
                }
            }
            row("Color") {
                TextField("Color", text: $color).multilineTextAlignment(.trailing).font(.dm(16, .medium))
            }
            row("Warmth") {
                Picker("Warmth", selection: $warmth) {
                    ForEach(Warmth.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if category == .shoes {
                row("Closed shoes") { Toggle("Closed shoes", isOn: $closed).labelsHidden().tint(.oak) }
            }
            row("OK for campus") { Toggle("OK for campus", isOn: $campusOK).labelsHidden().tint(.oak) }
        }
        .pickerStyle(.menu)
    }

    private func row<C: View>(_ label: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack {
            Text(label).font(.dm(15)).foregroundStyle(Color.oak)
            Spacer(minLength: 16)
            control()
        }
        .frame(minHeight: 50)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.5)).frame(height: 1) }
    }
}

struct ItemSheet: View {
    @Bindable var item: Item
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage(Kept.key) private var keptRaw = ""
    @State private var confirmDelete = false

    private var wornText: String {
        guard let last = item.lastWorn else { return "Not worn yet." }
        let times = item.wornCount == 1 ? "once" : "\(item.wornCount) times"
        return "Worn \(times). Last worn \(last.formatted(.relative(presentation: .named)))."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Cabinet { Garment(item: item).padding(.horizontal, 40).padding(.vertical, 32) }
                        .frame(height: 300)
                    TagFields(name: $item.name, category: $item.category, color: $item.color, warmth: $item.warmth, closed: $item.closed, campusOK: $item.campusOK)
                    Text(wornText).font(.dm(14)).foregroundStyle(Color.oak)
                    Button {
                        var k = Kept.decode(keptRaw)
                        k[item.category] = item.id
                        keptRaw = Kept.encode(k)
                        app.screen = .today
                        dismiss()
                    } label: { Label("Build today around this", systemImage: "pin") }
                    .buttonStyle(.filled)
                    Button("Delete from closet", role: .destructive) { confirmDelete = true }
                        .font(.dm(16, .medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(20)
            }
            .background(Color.cream)
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete \(item.name.lowercasedFirst)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    context.delete(item)
                }
            } message: {
                Text("Saved looks keep the other pieces.")
            }
        }
    }
}
