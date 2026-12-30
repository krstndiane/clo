import SwiftData
import SwiftUI

struct CommunityView: View {
    @Environment(Cloud.self) private var cloud
    @Environment(Store.self) private var store
    @State private var posts: [Post] = []
    @State private var loading = false
    @State private var error: String?
    @State private var composing = false
    @State private var signingIn = false
    @State private var paywall = false
    @State private var reporting: Post?
    @State private var toast: Toast?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(title: "Community", subtitle: "Looks from people's own closets") {
                if cloud.hasServer, cloud.isSignedIn {
                    Button("Post a look") {
                        if store.isPremium { composing = true } else { paywall = true }
                    }
                    .buttonStyle(.pill)
                }
            }
            if !cloud.hasServer {
                Gate(icon: Image("icon-community"), title: "Coming soon", text: "Soon you can see what others wear and share your own looks.")
            } else if !cloud.isSignedIn {
                Gate(icon: Image("icon-community"), title: "See what others wear",
                     text: "Sign in to browse looks, like them and share your own.") {
                    Button("Sign in with email") { signingIn = true }.buttonStyle(.filled).frame(maxWidth: 260)
                }
            } else if posts.isEmpty, !loading {
                Gate(icon: Image(systemName: "sparkles"), title: error == nil ? "No looks yet" : "Couldn't load looks",
                     text: error ?? "Be the first. Post a saved look from your closet.") {
                    Button("Try again") { Task { await load() } }.buttonStyle(.outline).frame(maxWidth: 220)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(posts) { post in
                            PostCard(post: post, onReport: { reporting = post }, onBlock: { block(post) }, onDelete: { delete(post) })
                        }
                    }
                    .padding(.bottom, 20)
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .padding(.horizontal, -20)
                .scrollIndicators(.hidden)
                .refreshable { await load() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.cream)
        .overlay(alignment: .bottom) { ToastView(toast: $toast) }
        .animation(.smooth, value: toast?.id)
        .task(id: cloud.userID) { await load() }
        .sheet(isPresented: $composing, onDismiss: { Task { await load() } }) { Composer(pieces: nil) }
        .sheet(isPresented: $signingIn) { SignInView { _ in } }
        .sheet(isPresented: $paywall) { Paywall(reason: .posting) }
        .sheet(item: $reporting) { post in
            ReportSheet { reason in
                Task {
                    try? await cloud.report(post, reason: reason)
                    posts.removeAll { $0.id == post.id }
                    toast = Toast(text: "Thanks. We'll take a look.")
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func load() async {
        guard cloud.isSignedIn else { return }
        loading = true
        defer { loading = false }
        do {
            posts = try await cloud.feed()
            error = nil
        } catch {
            self.error = "Check your connection and try again."
        }
    }

    private func block(_ post: Post) {
        Task {
            try? await cloud.block(post)
            posts.removeAll { $0.user_id == post.user_id }
            toast = Toast(text: "You won't see @\(post.username) again.")
        }
    }

    private func delete(_ post: Post) {
        Task {
            try? await cloud.delete(post)
            posts.removeAll { $0.id == post.id }
            toast = Toast(text: "Post deleted.")
        }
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

    private var isLiked: Bool { liked ?? post.likes.contains { $0.user_id == cloud.userID } }
    private var mine: Bool { post.user_id == cloud.userID }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(post.username.prefix(1).uppercased())
                    .font(.dm(14, .bold)).foregroundStyle(Color.walnut)
                    .frame(width: 34, height: 34)
                    .background(Color.beige, in: Circle())
                    .accessibilityHidden(true)
                Text("@\(post.username)").font(.dm(15, .semibold))
                Text(post.created_at.formatted(.relative(presentation: .named))).font(.dm(13)).foregroundStyle(Color.oak)
                Spacer()
                Menu {
                    if mine {
                        Button("Delete post", systemImage: "trash", role: .destructive, action: onDelete)
                    } else {
                        Button("Report", systemImage: "flag", action: onReport)
                        Button("Block @\(post.username)", systemImage: "hand.raised", role: .destructive, action: onBlock)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
            }
            AsyncImage(url: cloud.imageURL(post)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Wood().overlay { ProgressView().tint(.walnut) }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(4 / 5, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Radius.cabinet))
            .shadow(color: .walnut.opacity(0.2), radius: 8, y: 5)
            .onTapGesture(count: 2) { toggleLike() }
            HStack(alignment: .top, spacing: 0) {
                Text(post.caption).font(.dm(15))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                Button(action: toggleLike) {
                    Image(systemName: isLiked ? "heart.fill" : "heart").font(.system(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(isLiked ? "Unlike" : "Like")
                .sensoryFeedback(.impact(weight: .light), trigger: isLiked)
                if let url = cloud.imageURL(post) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 19)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Share")
                }
            }
            .foregroundStyle(Color.walnut)
        }
    }

    private func toggleLike() {
        let next = !isLiked
        liked = next
        Task {
            do { try await cloud.setLiked(next, post: post) } catch { liked = !next }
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
    @Environment(\.dismiss) private var dismiss
    @Environment(Cloud.self) private var cloud
    @Environment(Store.self) private var store
    @Query(sort: \Look.saved, order: .reverse) private var looks: [Look]
    @Query private var items: [Item]
    @State private var chosen: Look?
    @State private var caption = ""
    @State private var sending = false
    @State private var failed = false
    @State private var naming = false

    private var selected: [Item] { pieces ?? chosen?.pieces(from: items) ?? [] }

    var body: some View {
        NavigationStack {
            Group {
                if !cloud.hasServer {
                    Gate(icon: Image("icon-community"), title: "Coming soon", text: "You can't post yet. You can still share this look from the Looks screen.")
                } else if !cloud.isSignedIn {
                    Gate(icon: Image("icon-community"), title: "Sign in to post", text: "Posting needs an account. You can still share this look from the Looks screen.")
                } else if !store.isPremium {
                    Paywall(reason: .posting)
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
            .sheet(isPresented: $naming) { UsernameSheet() }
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
                if failed { Text("Couldn't post. Check your connection and try again.").font(.dm(14)).foregroundStyle(Color.danger) }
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
        guard let data = renderLook(selected)?.jpegData(compressionQuality: 0.85) else { return }
        sending = true
        failed = false
        Task {
            do {
                try await cloud.publish(image: data, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines))
                dismiss()
            } catch {
                failed = true
            }
            sending = false
        }
    }
}
