import SwiftData
import SwiftUI

struct LooksGrid: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \Look.saved, order: .reverse) private var looks: [Look]
    @Query private var items: [Item]
    @State private var open: Look?
    @State private var toast: Toast?

    var body: some View {
        Group {
            if looks.isEmpty {
                VStack(spacing: 12) {
                    Image("icon-saved").resizable().frame(width: 30, height: 30).foregroundStyle(Color.tan)
                    Text("No saved looks yet").font(.dm(18, .semibold))
                    Text("Tap the bookmark on Today to keep an outfit you like.")
                        .font(.dm(15)).foregroundStyle(Color.oak).multilineTextAlignment(.center)
                    Button("Go to Today") { app.screen = .today }
                        .buttonStyle(.outline).frame(maxWidth: 220).padding(.top, 6)
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 16) {
                        ForEach(looks) { look in
                            let pieces = look.pieces(from: items)
                            Button { open = look } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Cabinet(radius: 14) { MiniLook(pieces: pieces) }.frame(height: 210)
                                    Text(names(pieces)).font(.dm(13, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(look.saved, format: .dateTime.month().day()).font(.dm(12)).foregroundStyle(Color.oak)
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove", systemImage: "trash", role: .destructive) { remove(look) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
        }
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .sheet(item: $open) { look in
            LookSheet(look: look, pieces: look.pieces(from: items)) { remove(look) }
        }
    }

    /// Undo instead of a confirm alert.
    private func remove(_ look: Look) {
        let ids = look.itemIDs, saved = look.saved
        context.delete(look)
        toast = Toast(text: "Look removed.") {
            let back = Look(itemIDs: ids)
            back.saved = saved
            context.insert(back)
        }
    }
}

func names(_ pieces: [Item]) -> String {
    pieces.enumerated().map { $0 == 0 ? $1.name : $1.name.lowercasedFirst }.joined(separator: ", ")
}

struct MiniLook: View {
    let pieces: [Item]
    var body: some View {
        let top = pieces.first { $0.category == .top }
        let bottom = pieces.first { $0.category == .bottom }
        let shoes = pieces.first { $0.category == .shoes }
        VStack(spacing: -10) {
            if let top { Garment(item: top, alignment: .bottom) }
            if let bottom { Garment(item: bottom, alignment: .top) }
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 22)
        .overlay(alignment: .bottomTrailing) {
            if let shoes { Garment(item: shoes, alignment: .bottom).frame(width: 56, height: 34).padding(.trailing, 12).padding(.bottom, 14) }
        }
        .overlay(alignment: .bottom) { Shelf().frame(height: 8) }
    }
}

/// 4:5 image of a look on wood, for sharing and posting.
@MainActor
func renderLook(_ pieces: [Item]) -> UIImage? {
    let card = Cabinet(radius: 0) { MiniLook(pieces: pieces).padding(.horizontal, 30).padding(.vertical, 10) }
        .overlay(alignment: .bottomLeading) {
            Text("CLO").font(.dm(14, .light)).tracking(6).foregroundStyle(Color.cream.opacity(0.8)).padding(14)
        }
        .frame(width: 400, height: 500)
    let r = ImageRenderer(content: card)
    r.scale = 2.7
    return r.uiImage
}

struct LookSheet: View {
    let look: Look
    let pieces: [Item]
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage(Kept.key) private var keptRaw = ""
    @AppStorage("today.day") private var day = ""
    @State private var planning = false
    @State private var planDay = Date.now.startOfDay
    @State private var posting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Cabinet { MiniLook(pieces: pieces).padding(.horizontal, 30) }
            Text(names(pieces)).font(.dm(17, .semibold))
            if pieces.count < look.itemIDs.count {
                Text("A piece from this look was deleted.").font(.dm(14)).foregroundStyle(Color.oak)
            }
            Button {
                keptRaw = Kept.encode(Dictionary(pieces.map { ($0.category, $0.id) }, uniquingKeysWith: { a, _ in a }))
                app.screen = .today
                dismiss()
            } label: { Label("Wear this today", image: "icon-closet") }
            .buttonStyle(.filled)
            .disabled(pieces.isEmpty)
            HStack(spacing: 10) {
                Button { planning = true } label: { Label("Plan", systemImage: "calendar") }
                    .buttonStyle(.outline)
                if let image = renderLook(pieces) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview(names(pieces), image: Image(uiImage: image))) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.outline)
                }
                Button { posting = true } label: { Label("Post", image: "icon-community") }
                    .buttonStyle(.outline)
            }
            Button("Remove from looks", role: .destructive) { dismiss(); onRemove() }
                .font(.dm(16, .medium))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(20)
        .background(Color.cream)
        .presentationDetents([.large])
        .sheet(isPresented: $planning) {
            VStack(spacing: 16) {
                Text("Plan this look").font(.dm(22, .bold)).foregroundStyle(Color.walnut)
                DatePicker("Day", selection: $planDay, in: Date.now.startOfDay..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(.walnut)
                Button("Plan for \(planDay.formatted(.dateTime.weekday(.wide).month().day()))") {
                    let existing = try? context.fetch(FetchDescriptor<Plan>()).filter { Calendar.current.isDate($0.day, inSameDayAs: planDay) }
                    existing?.forEach(context.delete)
                    context.insert(Plan(day: planDay, itemIDs: pieces.map(\.id)))
                    if Calendar.current.isDateInToday(planDay) { day = "" }  // re-read on Today
                    planning = false
                    dismiss()
                }
                .buttonStyle(.filled)
            }
            .padding(20)
            .presentationDetents([.large])
            .background(Color.cream)
        }
        .sheet(isPresented: $posting) { Composer(pieces: pieces) }
    }
}
