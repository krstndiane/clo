import SwiftData
import SwiftUI

struct LooksGrid: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \Look.saved, order: .reverse) private var looks: [Look]
    @Query private var items: [Item]
    @Query private var plans: [Plan]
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
                    Button("Go to Today") { app.showToday() }
                        .buttonStyle(.outline).frame(maxWidth: 220).padding(.top, 6)
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 16) {
                        ForEach(looks) { look in
                            let pieces = look.pieces(from: items)
                            Button { open = look } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Cabinet(radius: 16) { MiniLook(pieces: pieces) }.frame(height: 226).padding(.bottom, 5)
                                    Text(shortName(pieces)).font(.dm(15, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                                    status(LookStatus(look, pieces: pieces, plans: plans))
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove", systemImage: "trash", role: .destructive) { remove(look) }
                            }
                        }
                        AddSlot(title: "Make one\non Today") { app.showToday() }
                            .frame(height: 226)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .padding(.vertical, 4)
                }
                // Room for the cabinet shadows.
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .padding(.horizontal, -20)
                .scrollIndicators(.hidden)
            }
        }
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .sheet(item: $open) { look in
            LookSheet(look: look, pieces: look.pieces(from: items)) { remove(look) }
        }
    }

    @ViewBuilder
    private func status(_ s: LookStatus) -> some View {
        switch s {
        case .planned(let day):
            Text("Planned \(Calendar.current.isDateInToday(day) ? "today" : day.formatted(.dateTime.weekday(.abbreviated)))")
                .font(.dm(12, .semibold))
                .foregroundStyle(Color.cream)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Color.walnut, in: Capsule())
        case .worn(let day):
            Text("Worn \(day.daysAgo)").font(.dm(13)).foregroundStyle(Color.oak).lineLimit(1)
        case .saved(let day):
            Text("Saved \(day.formatted(.dateTime.month(.abbreviated).day()))").font(.dm(13)).foregroundStyle(Color.oak)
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

/// "Blue oxford and wide denim". Shoes and bags are left out to keep it short.
func shortName(_ pieces: [Item]) -> String {
    pieces.filter(\.category.hangs).prefix(2).enumerated().map { $0 == 0 ? $1.name : $1.name.lowercasedFirst }.joined(separator: " and ")
}

extension Date {
    /// "today", "yesterday", "3 days ago". Counts calendar days, not hours.
    var daysAgo: String {
        let f = RelativeDateTimeFormatter()
        f.dateTimeStyle = .named
        return f.localizedString(from: DateComponents(day: Calendar.current.dateComponents([.day], from: Date.now.startOfDay, to: startOfDay).day))
    }
}

/// What to say under a look: the next plan, else the last day all of it was worn, else when it was saved.
enum LookStatus: Equatable {
    case planned(Date), worn(Date), saved(Date)

    init(_ look: Look, pieces: [Item], plans: [Plan], today: Date = Date.now.startOfDay) {
        let next = plans.filter { $0.day >= today && Set($0.itemIDs) == Set(look.itemIDs) }.map(\.day).min()
        let worn = pieces.compactMap { $0.lastWorn?.startOfDay }
        if let next {
            self = .planned(next)
        } else if let day = worn.first, worn.count == pieces.count, worn.allSatisfy({ $0 == day }) {
            self = .worn(day)
        } else {
            self = .saved(look.saved)
        }
    }
}

/// An outfit laid out small. A jacket hangs behind on the left, shoes sit bottom right and a bag bottom left.
struct MiniLook: View {
    let pieces: [Item]
    var body: some View {
        let jacket = piece(.jacket), bag = piece(.bag), shoes = piece(.shoes), dress = piece(.dress)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            VStack(spacing: -h * 0.03) {
                if let dress {
                    Garment(item: dress)
                } else {
                    if let top = piece(.top) { Garment(item: top, alignment: .bottom) }
                    if let bottom = piece(.bottom) { Garment(item: bottom, alignment: .top) }
                }
            }
            .padding(.leading, w * (jacket == nil ? 0.08 : 0.24))
            .padding(.trailing, w * (jacket == nil ? 0.08 : 0.02))
            .padding(.top, h * 0.09)
            .padding(.bottom, h * 0.05)
            .background(alignment: .topLeading) {
                if let jacket {
                    Garment(item: jacket, alignment: .top)
                        .frame(width: w * 0.52, height: h * 0.5)
                        .padding(.top, h * 0.1)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let shoes {
                    Garment(item: shoes, alignment: .bottomTrailing)
                        .frame(width: w * 0.4, height: h * 0.18)
                        .padding(.trailing, w * 0.06).padding(.bottom, h * 0.04)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let bag {
                    Garment(item: bag, alignment: .bottomLeading)
                        .frame(width: w * 0.3, height: h * 0.26)
                        .padding(.leading, w * 0.05).padding(.bottom, h * 0.04)
                }
            }
        }
    }

    private func piece(_ c: Category) -> Item? { pieces.first { $0.category == c } }
}

/// 4:5 image of a look on wood, for sharing and posting.
@MainActor
func renderLook(_ pieces: [Item], scale: CGFloat = 2.7) -> UIImage? {
    let card = Cabinet(radius: 0) { MiniLook(pieces: pieces).padding(.horizontal, 20) }
        .overlay(alignment: .bottomLeading) {
            Text("CLO").font(.dm(14, .light)).tracking(6).foregroundStyle(Color.walnut).padding(14)
        }
        .frame(width: 400, height: 500)
    let r = ImageRenderer(content: card)
    r.scale = scale
    return r.uiImage
}

struct LookSheet: View {
    let look: Look
    let pieces: [Item]
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @AppStorage(Choice.key) private var choice = Choice()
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
                choice = Choice(wearing: pieces)
                app.showToday()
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
                .foregroundStyle(Color.danger)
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
