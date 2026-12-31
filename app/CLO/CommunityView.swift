import SwiftData
import SwiftUI

struct CommunityView: View {
    @Environment(Cloud.self) private var cloud
    @State private var posts: [Post] = []
    /// Your own that others can't see yet.
    @State private var mine: [Post] = []
    @State private var next: String?
    @State private var loading = false
    @State private var error: String?
    @State private var composing = false
    @State private var signingIn = false
    @State private var reporting: Post?
    @State private var toast: Toast?

    private var isIn: Bool { cloud.hasCommunity == true && cloud.isSignedIn && cloud.standing?.agreed == true && cloud.standing?.banned == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Community", subtitle: "Looks from people's own closets") {
                if isIn { Button("Post a look") { composing = true }.buttonStyle(.pill) }
            }
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .task(id: cloud.userID) {
            (posts, mine, next) = ([], [], nil)
            await cloud.refreshStanding()
        }
        .task(id: isIn) { if isIn { await load() } }
        .sheet(isPresented: $composing) {
            Composer(pieces: nil) { waiting in
                toast = Toast(text: waiting ? "Posted. Your first look shows after a quick check." : "Posted.")
                Task { await load() }
            }
        }
        .sheet(isPresented: $signingIn) { SignInView { _ in } }
        .sheet(item: $reporting) { post in
            ReportSheet { reason in
                act("Thanks. We'll take a look.") { try await $0.report(post.id, reason: reason); drop { $0.id == post.id } }
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder private var content: some View {
        if cloud.hasCommunity == nil, cloud.isConfigured {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if cloud.hasCommunity != true {
            Gate(icon: Image("icon-community"), title: "Coming soon", text: "Soon you can see what others wear and share your own looks.")
        } else if !cloud.isSignedIn {
            Gate(icon: Image("icon-community"), title: "See what others wear", text: "Sign in to browse looks, like them and share your own.") {
                Button("Sign in") { signingIn = true }.buttonStyle(.filled).frame(maxWidth: 260)
            }
        } else if cloud.standing?.banned == true {
            Gate(icon: Image(systemName: "hand.raised"), title: "You can't use Community", text: "A post broke the rules. Your own closet and backup still work.")
        } else if cloud.standing?.agreed != true {
            CommunityRules()
        } else if posts.isEmpty, mine.isEmpty {
            if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if let error {
                Gate(icon: Image(systemName: "wifi.slash"), title: "Couldn't load looks", text: error) {
                    Button("Try again") { Task { await load() } }.buttonStyle(.outline).frame(maxWidth: 220)
                }
            } else {
                Gate(icon: Image(systemName: "sparkles"), title: "No looks yet", text: "Be the first. Post a saved look from your closet.") {
                    Button("Post a look") { composing = true }.buttonStyle(.outline).frame(maxWidth: 220)
                }
            }
        } else { feed }
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                ForEach(mine + posts) { post in
                    PostCard(post: post, onReport: { reporting = post }, onBlock: { block(post) }, onDelete: { delete(post) })
                        .onAppear { if post.id == posts.last?.id { Task { await more() } } }
                }
                if next != nil { ProgressView().frame(minHeight: 60) }
            }
            .padding(.bottom, 20)
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
        .scrollIndicators(.hidden)
        .refreshable { await load() }
    }

    private func load() async {
        guard let neon = cloud.neon, let me = cloud.userID else { return }
        loading = true
        defer { loading = false }
        do {
            let (page, own) = (try await neon.feed(), try await neon.myPosts())
            guard me == cloud.userID else { return }
            (posts, next, mine, error) = (page.posts, page.next, own.filter { $0.state != nil }, nil)
        } catch is CancellationError {
        } catch let e as Neon.Failure where e.status == 403 { await cloud.refreshStanding()
        } catch { self.error = "Check your connection and try again." }
    }

    private func more() async {
        guard let neon = cloud.neon, let me = cloud.userID, let mark = next, !loading else { return }
        loading = true
        defer { loading = false }
        guard let page = try? await neon.feed(before: mark), me == cloud.userID, mark == next else { return }
        let known = Set(posts.map(\.id))
        posts += page.posts.filter { !known.contains($0.id) }
        next = page.next
    }

    /// Says it worked only when it did.
    private func act(_ done: String, _ work: @escaping (Neon) async throws -> Void) {
        guard let neon = cloud.neon else { return }
        Task {
            do { try await work(neon); toast = Toast(text: done) } catch let e as Neon.Failure where e.status == 429 {
                toast = Toast(text: "That's enough for today. Try again tomorrow.")
            } catch { toast = Toast(text: "That didn't work. Check your connection and try again.") }
        }
    }

    private func drop(_ gone: (Post) -> Bool) {
        PostPictures.forget((posts + mine).filter(gone))
        posts.removeAll(where: gone)
        mine.removeAll(where: gone)
    }
    private func block(_ post: Post) {
        act("You won't see @\(post.author) again.") { try await $0.setBlocked(true, post.authorId); drop { $0.authorId == post.authorId } }
    }
    private func delete(_ post: Post) {
        act("Post deleted.") { try await $0.deletePost(post.id); drop { $0.id == post.id } }
    }
}

struct Gate<Actions: View>: View {
    let icon: Image
    let title: String
    let text: String
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 12) {
            icon.resizable().scaledToFit().frame(width: 32, height: 32).foregroundStyle(Color.oak)
            Text(title).font(.dm(19, .semibold)).multilineTextAlignment(.center)
            Text(text).font(.dm(15)).foregroundStyle(Color.oak).multilineTextAlignment(.center)
            actions.padding(.top, 6)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension Gate where Actions == EmptyView {
    init(icon: Image, title: String, text: String) {
        self.init(icon: icon, title: title, text: text) { EmptyView() }
    }
}

/// Like counts stay hidden so posts don't read as a style score.
struct PostCard: View {
    @Environment(Cloud.self) private var cloud
    let post: Post
    let onReport: () -> Void
    let onBlock: () -> Void
    let onDelete: () -> Void
    @State private var liked: Bool?
    @State private var picture: UIImage?
    @State private var confirmBlock = false

    private var isLiked: Bool { liked ?? post.liked }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(post.author.prefix(1).uppercased())
                    .font(.dm(14, .bold)).foregroundStyle(Color.walnut)
                    .frame(width: 34, height: 34)
                    .background(Color.beige, in: Circle())
                    .accessibilityHidden(true)
                Text("@\(post.author)").font(.dm(15, .semibold))
                Text(post.date.formatted(.relative(presentation: .named))).font(.dm(13)).foregroundStyle(Color.oak)
                Spacer()
                Menu {
                    if post.mine {
                        Button("Delete post", systemImage: "trash", role: .destructive, action: onDelete)
                    } else {
                        Button("Report", systemImage: "flag", action: onReport)
                        Button("Block @\(post.author)", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
            }
            if let state = post.state {
                Text(state == .waiting ? "Waiting for a quick check. Only you can see it." : "Hidden while we look at a report. Only you can see it.")
                    .font(.dm(14)).foregroundStyle(Color.oak)
            }
            PostPicture(post: post, picture: $picture)
            .shadow(color: .walnut.opacity(0.2), radius: 8, y: 5)
            .onTapGesture(count: 2) { if post.state == nil { toggleLike() } }
            HStack(alignment: .top, spacing: 0) {
                Text(post.caption).font(.dm(15))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                if post.state == nil {
                    Button(action: toggleLike) {
                        Image(systemName: isLiked ? "heart.fill" : "heart").font(.system(size: 20)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(isLiked ? "Unlike" : "Like")
                    .sensoryFeedback(.impact(weight: .light), trigger: isLiked)
                }
                if let picture {
                    let image = Image(uiImage: picture)
                    ShareLink(item: image, preview: SharePreview("A look on CLO", image: image)) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 19)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Share")
                }
            }
            .foregroundStyle(Color.walnut)
        }
        .alert("Block @\(post.author)?", isPresented: $confirmBlock) {
            Button("Cancel", role: .cancel) {}
            Button("Block", role: .destructive, action: onBlock)
        } message: { Text("You won't see each other's looks. They aren't told. You can undo it in You.") }
    }

    private func toggleLike() {
        let next = !isLiked
        liked = next
        Task {
            do { try await cloud.neon?.setLiked(next, post.id) } catch { liked = !next }
        }
    }
}

struct ReportSheet: View {
    let onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var other = ""
    private let reasons = ["Not a real outfit or spam", "Nudity or sexual content", "Hate or harassment", "Someone else's photo"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Why are you reporting this look?").font(.dm(20, .bold)).foregroundStyle(Color.walnut)
            Text("Your report is anonymous.").font(.dm(14)).foregroundStyle(Color.oak)
            ForEach(reasons, id: \.self) { r in
                Button { onSend(r); dismiss() } label: {
                    HStack { Text(r).font(.dm(16)); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Color.tan) }
                        .frame(minHeight: 46)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.5)).frame(height: 1) }
            }
            HStack {
                TextField("Something else", text: $other).font(.dm(16))
                Button("Send") { onSend(other); dismiss() }.disabled(other.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(minHeight: 46)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
    }
}

/// Pick a saved look (or today's), add a caption, post.
struct Composer: View {
    let pieces: [Item]?
    /// Gets whether a reviewer looks at it first.
    var posted: (Bool) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(Cloud.self) private var cloud
    @Query(sort: \Look.saved, order: .reverse) private var looks: [Look]
    @Query private var items: [Item]
    @State private var chosen: Look?
    @State private var caption = ""
    @State private var sending = false
    @State private var problem: String?
    @State private var naming = false

    private var selected: [Item] { pieces ?? chosen?.pieces(from: items) ?? [] }

    var body: some View {
        NavigationStack {
            Group {
                if cloud.hasCommunity != true {
                    Gate(icon: Image("icon-community"), title: "Coming soon", text: "You can't post yet. You can still share this look from the Looks screen.")
                } else if !cloud.isSignedIn {
                    Gate(icon: Image("icon-community"), title: "Sign in to post", text: "Posting needs an account. You can still share this look from the Looks screen.")
                } else if cloud.standing?.banned == true {
                    Gate(icon: Image(systemName: "hand.raised"), title: "You can't post", text: "A post broke the rules. You can still share this look from the Looks screen.")
                } else if cloud.standing?.agreed != true {
                    CommunityRules().padding(.horizontal, 20)
                } else {
                    form
                }
            }
            .background(Color.cream)
            .navigationTitle("Post a look")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $naming, onDismiss: { if cloud.username != nil { post() } }) { UsernameSheet() }
            .task { if cloud.hasCommunity == nil { await cloud.refreshStanding() } }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Cabinet { MiniLook(pieces: selected).padding(.horizontal, 40) }
                    .frame(height: 340)
                if pieces == nil {
                    if looks.isEmpty {
                        Text("Save a look on Today first, then post it here.").font(.dm(14)).foregroundStyle(Color.oak)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(looks) { look in
                                Button { chosen = look } label: {
                                    Cabinet(radius: 10) { MiniLook(pieces: look.pieces(from: items)) }
                                        .frame(width: 84, height: 104)
                                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(chosen?.id == look.id ? Color.oak : .clear, lineWidth: 3))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                    }
                }
                TextField("Say something about it (optional)", text: $caption, axis: .vertical)
                    .font(.dm(16))
                    .lineLimit(2...4)
                    .padding(12)
                    .background(Color.beige.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    .onChange(of: caption) { caption = String(caption.prefix(200)) }
                if let problem { Text(problem).font(.dm(14)).foregroundStyle(Color.danger) }
                Button { post() } label: {
                    if sending { ProgressView().tint(.cream) } else { Text("Post to community") }
                }
                .buttonStyle(.filled)
                .disabled(selected.isEmpty || sending)
                Text("Anyone signed in to CLO can see this. You can delete it anytime.")
                    .font(.dm(13)).foregroundStyle(Color.oak)
            }
            .padding(20)
        }
        .onAppear { if chosen == nil { chosen = looks.first } }
    }

    private func post() {
        guard cloud.username != nil else { naming = true; return }
        guard let look = renderLook(selected, scale: 1.8), let data = [0.8, 0.6, 0.4, 0.2].lazy.compactMap({ look.jpegData(compressionQuality: $0) }).first(where: { $0.count <= 150 * 1024 }) else { return }
        sending = true
        problem = nil
        Task {
            do {
                let waits = try await cloud.neon?.publish(data, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines)) ?? false
                dismiss()
                posted(waits)
            } catch let e as Neon.Failure where e.status == 422 { problem = "Your caption has a word we don't allow."
            } catch let e as Neon.Failure where e.status == 429 { problem = "That's 10 looks today. Post again tomorrow."
            } catch { problem = "Couldn't post. Check your connection and try again." }
            sending = false
        }
    }
}
