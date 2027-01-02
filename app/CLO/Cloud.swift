import AuthenticationServices
import Observation
import SwiftData
import SwiftUI
import UIKit

/// Who is signed in, and their closet's backup. Accounts are off when Config.xcconfig is empty.
///
/// The phone's closet is the real one; the account keeps a copy. The phone remembers which account and which
/// revision its closet belongs to, and never sends it anywhere else without asking.
@Observable
final class Cloud {
    let neon: Neon?
    private let defaults: UserDefaults
    /// Kept on the phone so a restart without signal stays signed in.
    private var user: Neon.User? {
        didSet {
            defaults.set(try? JSONEncoder().encode(user), forKey: "cloud.user")
            neon?.userID = user?.id
        }
    }
    /// Moves on with every sign-in, sign-out and wipe. Work that began before one stops.
    private var signIns = 0

    /// Where this phone's closet is backed up.
    private struct Link: Codable {
        let owner: UUID
        /// Nil when the phone and the account are out of step, so nothing is sent before the person is asked.
        var revision: Int?
        /// What was last saved, so an unchanged closet isn't sent again.
        var digest: String?
        var savedAt: Date?
        /// Saves whose reply hasn't come. One of them may have arrived.
        var pending: [UUID] = []
    }
    private var link: Link? {
        didSet { defaults.set(try? JSONEncoder().encode(link), forKey: "cloud.link") }
    }

    var userID: UUID? { user?.id }
    var email: String? { user?.email }
    var name: String? { user?.name.flatMap { $0.isEmpty ? nil : $0 } }
    var picture: URL? { user?.image }
    var lastBackup: Date? { isLinked ? link?.savedAt : nil }
    var isConfigured: Bool { neon != nil }
    var isSignedIn: Bool { userID != nil }
    /// This phone's closet backs up to the account that is signed in.
    var isLinked: Bool { userID != nil && link?.owner == userID && link?.revision != nil }
    struct NotConnected: Error {}

    init(neon: Neon? = Neon(), defaults: UserDefaults = .standard) {
        self.neon = neon
        self.defaults = defaults
        guard neon != nil else { return }
        user = defaults.data(forKey: "cloud.user").flatMap { try? JSONDecoder().decode(Neon.User.self, from: $0) }
        neon?.userID = user?.id
        link = defaults.data(forKey: "cloud.link").flatMap { try? JSONDecoder().decode(Link.self, from: $0) }
    }

    /// Renews the session, or signs out if it has ended. Offline changes nothing.
    func listen() async {
        guard let neon, let before = user else { return }
        do {
            let now = try await neon.currentUser()
            guard user == before else { return }
            if let now { user = now } else { forget() }
        } catch {}
    }

    // MARK: Account

    private func clean(_ email: String) -> String { email.trimmingCharacters(in: .whitespaces).lowercased() }

    func sendCode(to email: String) async throws {
        try await neon?.sendCode(to: clean(email))
    }

    func verify(email: String, code: String) async throws {
        guard let neon else { return }
        signIn(try await neon.verify(email: clean(email), code: code))
    }

    /// App Store rule 4.8: with a Google button there has to be an Apple one too. That one needs the paid account.
    var hasGoogle: Bool {
        #if DEBUG
        isConfigured
        #else
        false
        #endif
    }

