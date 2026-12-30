import AuthenticationServices
import CryptoKit
import SwiftUI

/// Google's sign-in page in the system sheet. Gives back an ID token that Neon checks; CLO keeps nothing from Google.
struct GoogleSignIn {
    let clientID: String
    /// The token is made out to this one, which is the one Neon knows.
    let serverClientID: String

    struct Token { let value, nonce: String }
    struct Failed: Error {}

    init?(info: [String: Any]? = Bundle.main.infoDictionary) {
        guard let client = info?["GoogleClientID"] as? String, client.hasSuffix(Self.domain),
              let server = info?["GoogleServerClientID"] as? String, server.hasSuffix(Self.domain) else { return nil }
        (clientID, serverClientID) = (client, server)
    }
    private static let domain = ".apps.googleusercontent.com"
    private var scheme: String { "com.googleusercontent.apps." + clientID.dropLast(Self.domain.count) }
    private var redirect: String { scheme + ":/oauth2redirect" }

    private static func random() -> String { Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64URL }

    func page(state: String, nonce: String, verifier: String) -> URL {
        URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!.appending(queryItems: [
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid email profile"), .init(name: "state", value: state), .init(name: "nonce", value: nonce),
            .init(name: "code_challenge", value: Data(SHA256.hash(data: Data(verifier.utf8))).base64URL), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "audience", value: serverClientID), .init(name: "prompt", value: "select_account"),
        ])
    }

    /// Nil unless Google sent it, for this very request.
    static func code(in callback: URL, state: String) -> String? {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { return nil }
        return items.first { $0.name == "code" }?.value
    }

    /// Nil when the person closes the sheet.
    func token(using session: WebAuthenticationSession) async throws -> Token? {
        let state = Self.random(), nonce = Self.random(), verifier = Self.random()
        let callback: URL
        do {
            callback = try await session.authenticate(using: page(state: state, nonce: nonce, verifier: verifier), callback: .customScheme(scheme), additionalHeaderFields: [:])
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin { return nil }
        guard let code = Self.code(in: callback, state: state) else { throw Failed() }

        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "code", value: code), .init(name: "code_verifier", value: verifier),
            .init(name: "grant_type", value: "authorization_code"), .init(name: "redirect_uri", value: redirect), .init(name: "audience", value: serverClientID),
        ]
        let (data, response) = try await URLSession.shared.upload(for: request, from: Data((form.percentEncodedQuery ?? "").utf8))
        struct Reply: Decodable { let id_token: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failed() }
        return Token(value: try JSONDecoder().decode(Reply.self, from: data).id_token, nonce: nonce)
    }
}

private extension Data {
    var base64URL: String { base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
}
