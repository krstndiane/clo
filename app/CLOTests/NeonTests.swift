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
        try await patiently { try await neon.sendCode(to: email) }
        let code = try await code(for: email)
        return try await patiently { try await neon.verify(email: email, code: code) }
    }

    /// Neon slows down one address that signs in many people. Tests do.
    static func patiently<T>(_ work: () async throws -> T) async throws -> T {
        for _ in 0..<25 {
            do { return try await work() } catch let e as Neon.Failure where e.status == 429 { try await Task.sleep(for: .seconds(3)) }
        }
        return try await work()
    }

    static func code(for email: String) async throws -> String {
        let mailbox = try #require(URL(string: "\(env["MAILBOX_URL"]!)?email=\(email)"))
        for _ in 0..<20 {
            let (data, response) = try await URLSession.shared.data(from: mailbox)
            if (response as? HTTPURLResponse)?.statusCode == 200 { return String(decoding: data, as: UTF8.self) }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw URLError(.timedOut)
    }

    static func neon(for user: UUID? = nil) throws -> Neon {
        let neon = try #require(Neon(info: ["NeonAuthURL": env["NEON_AUTH_URL"] ?? "", "NeonAPIURL": env["NEON_API_URL"] ?? ""]))
        neon.userID = user
        return neon
    }

    /// As far as a test can go: the rest needs a person and a Google password.
    @Test func googlePageOpensAndAStrayAnswerIsRefused() async throws {
        let neon = try Self.neon()
        let page = try await neon.googlePage()
        #expect(page.host() == neon.auth.host())
        #expect((HTTPCookieStorage.shared.cookies(for: neon.auth) ?? []).contains { $0.name.hasSuffix("session_challenge") })
        for answer in ["code=made-up", "error=access_denied", ""] {
            await #expect(throws: Neon.Failure.self) { _ = try await neon.verify(returned: URL(string: "app.clo.signin://done?\(answer)")!) }
        }
    }

    @Test func accountFromStartToEnd() async throws {
        let neon = try Self.neon()
        let user = try await Self.signIn(neon)
        neon.userID = user.id
        #expect(try await neon.currentUser() == user)

        let photo = try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20)) }.jpegData(compressionQuality: 0.8))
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
        neon.userID = try await Self.signIn(neon, as: user.email).id
        #expect(neon.userID != user.id)
        try await neon.deleteAccount()
    }
}

struct CloudTests {
    @Test func offlineRestartStaysSignedIn() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let user = Neon.User(id: UUID(), email: "a@example.com")
        defaults.set(try JSONEncoder().encode(user), forKey: "cloud.user")
        let nowhere = Neon(info: ["NeonAuthURL": "https://127.0.0.1:1", "NeonAPIURL": "https://127.0.0.1:1"])

        let cloud = Cloud(neon: nowhere, defaults: defaults)
        await cloud.listen()
        #expect(cloud.userID == user.id)

        await cloud.signOut()
        #expect(!cloud.isSignedIn)
        #expect(!Cloud(neon: nowhere, defaults: defaults).isSignedIn)
    }
}

struct SampleTests {
    @Test func samplePiecesAreAddedOnce() throws {
        let container = try CLOApp.closet(at: URL.temporaryDirectory.appending(path: "\(UUID()).store"))
        defer { withExtendedLifetime(container) {} }
        let context = container.mainContext
        #expect(Sample.load(into: context) == Sample.pieces.count)
        #expect(Sample.load(into: context) == 0)
    }
}

