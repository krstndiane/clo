import PhotosUI
import SwiftData
import SwiftUI

struct Draft: Identifiable {
    let id = UUID()
    var source: Data
    /// Shared by the pieces found in one photo.
    var photo = UUID()
    /// The photo as one piece, to undo the split.
    var whole: Tagger.Result?
    var result: Tagger.Result?
    var failed = false
    var useCutout = true
    var name = ""
    /// Nil until guessed or chosen; the row asks for it.
    var category: Category?
    var color = ""
    /// Nil until chosen, so it follows the category.
    var chosenWarmth: Warmth?
    var warmth: Warmth {
        get { chosenWarmth ?? category?.usualWarmth ?? .medium }
        set { chosenWarmth = newValue }
    }
    var closed = true
    var campusOK = true

    var imageData: Data? {
        guard let result else { return nil }
        return useCutout ? (result.cutout ?? result.original) : result.original
    }
    var ready: Bool { result != nil && category != nil }

    mutating func fill(from result: Tagger.Result) {
        self.result = result
        category = category ?? result.category
        color = result.color ?? color
        closed = result.closed ?? closed
        nameIt()
    }

    /// "Grey hoodie" is theirs to type. "Grey jacket" is a start.
    mutating func nameIt() {
        guard name.isEmpty, let category else { return }
        name = "\(color.isEmpty ? "New" : color) \(category.singular.lowercased())"
    }
}

