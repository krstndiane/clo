import PhotosUI
import SwiftData
import SwiftUI

struct Draft: Identifiable {
    let id = UUID()
    var source: Data
    var result: Tagger.Result?
    var failed = false
    var useCutout = true
    var name = ""
    /// Nil until guessed or chosen; the row asks for it.
    var category: Category?
    var color = ""
    var warmth = Warmth.medium
    var closed = true
    var campusOK = true

    var imageData: Data? {
        guard let result else { return nil }
        return useCutout ? (result.cutout ?? result.original) : result.original
    }
    var ready: Bool { result != nil && category != nil }
}

struct AddView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Store.self) private var store
    @Query private var items: [Item]
    @State private var picks: [PhotosPickerItem] = []
    @State private var drafts: [Draft] = []
    @State private var showCamera = false
    @State private var editing: Draft.ID?
    @State private var paywall = false
    @State private var toast: Toast?

    private var spotsLeft: Int { Store.freeLimit - items.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Add pieces",
                         subtitle: drafts.isEmpty ? "One piece per photo, on a plain background." : "Check each one, then add.") {
                if drafts.contains(where: \.ready) {
                    Button("Add all") { addAll() }
                        .font(.dm(15, .semibold))
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .foregroundStyle(Color.cream)
                        .background(Color.walnut, in: Capsule())
                }
            }
            if drafts.isEmpty { landing } else { review }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color.cream)
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .animation(.smooth, value: drafts.map(\.id))
        .onChange(of: picks) { _, new in
            guard !new.isEmpty else { return }
            picks = []
            for p in new {
                Task {
                    if let data = try? await p.loadTransferable(type: Data.self) { await analyze(data) }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { data in Task { await analyze(data) } }.ignoresSafeArea()
        }
        .sheet(item: Binding { editing.flatMap { id in drafts.first { $0.id == id } } } set: { editing = $0?.id }) { d in
            if let i = drafts.firstIndex(where: { $0.id == d.id }) {
                DraftDetail(draft: $drafts[i])
            }
        }
        .sheet(isPresented: $paywall) { Paywall(reason: .limit) }
    }

    // MARK: Landing

    private var landing: some View {
        VStack(spacing: 14) {
            Cabinet {
                VStack(spacing: 10) {
                    Hanger().frame(width: 90, height: 38).opacity(0.9)
                    Text("Lay it flat or hang it up.\nNatural light works best.")
                        .font(.dm(15)).multilineTextAlignment(.center).foregroundStyle(Color.beige)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { Brackets().padding(22) }
            }
            if let c = app.addCategory {
                Label("Adding \(c.addPhrase)", systemImage: "tag").font(.dm(14, .medium)).foregroundStyle(Color.oak)
            }
            if !store.isPremium, spotsLeft <= 5 {
                Button { paywall = true } label: {
                    Text(spotsLeft > 0 ? "\(spotsLeft) free spots left. See Premium" : "Your free closet is full. See Premium")
                        .font(.dm(14, .medium))
                }
            }
            if store.canAdd(count: items.count) {
                Button { showCamera = true } label: { Label("Take a photo", image: "icon-camera") }
                    .buttonStyle(.filled)
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                PhotosPicker(selection: $picks, maxSelectionCount: store.isPremium ? 20 : max(1, min(20, spotsLeft)), matching: .images) {
                    Label("Choose from photos", image: "icon-photos")
                }
                .buttonStyle(.outline)
            } else {
                Button("See Premium") { paywall = true }.buttonStyle(.filled)
            }
            Text("Photos stay on this phone.").font(.dm(13)).foregroundStyle(Color.oak).frame(maxWidth: .infinity)
        }
    }

    // MARK: Review list

    private var review: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($drafts) { $d in
                        DraftRow(draft: $d,
                                 onOpen: { editing = d.id },
                                 onRetry: { retry(d.id) },
                                 onRemove: { drafts.removeAll { $0.id == d.id } },
                                 onAdd: { add(d.id) })
                    }
                }
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 10) {
                PhotosPicker(selection: $picks, maxSelectionCount: 20, matching: .images) {
                    Label("More photos", systemImage: "plus")
                }
                .buttonStyle(.outline)
                Button("Discard all") { drafts = [] }.buttonStyle(.outline)
            }
        }
    }

    // MARK: Work

    private func analyze(_ data: Data) async {
        var d = Draft(source: data)
        d.category = app.addCategory
        drafts.append(d)
        await run(d.id)
    }

    private func retry(_ id: Draft.ID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[i].result = nil
        drafts[i].failed = false
        Task { await run(id) }
    }

    private func run(_ id: Draft.ID) async {
        guard let source = drafts.first(where: { $0.id == id })?.source else { return }
        let result = await Task.detached(priority: .userInitiated) { Tagger.analyze(source) }.value
        guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }
        guard let result else { drafts[i].failed = true; return }
        drafts[i].result = result
        if let c = result.category { drafts[i].category = c }
        if let color = result.color { drafts[i].color = color }
        if let closed = result.closed { drafts[i].closed = closed }
        if drafts[i].name.isEmpty, let c = drafts[i].category {
            drafts[i].name = "\(drafts[i].color.isEmpty ? "New" : drafts[i].color) \(c == .shoes ? "shoes" : c.singular.lowercased())"
        }
    }

    @discardableResult
    private func add(_ id: Draft.ID) -> Bool {
        guard let i = drafts.firstIndex(where: { $0.id == id }), drafts[i].ready, let data = drafts[i].imageData,
              let category = drafts[i].category else { return false }
        guard store.canAdd(count: items.count) else { paywall = true; return false }
        let d = drafts[i]
        let item = Item(name: d.name.isEmpty ? category.singular : d.name, category: category, color: d.color,
                        warmth: d.warmth, closed: d.closed, imageData: data)
        item.campusOK = d.campusOK
        context.insert(item)
        drafts.remove(at: i)
        if drafts.isEmpty {
            app.addCategory = nil
            toast = Toast(text: "Added to your closet.")
        }
        return true
    }

    private func addAll() {
        var added = 0
        for id in drafts.filter(\.ready).map(\.id) {
            guard add(id) else { break }
            added += 1
        }
        if added > 0 { toast = Toast(text: added == 1 ? "1 piece added." : "\(added) pieces added.") }
    }
}

