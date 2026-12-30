import Foundation
import Observation
import Supabase
import SwiftData

struct Post: Identifiable, Decodable, Hashable {
    struct Author: Decodable, Hashable { let username: String }
    struct Like: Decodable, Hashable { let user_id: UUID }
    let id: UUID
    let user_id: UUID
    let caption: String
    let image_path: String
    let created_at: Date
    let profiles: Author?
    let likes: [Like]

    var username: String { profiles?.username ?? "someone" }
}

/// Neon: accounts. Supabase, until the Neon server replaces it: backup and community. Accounts are off when Config.xcconfig is empty.
@Observable
final class Cloud {
    let client: SupabaseClient?
    let neon: Neon?
    /// Kept on the phone so a restart without signal stays signed in.
    private var user: Neon.User? {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(user), forKey: "cloud.user") }
    }
    var userID: UUID? { user?.id }
    var email: String? { user?.email }
    private(set) var username: String?
    private(set) var lastBackup: Date? {
        didSet { UserDefaults.standard.set(lastBackup, forKey: "cloud.lastBackup") }
    }

    var isConfigured: Bool { neon != nil }
    var isSignedIn: Bool { userID != nil }
    /// False until backup and Community move to Neon. Their screens stay hidden, and nothing pretends to save.
    var hasServer: Bool { client != nil }
    struct NotConnected: Error {}

    init(neon: Neon? = Neon()) {
        self.neon = neon
        let info = Bundle.main.infoDictionary
        if let s = info?["SupabaseURL"] as? String, let url = URL(string: s), url.host != nil,
           let key = info?["SupabaseAnonKey"] as? String, !key.isEmpty {
            client = SupabaseClient(supabaseURL: url, supabaseKey: key)
        } else {
            client = nil
        }
        lastBackup = UserDefaults.standard.object(forKey: "cloud.lastBackup") as? Date
        if neon != nil, let saved = UserDefaults.standard.data(forKey: "cloud.user") {
            user = try? JSONDecoder().decode(Neon.User.self, from: saved)
        }
    }

    /// Renews the session, or signs out if it has ended. Offline changes nothing.
    func listen() async {
        guard let neon, let before = user else { return }
        do {
            let now = try await neon.currentUser()
            guard user == before else { return }
            if let now { user = now } else { forget() }
        } catch {}
        if user != nil { await loadProfile() }
    }

    // MARK: Account

    private func clean(_ email: String) -> String { email.trimmingCharacters(in: .whitespaces).lowercased() }

    func sendCode(to email: String) async throws {
        try await neon?.sendCode(to: clean(email))
    }

    func verify(email: String, code: String) async throws {
        guard let neon else { return }
        user = try await neon.verify(email: clean(email), code: code)
        await loadProfile()
    }

    func signOut() async {
        forget()
        await neon?.signOut()
    }

    private func loadProfile() async {
        struct Row: Decodable { let username: String }
        guard let client, let userID else { return }
        let rows: [Row]? = try? await client.from("profiles").select("username").eq("id", value: userID).execute().value
        username = rows?.first?.username
    }

    func setUsername(_ name: String) async throws {
        guard let client, let userID else { throw NotConnected() }
        let clean = name.lowercased().trimmingCharacters(in: .whitespaces)
        try await client.from("profiles").upsert(["id": userID.uuidString, "username": clean]).execute()
        username = clean
    }

    func deleteAccount() async throws {
        try await neon?.deleteAccount()
        forget()
    }

    private func forget() {
        user = nil
        username = nil
        lastBackup = nil
        restorePending = false
    }

    // MARK: Backup

    private struct ItemRow: Codable {
        let id: UUID; let name: String; let category: String; let color: String; let warmth: String
        let closed: Bool; let campus_ok: Bool; let added: Date; let last_worn: Date?; let worn_count: Int
    }
    private struct LookRow: Codable { let id: UUID; let item_ids: [UUID]; let saved: Date }
    private struct PlanRow: Codable { let day: String; let item_ids: [UUID] }
    private struct ClashRow: Codable, Hashable { let first: UUID; let second: UUID }

    /// Set when an empty phone signs in, cleared when its closet is back. Until then a backup would erase the account's copy.
    var restorePending: Bool {
        get { UserDefaults.standard.bool(forKey: "cloud.restorePending") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.restorePending") }
    }
    struct RestoreFirst: Error {}
    /// Moves on when the phone is wiped, so a restore still downloading doesn't bring the clothes back.
    private var wipes = 0
    func phoneWiped() { wipes += 1 }

    // ponytail: this phone is the source of truth (backup, not two-way sync). Two-way merge needs per-row updated_at.
    func backup(_ context: ModelContext) async throws {
        guard let client, let userID else { throw NotConnected() }
        guard !restorePending else { throw RestoreFirst() }
        let items = try context.fetch(FetchDescriptor<Item>())
        let looks = try context.fetch(FetchDescriptor<Look>())
        let plans = try context.fetch(FetchDescriptor<Plan>())
        let clashes = Set(try context.fetch(FetchDescriptor<Clash>()).map { ClashRow(first: $0.first, second: $0.second) })

        for item in items where !item.uploaded {
            try await client.storage.from("closet").upload("\(userID.uuidString)/\(item.id.uuidString).png", data: item.imageData,
                                                            options: FileOptions(contentType: "image/png", upsert: true))
            item.uploaded = true
        }
        try await client.from("items").upsert(items.map {
            ItemRow(id: $0.id, name: $0.name, category: $0.categoryRaw, color: $0.color, warmth: $0.warmthRaw, closed: $0.closed,
                    campus_ok: $0.campusOK, added: $0.added, last_worn: $0.lastWorn, worn_count: $0.wornCount)
        }).execute()
        try await client.from("looks").upsert(looks.map { LookRow(id: $0.id, item_ids: $0.itemIDs, saved: $0.saved) }).execute()
        try await client.from("plans").upsert(plans.map { PlanRow(day: Plan.key($0.day), item_ids: $0.itemIDs) }).execute()

        // Drop what was deleted here.
        struct ID: Decodable { let id: UUID }
        let remote: [ID] = try await client.from("items").select("id").execute().value
        let gone = Set(remote.map(\.id)).subtracting(items.map(\.id))
        if !gone.isEmpty {
            try await client.from("items").delete().in("id", values: gone.map(\.uuidString)).execute()
            _ = try? await client.storage.from("closet").remove(paths: gone.map { "\(userID.uuidString)/\($0.uuidString).png" })
        }
        let remoteLooks: [ID] = try await client.from("looks").select("id").execute().value
        let goneLooks = Set(remoteLooks.map(\.id)).subtracting(looks.map(\.id))
        if !goneLooks.isEmpty { try await client.from("looks").delete().in("id", values: goneLooks.map(\.uuidString)).execute() }
        struct Day: Decodable { let day: String }
        let remotePlans: [Day] = try await client.from("plans").select("day").execute().value
        let gonePlans = Set(remotePlans.map(\.day)).subtracting(plans.map { Plan.key($0.day) })
        if !gonePlans.isEmpty { try await client.from("plans").delete().in("day", values: Array(gonePlans)).execute() }
        try await client.rpc("replace_clashes", params: ["pairs": Array(clashes)]).execute()
        lastBackup = .now
    }

    /// Fills an empty phone from the account, all of it or none of it. Returns pieces restored.
    func restore(_ context: ModelContext) async throws -> Int {
        guard let client, let userID else { throw NotConnected() }
        let started = wipes
        let rows: [ItemRow] = try await client.from("items").select().execute().value
        var items: [Item] = []
        for r in rows {
            let data = try await client.storage.from("closet").download(path: "\(userID.uuidString)/\(r.id.uuidString).png")
            let item = Item(name: r.name, category: Category(rawValue: r.category) ?? .top, color: r.color,
                            warmth: Warmth(rawValue: r.warmth) ?? .medium, closed: r.closed, imageData: data)
            item.id = r.id
            item.campusOK = r.campus_ok
            item.added = r.added
            item.lastWorn = r.last_worn
            item.wornCount = r.worn_count
            item.uploaded = true
            items.append(item)
        }
        let looks: [LookRow] = try await client.from("looks").select().execute().value
        let plans: [PlanRow] = try await client.from("plans").select().execute().value
        let clashes: [ClashRow] = try await client.from("clashes").select().execute().value

        guard started == wipes else { throw CancellationError() }
        // Everything arrived. Nothing below can fail halfway.
        items.forEach(context.insert)
        for l in looks {
            let look = Look(itemIDs: l.item_ids)
            look.id = l.id
            look.saved = l.saved
            context.insert(look)
        }
        for p in plans {
            if let day = Plan.date(p.day) { context.insert(Plan(day: day, itemIDs: p.item_ids)) }
        }
        for c in clashes { context.insert(Clash(Pair(c.first, c.second))) }
        try Sample.mark(in: context)
        restorePending = false
        lastBackup = .now
        return items.count
    }

    // MARK: Community

    // ponytail: likes come back as rows and are counted here; swap for a count view past a few thousand likes per post.
    func feed(mine: Bool = false) async throws -> [Post] {
        guard let client else { return [] }
        var query = client.from("posts").select("id, user_id, caption, image_path, created_at, profiles(username), likes(user_id)")
        if mine, let userID { query = query.eq("user_id", value: userID) }
        return try await query.order("created_at", ascending: false).limit(50).execute().value
    }

    func imageURL(_ post: Post) -> URL? {
        try? client?.storage.from("posts").getPublicURL(path: post.image_path)
    }

    func publish(image: Data, caption: String) async throws {
        guard let client, let userID else { throw NotConnected() }
        let path = "\(userID.uuidString)/\(UUID().uuidString).jpg"
        try await client.storage.from("posts").upload(path, data: image, options: FileOptions(contentType: "image/jpeg"))
        try await client.from("posts").insert(["caption": caption, "image_path": path]).execute()
    }

    func setLiked(_ liked: Bool, post: Post) async throws {
        guard let client, let userID else { return }
        if liked {
            try await client.from("likes").insert(["post_id": post.id.uuidString]).execute()
        } else {
            try await client.from("likes").delete().eq("post_id", value: post.id).eq("user_id", value: userID).execute()
        }
    }

    func report(_ post: Post, reason: String) async throws {
        try await client?.from("reports").insert(["post_id": post.id.uuidString, "reason": reason]).execute()
    }

    func block(_ post: Post) async throws {
        try await client?.from("blocks").insert(["blocked_id": post.user_id.uuidString]).execute()
    }

    func delete(_ post: Post) async throws {
        guard let client else { return }
        _ = try? await client.storage.from("posts").remove(paths: [post.image_path])
        try await client.from("posts").delete().eq("id", value: post.id).execute()
    }
}
