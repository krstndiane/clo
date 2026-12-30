import CryptoKit
import Foundation

/// Neon: email-code sign-in, and the server in `server/`.
/// The session is a cookie. URLSession keeps it across restarts and stores the renewed one.
final class Neon {
    struct User: Codable, Equatable { let id: UUID; let email: String }
    struct Failure: Error { let status: Int }

    let auth: URL
    let api: URL
    private var token: (value: String, until: Date)?

    init?(info: [String: Any]? = Bundle.main.infoDictionary) {
        func url(_ key: String) -> URL? {
            (info?[key] as? String).flatMap(URL.init(string:)).flatMap { $0.host == nil ? nil : $0 }
        }
        guard let auth = url("NeonAuthURL"), let api = url("NeonAPIURL") else { return nil }
        self.auth = auth
        self.api = api
    }

    // MARK: Sign-in

    func sendCode(to email: String) async throws {
        try await post("email-otp/send-verification-otp", ["email": email, "type": "sign-in"])
    }

    func verify(email: String, code: String) async throws -> User {
        struct Reply: Decodable { let user: User }
        let data = try await post("sign-in/email-otp", ["email": email, "otp": code])
        return try JSONDecoder().decode(Reply.self, from: data).user
    }

    /// Nil when the session has ended. Throws when it can't tell, such as offline.
    func currentUser() async throws -> User? {
        struct Reply: Decodable { let user: User }
        let data = try await send(URLRequest(url: auth.appending(path: "get-session")))
        return try JSONDecoder().decode(Reply?.self, from: data)?.user
    }

    /// The phone forgets at once. Telling Neon can fail offline, and must not touch a newer session.
    func signOut() async {
        let cookies = HTTPCookieStorage.shared.cookies(for: auth) ?? []
        forget()
        _ = try? await post("sign-out", [:], cookies: cookies)
    }

    // MARK: Server

    /// A changed picture gets a new name, so a saved closet never points at the wrong one.
    static func photoName(_ png: Data, item: UUID) -> String {
        let hash = SHA256.hash(data: png).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(item.uuidString.lowercased())-\(hash).png"
    }

    func upload(_ png: Data, name: String) async throws {
        try await call("PUT", "photos/\(name)", body: png)
    }

    /// Links that work for five minutes. Names the server doesn't have are left out.
    func photoLinks(_ names: [String]) async throws -> [String: URL] {
        struct Reply: Decodable { let links: [String: URL] }
        let data = try await call("POST", "photos/links", body: JSONEncoder().encode(["names": names]))
        return try JSONDecoder().decode(Reply.self, from: data).links
    }

    func deleteAccount() async throws {
        try await call("DELETE", "me")
        forget()
    }

    // MARK: Requests

    /// Tokens last 15 minutes.
    private func bearer() async throws -> String {
        if let token, token.until > .now { return token.value }
        struct Reply: Decodable { let token: String }
        let data = try await send(URLRequest(url: auth.appending(path: "token")))
        let value = try JSONDecoder().decode(Reply.self, from: data).token
        token = (value, .now + 10 * 60)
        return value
    }

    @discardableResult
    private func call(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: api.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(try await bearer())", forHTTPHeaderField: "Authorization")
        return try await send(request, body: body)
    }

    @discardableResult
    private func post(_ path: String, _ body: [String: String], cookies: [HTTPCookie]? = nil) async throws -> Data {
        var request = URLRequest(url: auth.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Neon refuses a cookie without a trusted Origin. Its own address is always trusted.
        request.setValue("\(auth.scheme ?? "https")://\(auth.host() ?? "")", forHTTPHeaderField: "Origin")
        if let cookies {
            request.httpShouldHandleCookies = false
            request.setValue(HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], forHTTPHeaderField: "Cookie")
        }
        return try await send(request, body: JSONEncoder().encode(body))
    }

    @discardableResult
    private func send(_ request: URLRequest, body: Data? = nil) async throws -> Data {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = if let body { try await URLSession.shared.upload(for: request, from: body) } else { try await URLSession.shared.data(for: request) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= status else { throw Failure(status: status) }
        return data
    }

    private func forget() {
        token = nil
        HTTPCookieStorage.shared.cookies(for: auth)?.forEach(HTTPCookieStorage.shared.deleteCookie)
    }
}
