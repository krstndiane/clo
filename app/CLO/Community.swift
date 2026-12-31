import SwiftUI

struct Post: Identifiable, Decodable, Hashable {
    /// Only on your own posts.
    enum State: String, Decodable { case waiting, hidden }

    let id: UUID
    let authorId: UUID
    let author: String
    let caption: String
    let created: Double
    let mine: Bool
    let liked: Bool
    let state: State?
    let image: URL
    // For reviewers.
    let reasons: [String]?
    let blockedBy: Int?
    let deleted: Bool?

    var date: Date { Date(timeIntervalSince1970: created / 1000) }
}

/// Where this person stands with Community.
struct Standing: Decodable, Equatable {
    let open: Bool
    var reviewer = false
    var username: String?
    var agreed = false
    var banned = false
    /// Posts for a reviewer to look at.
    var waiting = 0
}

struct PersonName: Identifiable, Decodable { let id: UUID; let username: String }

extension Neon {
    private func json<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], _ body: [String: String]? = nil) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await call(method, path, query: query, body: try body.map { try JSONEncoder().encode($0) }))
    }

    /// Anyone may ask this, signed in or not.
    func isCommunityOpen() async throws -> Bool {
        struct Reply: Decodable { let open: Bool }
        return try JSONDecoder().decode(Reply.self, from: try await send(URLRequest(url: api.appending(path: "community/open")))).open
    }
    func standing() async throws -> Standing { try await json("GET", "community") }
    func agree() async throws { try await call("PUT", "community/terms") }
    func setUsername(_ name: String) async throws { try await call("PUT", "me/username", body: JSONEncoder().encode(["username": name])) }

    struct Page: Decodable { let posts: [Post]; let next: String? }
    func feed(before: String? = nil) async throws -> Page { try await json("GET", "posts", query: before.map { [.init(name: "before", value: $0)] } ?? []) }
    func post(_ id: UUID) async throws -> Post { try await json("GET", "posts/\(id.lower)") }
    func myPosts() async throws -> [Post] { (try await json("GET", "posts", query: [.init(name: "mine", value: "1")]) as Page).posts }

    /// True when a reviewer looks at it first.
    func publish(_ jpeg: Data, caption: String) async throws -> Bool {
        struct Reply: Decodable { let state: Post.State? }
        return (try await json("POST", "posts", ["caption": caption, "image": jpeg.base64EncodedString()]) as Reply).state == .waiting
    }
    func deletePost(_ id: UUID) async throws { try await call("DELETE", "posts/\(id.lower)") }
    func setLiked(_ liked: Bool, _ id: UUID) async throws { try await call(liked ? "PUT" : "DELETE", "posts/\(id.lower)/like") }
    func report(_ id: UUID, reason: String) async throws { try await call("POST", "posts/\(id.lower)/report", body: JSONEncoder().encode(["reason": reason])) }

    func setBlocked(_ blocked: Bool, _ person: UUID) async throws { try await call(blocked ? "PUT" : "DELETE", "users/\(person.lower)/block") }
    func blockedPeople() async throws -> [PersonName] {
        struct Reply: Decodable { let people: [PersonName] }
        return (try await json("GET", "me/blocks") as Reply).people
    }

    enum Verdict: String { case keep, remove, ban }
    func postsToReview() async throws -> [Post] { (try await json("GET", "review") as Page).posts }
    func review(_ id: UUID, _ verdict: Verdict) async throws { try await call("POST", "review/\(id.lower)", body: JSONEncoder().encode(["action": verdict.rawValue])) }
}

private extension UUID { var lower: String { uuidString.lowercased() } }

/// Each picture is downloaded once, by post. Its link changes every time, so the system's own cache can't help.
enum PostPictures {
    private static let folder = URL.cachesDirectory.appending(path: "posts")
    private static func file(_ id: UUID) -> URL { folder.appending(path: id.uuidString) }

    static func load(_ post: Post, from neon: Neon?) async throws -> UIImage {
        if let data = try? Data(contentsOf: file(post.id)), let image = UIImage(data: data) { return image }
        var (data, response) = try await URLSession.shared.data(from: post.image)
        // Links last five minutes. People scroll slower than that.
        if (response as? HTTPURLResponse)?.statusCode == 403, let fresh = try await neon?.post(post.id) {
            (data, response) = try await URLSession.shared.data(from: fresh.image)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else { throw URLError(.badServerResponse) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(post.id))
        return image
    }
    static func forget(_ posts: [Post]) { posts.forEach { try? FileManager.default.removeItem(at: file($0.id)) } }
    static func forgetAll() { try? FileManager.default.removeItem(at: folder) }
}

struct PostPicture: View {
    let post: Post
    @Binding var picture: UIImage?
    @Environment(Cloud.self) private var cloud
    @State private var failed = false

