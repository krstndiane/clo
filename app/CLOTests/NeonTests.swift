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
        return try await neon.verify(email: email, code: try await code(for: email))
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

    @Test func accountFromStartToEnd() async throws {
        let neon = try Self.neon()
        let user = try await Self.signIn(neon)
        neon.userID = user.id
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
        let context = ModelContext(try CLOApp.closet(at: URL.temporaryDirectory.appending(path: "\(UUID()).store")))
        #expect(Sample.load(into: context) == Sample.pieces.count)
        #expect(Sample.load(into: context) == 0)
    }
}

struct GoogleSignInTests {
    private let google = GoogleSignIn(info: ["GoogleClientID": "1-ios.apps.googleusercontent.com", "GoogleServerClientID": "1-web.apps.googleusercontent.com"])

    @Test func asksGoogleOnlyForNameAndEmail() throws {
        let page = try #require(google).page(state: "s", nonce: "n", verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let items = Dictionary(uniqueKeysWithValues: try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems).map { ($0.name, $0.value) })
        #expect(items["scope"] == "openid email profile" && items["redirect_uri"] == "com.googleusercontent.apps.1-ios:/oauth2redirect")
        // The example in RFC 7636.
        #expect(items["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(GoogleSignIn(info: ["GoogleClientID": "", "GoogleServerClientID": ""]) == nil)
    }

    @Test func takesOnlyTheAnswerToItsOwnQuestion() {
        func code(_ s: String) -> String? { GoogleSignIn.code(in: URL(string: "x:/oauth2redirect?" + s)!, state: "mine") }
        #expect(code("state=mine&code=abc") == "abc")
        #expect(code("state=other&code=abc") == nil && code("code=abc") == nil && code("state=mine&error=access_denied") == nil)
    }
}
