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
    /// Every way into the closet goes through this: Add, Add all, split pieces and one piece.
    var ready: Bool { result?.people.canSave() == true && category != nil }
    /// Someone is in the photo, so nothing from it can be added.
    var refused: Bool { result?.people == .person }

    mutating func fill(from result: Tagger.Result) {
        self.result = result
        guard result.people != .person else { return }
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

/// Photos being turned into pieces. It outlives the Add sheet, so closing the sheet loses nothing.
@Observable
final class Drafts {
    var isOpen = false
    /// Set when a shelf asks for the piece it's missing.
    private(set) var category: Category?
    var list: [Draft] = []
    /// Picked photos that haven't been opened yet.
    private(set) var coming = 0
    /// Put in the closet since the sheet opened.
    private var added: Set<UUID> = []
    /// Pieces that just came in, for Closet to show.
    var arrived: Set<UUID> = []
    /// Photos with a piece already in the closet. Using one of those whole would add that piece twice.
    private(set) var used: Set<UUID> = []
    /// Photos are read one at a time. Discarding moves on, so waiting photos don't come back.
    private var reading: Task<Void, Never>?
    private var batch = 0

    var isEmpty: Bool { list.isEmpty && coming == 0 }
    /// Not while the sheet slides away after the last piece.
    var isAsking: Bool { isEmpty && isOpen }

    func open(for category: Category?) {
        // Photos still being read keep the kind they were picked for.
        if isEmpty { self.category = category }
        isOpen = true
    }

    /// Leaves without going to Closet.
    func close() {
        added = []
        isOpen = false
    }

    func discard() {
        batch += 1
        (list, coming, category) = ([], 0, nil)
    }

    /// True when the closet has something new to show.
    func land() -> Bool {
        guard !added.isEmpty else { return false }
        (arrived, added) = (added, [])
        return true
    }

    func read(_ picks: [PhotosPickerItem]) {
        let mine = batch, before = reading
        coming += picks.count
        reading = Task {
            await before?.value
            for p in picks where mine == batch {
                let data = try? await p.loadTransferable(type: Data.self)
                guard mine == batch else { return }
                coming -= 1
                if let data { await analyze(data) } else { list.append(Draft(source: Data(), failed: true)) }
            }
            if mine == batch { finish() }
        }
    }

    func analyze(_ data: Data) async {
        var d = Draft(source: data)
        d.category = category
        list.append(d)
        await run(d.id)
    }

    func retry(_ id: Draft.ID) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].result = nil
        list[i].failed = false
        Task { await run(id) }
    }

    /// A new photo in place of one that was refused. It keeps the kind that was asked for.
    func retake(_ id: Draft.ID, with data: Data) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        var d = Draft(source: data)
        d.category = list[i].category
        list[i] = d
        Task { await run(d.id) }
    }

    private func run(_ id: Draft.ID) async {
        guard let source = list.first(where: { $0.id == id })?.source else { return }
        let photo = await Task.detached(priority: .userInitiated) { Tagger.analyze(source) }.value
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        guard let photo else { list[i].failed = true; return }
        guard photo.parts.count > 1 else { list[i].fill(from: photo.whole); return }
        // The kind chosen before the photo was for one piece, so each part keeps its own guess.
        let from = list[i].photo
        list.replaceSubrange(i...i, with: photo.parts.map { part in
            var d = Draft(source: source, photo: from, whole: photo.whole)
            d.fill(from: part)
            return d
        })
    }

    func merge(_ photo: UUID) {
        guard let i = list.firstIndex(where: { $0.photo == photo }), let whole = list[i].whole else { return }
        var one = Draft(source: list[i].source)
        one.fill(from: whole)
        list.replaceSubrange(i...i, with: [one])
        list.removeAll { $0.photo == photo }
    }

    func remove(_ id: Draft.ID) {
        list.removeAll { $0.id == id }
        finish()
    }

    /// - Returns: false when the closet is full.
    func add(_ ids: [Draft.ID], to context: ModelContext, store: Store) -> Bool {
        defer { finish() }
        for id in ids {
            guard let i = list.firstIndex(where: { $0.id == id }), list[i].ready, let data = list[i].imageData, let category = list[i].category else { continue }
            guard store.canAdd(count: (try? context.fetchCount(FetchDescriptor<Item>())) ?? 0) else { return false }
            let d = list[i]
            let item = Item(name: d.name.isEmpty ? category.singular : d.name, category: category, color: d.color,
                            warmth: d.warmth, closed: d.closed, imageData: data)
            item.campusOK = d.campusOK
            context.insert(item)
            used.insert(d.photo)
            added.insert(item.id)
            list.remove(at: i)
        }
        return true
    }

    /// The last piece is in, so the sheet has nothing left to do.
    private func finish() {
        guard isEmpty else { return }
        category = nil
        if !added.isEmpty { isOpen = false }
    }
}