    /// False when the person closed Google's page.
    func signInWithGoogle(using session: WebAuthenticationSession) async throws -> Bool {
        guard let neon else { return false }
        let page = try await neon.googlePage()
        do {
            let returned = try await session.authenticate(using: page, callback: .customScheme(Neon.returnScheme), additionalHeaderFields: [:])
            signIn(try await neon.verify(returned: returned))
            return true
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin { return false }
    }

    private func signIn(_ new: Neon.User) {
        forget()
        user = new
    }

    func signOut() async {
        forget()
        await neon?.signOut()
    }

    func deleteAccount() async throws {
        try await neon?.deleteAccount()
        // The link stays, so whoever signs in next is asked before getting these clothes.
        forget()
    }

    /// The link stays: the same person may come back, and somebody else is asked first.
    private func forget() {
        user = nil
        standing = nil
        PostPictures.forgetAll()
        question = nil
        putOff = false
        signIns += 1
        running?.cancel()
    }

    // MARK: Backup

    /// Two closets and no safe way to pick one. The person decides.
    enum Question: Equatable {
        /// The account's closet isn't the one on this phone.
        case twoClosets(revision: Int, pieces: Int)
        /// This phone's closet was backed up to somebody else's account.
        case anotherAccount(revision: Int)
    }
    private(set) var question: Question?
    /// Until CLO is opened again, or the person taps Backup.
    private var putOff = false
    func notNow() { (question, putOff) = (nil, true) }

    /// `question` is set, and nothing was changed.
    struct Asked: Error {}
    /// The phone's closet was changed while the account's was on its way.
    struct Edited: Error {}

    private var running: Task<Void, any Error>?
    var isBackingUp: Bool { running != nil }
    /// True while a closet is on its way in. Nothing on the phone should be opened or changed.
    private(set) var isRestoring = false

    /// When CLO opens or closes. New photos wait for Wi-Fi, and the backup with them.
    func keepUp(_ context: ModelContext) async {
        guard isSignedIn, question == nil, !putOff, !isRestoring else { return }
        _ = try? await connect(context, cellular: false)
    }

    /// Fills an empty phone, backs up, or sets `question`. Returns pieces brought back.
    @discardableResult
    func connect(_ context: ModelContext, cellular: Bool = true) async throws -> Int {
        guard let neon, let me = userID else { throw NotConnected() }
        if !isLinked {
            let mine = signIns, before = try SavedCloset(from: context)
            let theirs = try await neon.closet()
            guard mine == signIns else { throw CancellationError() }
            if let theirs, before.isEmpty { return try await bring(theirs, to: context, over: before) }
            if let theirs, !theirs.data.isEmpty {
                question = .twoClosets(revision: theirs.revision, pieces: theirs.data.items.count)
                throw Asked()
            }
            if let link, link.owner != me, !before.isEmpty {
                question = .anotherAccount(revision: theirs?.revision ?? 0)
                throw Asked()
            }
            link = Link(owner: me, revision: theirs?.revision ?? 0)
        }
        try await backup(context, cellular: cellular)
        return 0
    }

    /// Answers `question`: the account's closet replaces the phone's.
    @discardableResult
    func useAccountCloset(_ context: ModelContext) async throws -> Int {
        guard let neon, case .twoClosets(let revision, _) = question else { throw NotConnected() }
        question = nil
        let mine = signIns, before = try SavedCloset(from: context)
        let theirs = try await neon.closet()
        guard mine == signIns else { throw CancellationError() }
        guard let theirs else { throw NotConnected() }
        // Not the closet the person was told about any more.
        guard theirs.revision == revision else {
            question = .twoClosets(revision: theirs.revision, pieces: theirs.data.items.count)
            throw Asked()
        }
        return try await bring(theirs, to: context, over: before)
    }

    /// Answers `question`: the phone's closet replaces the account's, but only the one the person was told about.
    func usePhoneCloset(_ context: ModelContext) async throws {
        guard let me = userID, let asked = question else { throw NotConnected() }
        let mine = signIns, before = link
        let revision = switch asked { case .twoClosets(let r, _), .anotherAccount(let r): r }
        question = nil
        link = Link(owner: me, revision: revision)
        do { try await backup(context) } catch {
            // It didn't happen, so it mustn't happen later without a word.
            if mine == signIns, link?.savedAt == nil {
                link = before
                if question == nil { question = asked }
            }
            throw error
        }
    }

    /// One at a time. A second one waits, then sends what the first one missed.
    func backup(_ context: ModelContext, cellular: Bool = true) async throws {
        while let running { _ = try? await running.value }
        guard isLinked else { throw NotConnected() }
        let task = Task {
            // Cleared in here, before anyone waiting wakes up. Otherwise they'd loop on a finished task forever.
            defer { running = nil }
            try await send(context, cellular: cellular)
        }
        running = task
        try await task.value
    }

    private func send(_ context: ModelContext, cellular: Bool) async throws {
        guard let neon, let me = userID else { throw NotConnected() }
        let mine = signIns
        func check() throws { guard mine == signIns, isLinked else { throw CancellationError() } }

        let write = UUID()
        for _ in 0..<5 {
            // Pieces come and go while photos upload, so look again each time.
            while let item = try context.fetch(FetchDescriptor<Item>()).first(where: { $0.photoName == nil || $0.photoName!.hasSuffix(".png") }) {
                if let asset = Sample.asset(of: item) { item.photoName = asset; continue }
                try await upload(item.id, from: context, to: neon, cellular: cellular, check)
            }
            try context.save()
            let closet = try SavedCloset(from: context), digest = try closet.digest()
            guard digest != link?.digest || link?.pending.isEmpty == false else { return }

            if let pending = link?.pending, !pending.contains(write) { link?.pending = pending.suffix(20) + [write] }
            let reply = try await neon.save(.init(baseRevision: link?.revision ?? 0, format: SavedCloset.format, writeId: .init(write), data: closet))
            try check()
            switch reply {
            case .saved(let revision):
                link = Link(owner: me, revision: revision, digest: digest, savedAt: .now)
                return
            case .changed(let revision, let theirs):
                // Our own earlier save. Only its reply was lost.
                if let theirs, link?.pending.contains(theirs) == true { link?.revision = revision; continue }
                let other = try await neon.closet()
                try check()
                // The account has none, so there is nothing to lose.
                guard let other else { link?.revision = 0; continue }
                link?.revision = nil
                question = .twoClosets(revision: other.revision, pieces: other.data.items.count)
                throw Asked()
            case .missingPhotos(let names):
                for item in try context.fetch(FetchDescriptor<Item>()) where item.photoName.map(names.contains) == true { item.photoName = nil }
            case .newerFormat:
                throw Neon.NewerFormat()
            }
        }
        throw Neon.Failure(status: 409)
    }

    private func upload(_ id: UUID, from context: ModelContext, to neon: Neon, cellular: Bool, _ check: () throws -> Void) async throws {
        func item() throws -> Item? { try context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first }
        guard let data = try item()?.imageData else { return }
        guard let jpeg = await BackupPhoto.pack(data) else { throw SavedCloset.Unreadable() }
        try check()
        let name = Neon.photoName(jpeg, item: id)
        try await neon.upload(jpeg, name: name, cellular: cellular)
        try check()
        // It may have been deleted meanwhile.
        try item()?.photoName = name
    }

    /// Downloads everything first, then swaps the closets in one go.
    private func bring(_ theirs: Neon.Backup, to context: ModelContext, over before: SavedCloset) async throws -> Int {
        guard let neon, let me = userID else { throw NotConnected() }
        isRestoring = true
        defer { isRestoring = false }
        let mine = signIns, names = theirs.data.photos
        var photos: [String: Data] = [:]
        for start in stride(from: 0, to: names.count, by: 20) {
            let some = Array(names[start..<min(start + 20, names.count)])
            let links = try await neon.photoLinks(some)
            try await withThrowingTaskGroup(of: (String, Data).self) { group in
                for (name, link) in links {
                    group.addTask {
                        let data = try await neon.photo(at: link)
                        // The first backups were plain PNGs.
                        guard let photo = name.hasSuffix(".png") ? data : await BackupPhoto.unpack(data) else { throw SavedCloset.Unreadable() }
                        return (name, photo)
                    }
                }
                for try await (name, data) in group { photos[name] = data }
            }
        }
        guard mine == signIns else { throw CancellationError() }
        guard try SavedCloset(from: context) == before else { throw Edited() }
        // Let go first. If CLO is closed right here, it asks next time instead of trusting the wrong link.
        link = Link(owner: me)
        try theirs.data.replaceCloset(in: context, photos: photos)
        link = Link(owner: me, revision: theirs.revision, digest: try SavedCloset(from: context).digest(), savedAt: .now)
        return theirs.data.items.count
    }

    /// The account has all of this phone's closet, so deleting it here loses nothing.
    func isSafe(_ context: ModelContext) -> Bool { isLinked && link?.digest != nil && link?.digest == (try? SavedCloset(from: context).digest()) }

    /// Call before deleting: an empty phone must not replace the backup. Whose clothes these were is kept until they're gone.
    func willWipePhone() {
        signIns += 1
        link?.revision = nil
        link?.digest = nil
    }
    func didWipePhone() { link = nil }

    // MARK: Community

    private(set) var standing: Standing?
    /// Nil until the server has answered.
    var hasCommunity: Bool? { standing?.open }
    var username: String? { standing?.username }

    /// Offline keeps the last answer.
    func refreshStanding() async {
        guard let neon else { standing = Standing(open: false); return }
        let mine = signIns
        let now = isSignedIn ? try? await neon.standing() : (try? await neon.isCommunityOpen()).map { Standing(open: $0) }
        if mine == signIns, let now { standing = now }
    }

    func agreeToRules() async throws {
        try await neon?.agree()
        await refreshStanding()
    }

    func setUsername(_ name: String) async throws {
        try await neon?.setUsername(name.lowercased().trimmingCharacters(in: .whitespaces))
        await refreshStanding()
    }
}
