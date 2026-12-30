import Foundation
import SwiftData
import Testing
@testable import CLO

/// Talks to the real server with a throwaway account. Replaces whoever is signed in on this simulator.
/// Off unless `TEST_RUNNER_NEON_LIVE=1`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NEON_LIVE"] == "1"))
struct NeonLiveTests {
    @Test func accountFromStartToEnd() async throws {
        let neon = try #require(Neon())
        let account = ["email": "\(UUID())@example.com", "password": UUID().uuidString, "name": "test"]
        try await enter(neon, "sign-up/email", account)
        #expect(try await neon.currentUser()?.email == account["email"]?.lowercased())

        let photo = Data((0..<50_000).map { _ in UInt8.random(in: 0...255) })
        let id = UUID()
        try await neon.upload(photo, id: id)
        #expect(try await neon.photo(id) == photo)

        let old = HTTPCookieStorage.shared.cookies(for: neon.auth) ?? []
        #expect(!old.isEmpty)
        await neon.signOut()
        #expect(try await neon.currentUser() == nil)
        old.forEach(HTTPCookieStorage.shared.setCookie)
        #expect(try await neon.currentUser() == nil, "Neon still accepts a signed-out session")

        try await enter(neon, "sign-in/email", account)
        try await neon.deleteAccount()
        #expect(try await neon.currentUser() == nil)
        await #expect(throws: Neon.Failure.self) { try await enter(neon, "sign-in/email", account) }
    }

    private func enter(_ neon: Neon, _ path: String, _ body: [String: String]) async throws {
        var request = URLRequest(url: neon.auth.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://\(neon.auth.host() ?? "")", forHTTPHeaderField: "Origin")
        let (_, response) = try await URLSession.shared.upload(for: request, from: JSONEncoder().encode(body))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Neon.Failure(status: status) }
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