/// The sheet behind every + in the app. It asks for photos, then grows to check them.
struct AddFlow: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var height: CGFloat = 340

    func body(content: Content) -> some View {
        content.sheet(isPresented: Bindable(app.adding).isOpen, onDismiss: { if app.adding.land() { app.screen = .closet } }) {
            AddView(height: $height)
                .presentationDetents(app.adding.isAsking ? [.height(height)] : [.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.cream)
        }
    }
}

struct AddView: View {
    @Binding var height: CGFloat
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(Store.self) private var store
    @Environment(Cloud.self) private var cloud
    @Query private var items: [Item]
    @State private var picks: [PhotosPickerItem] = []
    @State private var showCamera = false
    /// The refused photo being taken again. It stays until there is a new one.
    @State private var retaking: Draft.ID?
    @State private var showPhotos = false
    @State private var again: PhotosPickerItem?
    @State private var editing: Draft.ID?
    @State private var paywall = false

    private var work: Drafts { app.adding }
    private var spotsLeft: Int { Store.freeLimit - items.count }

    var body: some View {
        Group { if work.isAsking { ask } else { review } }
            .animation(.smooth, value: work.list.map(\.id))
            .onChange(of: picks) { _, new in
                guard !new.isEmpty else { return }
                picks = []
                work.read(new)
            }
            .fullScreenCover(isPresented: $showCamera, onDismiss: { retaking = nil }) {
                CameraPicker { data in
                    if let retaking { work.retake(retaking, with: data) } else { Task { await work.analyze(data) } }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotos, selection: $again, matching: .images)
            .onChange(of: again) { _, new in
                guard let new, let old = retaking else { return }
                (again, retaking) = (nil, nil)
                // Read first, so the sheet never looks finished in between.
                work.read([new])
                work.remove(old)
            }
            .sheet(item: Binding { editing.flatMap { id in work.list.first { $0.id == id } } } set: { editing = $0?.id }) { d in
                if let i = work.list.firstIndex(where: { $0.id == d.id }) {
                    DraftDetail(draft: Bindable(work).list[i])
                }
            }
            .sheet(isPresented: $paywall) { Paywall(reason: .limit) }
    }

    // MARK: Ask for photos

    private var ask: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Until they have added a piece of their own.
                if !items.contains(where: { !$0.sample }) { demo.padding(.bottom, 4) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(work.category.map { "Add \($0.addPhrase)" } ?? "Add pieces").font(.cloHeading).foregroundStyle(Color.walnut)
                        .accessibilityAddTraits(.isHeader)
                    Text("Lay them flat with space between them. A few at once is fine.").font(.dm(15)).foregroundStyle(Color.oak)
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
                    Text(cloud.isLinked ? "Photos back up to your account." : "Photos stay on this phone.").font(.dm(13)).foregroundStyle(Color.oak)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 30)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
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

    // MARK: Check them

    private var review: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Add pieces", subtitle: "Check each one, then add") {
                if work.list.contains(where: \.ready) {
                    Button("Add all") { add(work.list.filter(\.ready).map(\.id)) }.buttonStyle(.pillDark)
                }
            }
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Bindable(work).list) { $d in
                        if d.whole != nil, work.list.first(where: { $0.photo == d.photo })?.id == d.id { splitNote(d) }
                        DraftRow(draft: $d,
                                 onOpen: { editing = d.id },
                                 onRetry: { work.retry(d.id) },
                                 onRetake: { retake(d.id) },
                                 onRemove: { work.remove(d.id) },
                                 onAdd: { add([d.id]) })
                    }
                    if work.coming > 0 {
                        ProgressView("Opening \(work.coming) \(work.coming == 1 ? "photo" : "photos")…").font(.dm(14)).tint(.walnut).padding(.vertical, 16)
                    }
                }
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 10) {
                PhotosPicker(selection: $picks, maxSelectionCount: 20, matching: .images) {
                    Label("More photos", systemImage: "plus")
                }
                .buttonStyle(.outline)
                Button("Discard all") { work.isOpen = false; work.discard() }.buttonStyle(.outline)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }

    private func add(_ ids: [Draft.ID]) { if !work.add(ids, to: context, store: store) { paywall = true } }

    private func retake(_ id: Draft.ID) {
        retaking = id
        if UIImagePickerController.isSourceTypeAvailable(.camera) { showCamera = true } else { showPhotos = true }
    }

    /// Above the first piece of a photo that was split.
    private func splitNote(_ d: Draft) -> some View {
        let count = work.list.count { $0.photo == d.photo }
        return HStack {
            Text(count == 1 ? "1 piece left from this photo" : "\(count) pieces from one photo").font(.dm(15, .semibold)).foregroundStyle(Color.walnut)
            Spacer(minLength: 8)
            if !work.used.contains(d.photo) {
                Button("Use as one piece") { work.merge(d.photo) }
                    .font(.dm(14, .medium))
                    .frame(minHeight: Height.tap)
            }
        }
        .padding(.top, 4)
    }
}