    var body: some View {
        Group {
            if let picture { Image(uiImage: picture).resizable().scaledToFill() } else {
                Wood().overlay {
                    if failed { Button("Try again") { failed = false }.buttonStyle(.pill) } else { ProgressView().tint(.walnut) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(4 / 5, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Radius.cabinet))
        .accessibilityLabel("Outfit by \(post.author)")
        .task(id: failed) {
            guard picture == nil, !failed else { return }
            do { picture = try await PostPictures.load(post, from: cloud.neon) } catch { failed = !Task.isCancelled }
        }
    }
}

/// Shown once, before anything else in Community.
struct CommunityRules: View {
    @Environment(Cloud.self) private var cloud
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Before you go in").font(.dm(22, .bold)).foregroundStyle(Color.walnut)
                rule("heart", "Be kind", "No hate, harassment or judging how people dress.")
                rule("tshirt", "Your own clothes", "Post outfits from your closet. No photos of people.")
                rule("hand.raised", "Nothing sexual, violent or illegal", "We don't tolerate it. We remove it and the person who posted it.")
                rule("flag", "Tell us", "Report or block from the menu on any post. We check reports within a day.")
                if failed { Text("That didn't work. Check your connection and try again.").font(.dm(14)).foregroundStyle(Color.danger) }
                Button {
                    busy = true
                    Task {
                        do { try await cloud.agreeToRules() } catch { failed = true }
                        busy = false
                    }
                } label: { if busy { ProgressView().tint(.cream) } else { Text("I agree") } }
                    .buttonStyle(.filled)
                    .disabled(busy)
            }
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func rule(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Color.oak).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.dm(16, .semibold))
                Text(text).font(.dm(15)).foregroundStyle(Color.oak)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct BlockedPeople: View {
    @Environment(Cloud.self) private var cloud
    @State private var people: [PersonName]?
    @State private var failed = false

    var body: some View {
        Group {
            if let people, !people.isEmpty {
                List(people) { person in
                    HStack {
                        Text("@\(person.username)")
                        Spacer()
                        Button("Unblock") {
                            Task {
                                do { try await cloud.neon?.setBlocked(false, person.id); self.people?.removeAll { $0.id == person.id } } catch { failed = true }
                            }
                        }
                        .font(.dm(15, .medium)).frame(minHeight: Height.tap)
                    }
                    .listRowBackground(Color.beige.opacity(0.6))
                }
                .font(.dm(16)).scrollContentBackground(.hidden)
            } else if people != nil {
                Gate(icon: Image(systemName: "hand.raised"), title: "Nobody", text: "People you block show up here.")
            } else if !failed { ProgressView() } else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.cream)
        .navigationTitle("Blocked people")
        .navigationBarTitleDisplayMode(.inline)
        .alert("That didn't work. Check your connection and try again.", isPresented: $failed) {}
        .task { do { people = try await cloud.neon?.blockedPeople() ?? [] } catch { failed = true } }
    }
}

/// Only reviewers can open this, and the server checks again.
struct ReviewView: View {
    @Environment(Cloud.self) private var cloud
    @State private var posts: [Post]?
    @State private var banning: Post?
    @State private var failed = false

    var body: some View {
        Group {
            if let posts, posts.isEmpty { Gate(icon: Image(systemName: "checkmark.circle"), title: "All done", text: "First looks and reports show up here.") }
            else if let posts { list(posts) }
            else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.cream)
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .alert("That didn't work. Check your connection and try again.", isPresented: $failed) {}
        .alert("Remove @\(banning?.author ?? "") from Community?", isPresented: Binding { banning != nil } set: { if !$0 { banning = nil } }, presenting: banning) { post in
            Button("Cancel", role: .cancel) {}
            Button("Remove for good", role: .destructive) { decide(post, .ban) }
        } message: { _ in Text("All their posts go, and they can't come back with this email. They keep their own closet.") }
    }

    private func list(_ posts: [Post]) -> some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                ForEach(posts) { post in ReviewCard(post: post, onDecide: { decide(post, $0) }, onBan: { banning = post }) }
            }
            .padding(20)
        }
    }

    private func load() async { do { posts = try await cloud.neon?.postsToReview() ?? [] } catch { failed = true } }

    private func decide(_ post: Post, _ verdict: Neon.Verdict) {
        Task {
            do {
                try await cloud.neon?.review(post.id, verdict)
                PostPictures.forget([post])
                posts?.removeAll { $0.id == post.id || (verdict == .ban && $0.authorId == post.authorId) }
                await cloud.refreshStanding()
            } catch { failed = true }
        }
    }
}

private struct ReviewCard: View {
    let post: Post
    let onDecide: (Neon.Verdict) -> Void
    let onBan: () -> Void
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("@\(post.author)").font(.dm(16, .semibold))
            let reasons = post.reasons ?? []
            Text(reasons.isEmpty ? "First look" : reasons.joined(separator: " · ")).font(.dm(14)).foregroundStyle(reasons.isEmpty ? Color.oak : Color.danger)
            if let n = post.blockedBy, n > 0 { Text("Blocked by \(n) \(n == 1 ? "person" : "people")").font(.dm(14)).foregroundStyle(Color.oak) }
            if post.deleted == true { Text("They deleted this after it was reported.").font(.dm(14)).foregroundStyle(Color.oak) }
            PostPicture(post: post, picture: $picture)
            if !post.caption.isEmpty { Text(post.caption).font(.dm(15)) }
            HStack(spacing: 10) {
                Button(reasons.isEmpty ? "Approve" : "Keep") { onDecide(.keep) }.buttonStyle(.filled)
                Button("Remove") { onDecide(.remove) }.buttonStyle(.outline)
            }
            Button("Remove and ban", role: .destructive, action: onBan).font(.dm(15, .medium)).foregroundStyle(Color.danger).frame(maxWidth: .infinity, minHeight: Height.tap)
        }
    }
}
