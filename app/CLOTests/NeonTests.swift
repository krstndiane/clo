import Foundation
import SwiftData
import Testing
import UIKit
@testable import CLO

/// Signs in for real, with a made-up address, on the server's test copy. Replaces whoever is signed in on this simulator.
/// Runs only when `TEST_RUNNER_NEON_AUTH_URL`, `_NEON_API_URL` and `_MAILBOX_URL` are set. See server/README.md.
nonisolated private let env = ProcessInfo.processInfo.environment

@Suite(.enabled(if: env["MAILBOX_URL"] != nil), .serialized)
struct NeonLiveTests {
    static func signIn(_ neon: Neon, as email: String = "\(UUID().uuidString.lowercased())@example.com") async throws -> Neon.User {
        try await neon.sendCode(to: email)
        let mailbox = try #require(URL(string: "\(env["MAILBOX_URL"]!)?email=\(email)"))
        let code = String(decoding: try await URLSession.shared.data(from: mailbox).0, as: UTF8.self)
        return try await neon.verify(email: email, code: code)
    }

    static func neon() throws -> Neon {
        try #require(Neon(info: ["NeonAuthURL": env["NEON_AUTH_URL"] ?? "", "NeonAPIURL": env["NEON_API_URL"] ?? ""]))
    }

    @Test func accountFromStartToEnd() async throws {
        let neon = try Self.neon()
        let user = try await Self.signIn(neon)
        #expect(try await neon.currentUser() == user)

        let photo = try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20)) }.pngData())
        let name = Neon.photoName(photo, item: UUID())
        try await neon.upload(photo, name: name)
        let link = try #require(try await neon.photoLinks([name])[name])
        #expect(try await URLSession.shared.data(from: link).0 == photo)

        let old = HTTPCookieStorage.shared.cookies(for: neon.auth) ?? []
        #expect(!old.isEmpty)
        await neon.signOut()
        #expect(try await neon.currentUser() == nil)
        old.forEach(HTTPCookieStorage.shared.setCookie)
        #expect(try await neon.currentUser() == nil, "Neon still accepts a signed-out session")

        #expect(try await Self.signIn(neon, as: user.email) == user)
        try await neon.deleteAccount()
        #expect(try await neon.currentUser() == nil)
        #expect(try await Self.signIn(neon, as: user.email).id != user.id)
        try await neon.deleteAccount()
    }
}

@Suite(.serialized)
struct CloudTests {
    @Test func offlineRestartStaysSignedIn() async throws {
        let defaults = UserDefaults.standard
        let before = defaults.data(forKey: "cloud.user")
        defer { defaults.set(before, forKey: "cloud.user") }
        let user = Neon.User(id: UUID(), email: "a@example.com")
        defaults.set(try JSONEncoder().encode(user), forKey: "cloud.user")
        let nowhere = Neon(info: ["NeonAuthURL": "https://127.0.0.1:1", "NeonAPIURL": "https://127.0.0.1:1"])

        let cloud = Cloud(neon: nowhere)
        await cloud.listen()
        #expect(cloud.userID == user.id)

        await cloud.signOut()
        #expect(!cloud.isSignedIn)
        #expect(!Cloud(neon: nowhere).isSignedIn)
    }
}

struct SampleTests {
    @Test func samplePiecesAreAddedOnce() throws {
        let context = ModelContext(try CLOApp.closet(at: URL.temporaryDirectory.appending(path: "\(UUID()).store")))
        #expect(Sample.load(into: context) == Sample.pieces.count)
        #expect(Sample.load(into: context) == 0)
    }
}