struct DraftRow: View {
    private static let someone = "Someone's in this photo. Lay the clothes flat and take it again."
    @Binding var draft: Draft
    let onOpen: () -> Void
    let onRetry: () -> Void
    let onRetake: () -> Void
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
            .disabled(draft.refused)
            .accessibilityHidden(draft.refused)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if draft.refused {
                        Text(Self.someone).font(.dm(14, .medium)).foregroundStyle(Color.walnut)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        TextField("Name", text: $draft.name).font(.dm(16, .semibold))
                    }
                    Button(role: .destructive, action: onRemove) { Image(systemName: "trash").frame(width: 36, height: 36) }
                        .foregroundStyle(Color.oak)
                        .accessibilityLabel("Remove")
                }
                if !draft.refused {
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
                }
                if draft.failed {
                    Text("Couldn't read this photo.").font(.dm(13)).foregroundStyle(Color.danger)
                } else if draft.result?.people == .unchecked {
                    Text(draft.result?.people.canSave() == true ? "Not checked for people. That needs an iPhone." : "Couldn't check this photo. Tap Retry.")
                        .font(.dm(13)).foregroundStyle(Color.danger)
                } else if !draft.refused, draft.result != nil, draft.result?.cutout == nil {
                    Text("Background kept. Tap Retry or use a plainer photo.").font(.dm(12)).foregroundStyle(Color.oak)
                }
                HStack(spacing: 8) {
                    if draft.refused {
                        Button(action: onRetake) { Label("Retake", image: "icon-camera") }.buttonStyle(.pillDark)
                    } else if draft.whole == nil {
                        Button(action: onRetry) { Label("Retry", systemImage: "arrow.clockwise") }
                            .font(.dm(14, .medium))
                            .padding(.horizontal, 10).frame(minHeight: 34)
                            .overlay(Capsule().strokeBorder(Color.tan))
                            .disabled(draft.result == nil && !draft.failed)
                    }
                    if !draft.refused {
                        Button(action: onAdd) { Label("Add", systemImage: "checkmark") }
                            .font(.dm(14, .semibold))
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .foregroundStyle(Color.cream)
                            .background(draft.ready ? Color.walnut : Color.tan, in: Capsule())
                            .disabled(!draft.ready)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.beige.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: draft.category) { draft.nameIt() }
        .onChange(of: draft.refused) { _, refused in
            if refused { AccessibilityNotification.Announcement(Self.someone).post() }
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