struct DraftRow: View {
    @Binding var draft: Draft
    let onOpen: () -> Void
    let onRetry: () -> Void
    let onRemove: () -> Void
    let onAdd: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onOpen) {
                Cabinet(radius: 10) {
                    if let data = draft.imageData, let ui = UIImage(data: data) {
                        Image(uiImage: ui).resizable().scaledToFit().padding(8)
                            .shadow(color: .black.opacity(0.3), radius: 4, y: 4)
                    } else if draft.failed {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.cream)
                    } else {
                        ProgressView().tint(.cream)
                    }
                }
                .frame(width: 96, height: 118)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit details")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Name", text: $draft.name).font(.dm(16, .semibold))
                    Button(role: .destructive, action: onRemove) { Image(systemName: "trash").frame(width: 36, height: 36) }
                        .foregroundStyle(Color.oak)
                        .accessibilityLabel("Remove")
                }
                Menu {
                    Picker("Category", selection: $draft.category) {
                        ForEach(Category.allCases) { Text($0.singular).tag(Optional($0)) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(draft.category?.singular ?? "Select category")
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10))
                    }
                    .font(.dm(14, .medium))
                    .foregroundStyle(draft.category == nil ? Color.red : Color.walnut)
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(Color.beige.opacity(0.7), in: Capsule())
                }
                if draft.failed {
                    Text("Couldn't read this photo.").font(.dm(13)).foregroundStyle(.red)
                } else if draft.result != nil, draft.result?.cutout == nil {
                    Text("Background kept. Tap Retry or use a plainer photo.").font(.dm(12)).foregroundStyle(Color.oak)
                }
                HStack(spacing: 8) {
                    Button(action: onRetry) { Label("Retry", systemImage: "arrow.clockwise") }
                        .font(.dm(14, .medium))
                        .padding(.horizontal, 10).frame(minHeight: 34)
                        .overlay(Capsule().strokeBorder(Color.tan))
                        .disabled(draft.result == nil && !draft.failed)
                    Button(action: onAdd) { Label("Add", systemImage: "checkmark") }
                        .font(.dm(14, .semibold))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(Color.cream)
                        .background(draft.ready ? Color.walnut : Color.tan, in: Capsule())
                        .disabled(!draft.ready)
                }
            }
        }
        .padding(10)
        .background(Color.beige.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: draft.category) {
            if draft.name.isEmpty, let c = draft.category {
                draft.name = "\(draft.color.isEmpty ? "New" : draft.color) \(c == .shoes ? "shoes" : c.singular.lowercased())"
            }
        }
    }
}

struct DraftDetail: View {
    @Binding var draft: Draft
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Cabinet {
                        if let data = draft.imageData, let ui = UIImage(data: data) {
                            Image(uiImage: ui).resizable().scaledToFit().padding(30)
                                .shadow(color: .black.opacity(0.35), radius: 8, y: 8)
                        }
                    }
                    .frame(height: 300)
                    .overlay(alignment: .bottomTrailing) {
                        if draft.result?.cutout != nil {
                            Button(draft.useCutout ? "Show original" : "Remove background") { draft.useCutout.toggle() }
                                .font(.dm(13, .semibold))
                                .padding(.horizontal, 12).frame(minHeight: 34)
                                .foregroundStyle(Color.walnut)
                                .background(Color.cream, in: Capsule())
                                .padding(14)
                        }
                    }
                    TagFields(name: $draft.name,
                              category: Binding { draft.category ?? .top } set: { draft.category = $0 },
                              color: $draft.color, warmth: $draft.warmth, closed: $draft.closed, campusOK: $draft.campusOK)
                }
                .padding(20)
            }
            .background(Color.cream)
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Viewfinder corners from the branding mock.
struct Brackets: View {
    var body: some View {
        GeometryReader { g in
            let l: CGFloat = 26, w = g.size.width, h = g.size.height
            Path { p in
                p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: l, y: 0))
                p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
                p.move(to: CGPoint(x: w, y: h - l)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - l, y: h))
                p.move(to: CGPoint(x: l, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - l))
            }
            .stroke(Color.cream.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) { parent.onImage(data) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