struct AddView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Store.self) private var store
    @Environment(Cloud.self) private var cloud
    @Query private var items: [Item]
    @State private var picks: [PhotosPickerItem] = []
    @State private var drafts: [Draft] = []
    @State private var showCamera = false
    @State private var editing: Draft.ID?
    @State private var paywall = false
    @State private var toast: Toast?
    /// Photos are read one at a time. Discarding moves on, so waiting photos don't come back.
    @State private var reading: Task<Void, Never>?
    @State private var batch = 0
    /// Photos with a piece already in the closet. Using one of those whole would add that piece twice.
    @State private var used: Set<UUID> = []

    private var spotsLeft: Int { Store.freeLimit - items.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Add pieces",
                         subtitle: drafts.isEmpty ? "\(items.count) in your closet" : "Check each one, then add") {
                if drafts.contains(where: \.ready) {
                    Button("Add all") { addAll() }.buttonStyle(.pillDark)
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
            let mine = batch, before = reading
            reading = Task {
                await before?.value
                for p in new where mine == batch {
                    if let data = try? await p.loadTransferable(type: Data.self), mine == batch { await analyze(data) }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                demo
                VStack(alignment: .leading, spacing: 4) {
                    Text("Snap it. CLO cuts it out.").font(.cloHeading).foregroundStyle(Color.walnut)
                    Text("One piece or a few at once. Lay them flat with space between them.").font(.dm(15)).foregroundStyle(Color.oak)
                }
                Text("What are you adding?").font(.dm(15, .semibold)).padding(.top, 2)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(title: "Not sure", selected: app.addCategory == nil) { app.addCategory = nil }
                        ForEach(Category.allCases) { c in
                            Chip(title: c.singular, selected: app.addCategory == c) { app.addCategory = c }
                        }
                    }
                }
                VStack(spacing: 10) {
                    if !store.isPremium, spotsLeft <= 5 {
                        Button { paywall = true } label: {
                            Text(spotsLeft > 0 ? "\(spotsLeft) free \(spotsLeft == 1 ? "spot" : "spots") left. See Premium" : "Your free closet is full. See Premium")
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
                    Text(cloud.hasServer && cloud.isSignedIn ? "Photos back up to your account." : "Photos stay on this phone.").font(.dm(13)).foregroundStyle(Color.oak)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            }
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
    }

    /// Three pieces laid out in one photo on the left, hung up on the right.
    private var demo: some View {
        HStack(spacing: 12) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image("sample-knit").resizable().scaledToFit().rotationEffect(.degrees(-5))
                    Image("sample-jeans").resizable().scaledToFit().rotationEffect(.degrees(4))
                }
                Image("sample-sneakers").resizable().scaledToFit().frame(height: 62).rotationEffect(.degrees(3))
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.cream, .beige, .tan.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: Radius.cabinet))
            .shadow(color: .walnut.opacity(0.15), radius: 7, y: 5)
            .rotationEffect(.degrees(-2))
            Image(systemName: "arrow.right").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.oak)
            Cabinet {
                VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        Rail().padding(.top, 18)
                        HStack(spacing: 4) {
                            ForEach(["sample-knit", "sample-jeans"], id: \.self) { name in
                                VStack(spacing: -8) {
                                    Hanger().frame(width: 50, height: 22)
                                    Image(name).resizable().scaledToFit().shadow(color: .black.opacity(0.3), radius: 4, y: 4)
                                }
                                .frame(maxHeight: .infinity, alignment: .top)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 14)
                    }
                    Image("sample-sneakers").resizable().scaledToFit().frame(height: 48)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 4)
                    Shelf()
                }
            }
        }
        .frame(height: 208)
        .accessibilityHidden(true)
    }

    // MARK: Review list

    private var review: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($drafts) { $d in
                        if d.whole != nil, drafts.first(where: { $0.photo == d.photo })?.id == d.id { splitNote(d) }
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
                Button("Discard all") { batch += 1; drafts = [] }.buttonStyle(.outline)
            }
        }
    }

    /// Above the first piece of a photo that was split.
    private func splitNote(_ d: Draft) -> some View {
        let count = drafts.count { $0.photo == d.photo }
        return HStack {
            Text(count == 1 ? "1 piece left from this photo" : "\(count) pieces from one photo").font(.dm(15, .semibold)).foregroundStyle(Color.walnut)
            Spacer(minLength: 8)
            if !used.contains(d.photo) {
                Button("Use as one piece") { merge(d.photo) }
                    .font(.dm(14, .medium))
                    .frame(minHeight: Height.tap)
            }
        }
        .padding(.top, 4)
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
        let photo = await Task.detached(priority: .userInitiated) { Tagger.analyze(source) }.value
        guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }
        guard let photo else { drafts[i].failed = true; return }
        guard photo.parts.count > 1 else { drafts[i].fill(from: photo.whole); return }
        // The kind chosen before the photo was for one piece, so each part keeps its own guess.
        let from = drafts[i].photo
        drafts.replaceSubrange(i...i, with: photo.parts.map { part in
            var d = Draft(source: source, photo: from, whole: photo.whole)
            d.fill(from: part)
            return d
        })
    }

    private func merge(_ photo: UUID) {
        guard let i = drafts.firstIndex(where: { $0.photo == photo }), let whole = drafts[i].whole else { return }
        var one = Draft(source: drafts[i].source)
        one.fill(from: whole)
        drafts.replaceSubrange(i...i, with: [one])
        drafts.removeAll { $0.photo == photo }
    }

    @discardableResult
    private func add(_ id: Draft.ID) -> Bool {
        guard let i = drafts.firstIndex(where: { $0.id == id }), drafts[i].ready, let data = drafts[i].imageData,
              let category = drafts[i].category else { return false }
        // Counted fresh: `items` doesn't update while "Add all" is running.
        guard store.canAdd(count: (try? context.fetchCount(FetchDescriptor<Item>())) ?? items.count) else { paywall = true; return false }
        let d = drafts[i]
        let item = Item(name: d.name.isEmpty ? category.singular : d.name, category: category, color: d.color,
                        warmth: d.warmth, closed: d.closed, imageData: data)
        item.campusOK = d.campusOK
        context.insert(item)
        used.insert(d.photo)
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
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.walnut)
                    } else {
                        ProgressView().tint(.walnut)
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
                    .foregroundStyle(draft.category == nil ? Color.danger : Color.walnut)
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(Color.beige.opacity(0.7), in: Capsule())
                }
                if draft.failed {
                    Text("Couldn't read this photo.").font(.dm(13)).foregroundStyle(Color.danger)
                } else if draft.result?.worn == true {
                    Text("Someone's wearing this. Lay the clothes flat so CLO can split them.").font(.dm(12)).foregroundStyle(Color.oak)
                } else if draft.result != nil, draft.result?.cutout == nil {
                    Text("Background kept. Tap Retry or use a plainer photo.").font(.dm(12)).foregroundStyle(Color.oak)
                }
                HStack(spacing: 8) {
                    if draft.whole == nil {
                        Button(action: onRetry) { Label("Retry", systemImage: "arrow.clockwise") }
                            .font(.dm(14, .medium))
                            .padding(.horizontal, 10).frame(minHeight: 34)
                            .overlay(Capsule().strokeBorder(Color.tan))
                            .disabled(draft.result == nil && !draft.failed)
                    }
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
        .onChange(of: draft.category) { draft.nameIt() }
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
