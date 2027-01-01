import CryptoKit
import Foundation

/// Neon: email-code sign-in, and the server in `server/`.
/// The session is a cookie. URLSession keeps it across restarts and stores the renewed one.
final class Neon {
    struct User: Codable, Equatable {
        let id: UUID
        let email: String
        /// Only from Google.
        var name: String?
        var image: URL?
    }
    struct Failure: Error { let status: Int; var body = Data() }

    let auth: URL
    let api: URL
    /// Who CLO thinks is signed in. A token for anybody else is never used.
    var userID: UUID?
    private var token: (value: String, until: Date)?
    /// Moves on when somebody signs in or out, so a slow reply can't be used for the next person.
    private var session = 0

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
        try signedIn(try await post("sign-in/email-otp", ["email": email, "otp": code]))
    }

    /// Neon runs Google's page. It ends at our server, which sends the phone back here with a one-time code.
    /// The code is useless without the cookie from the first call, so another app that catches it gets nothing.
    static let returnScheme = "app.clo.signin"

    func googlePage() async throws -> URL {
        struct Body: Encodable { let provider = "google"; let callbackURL, errorCallbackURL: URL; let disableRedirect = true }
        struct Reply: Decodable { let url: URL }
        let back = api.appending(path: "signed-in")
        let data = try await post("sign-in/social", Body(callbackURL: back, errorCallbackURL: back), from: api)
        return try JSONDecoder().decode(Reply.self, from: data).url
    }

    func verify(returned: URL) async throws -> User {
        let items = URLComponents(url: returned, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw Failure(status: 401) }
        let page = auth.appending(path: "get-session").appending(queryItems: [.init(name: "neon_auth_session_verifier", value: code)])
        return try signedIn(try await send(URLRequest(url: page)))
    }

    private func signedIn(_ data: Data) throws -> User {
        struct Reply: Decodable { let user: User }
        session += 1
        token = nil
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
        _ = try? await post("sign-out", [String: String](), cookies: cookies)
    }

    // MARK: Server

    struct Backup: Decodable { let revision: Int; let format: Int; let data: SavedCloset }
    struct Save: Encodable { let baseRevision: Int; let format: Int; let writeId: SavedCloset.ID; let data: SavedCloset }
    enum SaveReply: Equatable {
        case saved(revision: Int)
        /// Another phone saved since. `writeID` is that save's.
        case changed(revision: Int, writeID: UUID?)
        case newerFormat
        case missingPhotos([String])
    }

    /// Nil when the account has none yet.
    func closet() async throws -> Backup? {
        do {
            let data = try await call("GET", "closet")
            struct Format: Decodable { let format: Int }
            guard try JSONDecoder().decode(Format.self, from: data).format <= SavedCloset.format else { throw NewerFormat() }
            return try JSONDecoder().decode(Backup.self, from: data)
        } catch let e as Failure where e.status == 404 { return nil }
    }
    struct NewerFormat: Error {}

    func save(_ save: Save) async throws -> SaveReply {
        struct Reply: Decodable { var revision: Int?; var error: String?; var writeId: UUID?; var missing: [String]? }
        do {
            let reply = try JSONDecoder().decode(Reply.self, from: try await call("PUT", "closet", body: JSONEncoder().encode(save)))
            return .saved(revision: reply.revision ?? 0)
        } catch let e as Failure where e.status == 409 || e.status == 422 {
            let reply = try JSONDecoder().decode(Reply.self, from: e.body)
            if let missing = reply.missing { return .missingPhotos(missing) }
            return reply.error == "newer format" ? .newerFormat : .changed(revision: reply.revision ?? 0, writeID: reply.writeId)
        }
    }

    /// A changed picture gets a new name, so a saved closet never points at the wrong one.
    static func photoName(_ jpeg: Data, item: UUID) -> String {
        let hash = SHA256.hash(data: jpeg).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(item.uuidString.lowercased())-\(hash).jpg"
    }

    func upload(_ jpeg: Data, name: String, cellular: Bool = true) async throws {
        try await call("PUT", "photos/\(name)", body: jpeg, cellular: cellular)
    }

    func photo(at link: URL) async throws -> Data { try await send(URLRequest(url: link)) }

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

    private static func owner(of token: String) -> UUID? {
        struct Claims: Decodable { let sub: UUID }
        let part = token.split(separator: ".").dropFirst().first ?? ""
        let base64 = part.replacing("-", with: "+").replacing("_", with: "/")
        let padded = base64.padding(toLength: (base64.count + 3) / 4 * 4, withPad: "=", startingAt: 0)
        return Data(base64Encoded: padded).flatMap { try? JSONDecoder().decode(Claims.self, from: $0) }?.sub
    }

    /// Tokens last 15 minutes.
    private func bearer(_ mine: Int) async throws -> String {
        if let token, token.until > .now { return token.value }
        struct Reply: Decodable { let token: String }
        let data = try await send(URLRequest(url: auth.appending(path: "token")))
        guard mine == session else { throw CancellationError() }
        let value = try JSONDecoder().decode(Reply.self, from: data).token
        guard Self.owner(of: value) == userID else { throw CancellationError() }
        token = (value, .now + 10 * 60)
        return value
    }

    @discardableResult
    func call(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, cellular: Bool = true) async throws -> Data {
        let mine = session
        for lastTry in [false, true] {
            var request = URLRequest(url: query.isEmpty ? api.appending(path: path) : api.appending(path: path).appending(queryItems: query))
            request.httpMethod = method
            request.allowsExpensiveNetworkAccess = cellular
            request.setValue("Bearer \(try await bearer(mine))", forHTTPHeaderField: "Authorization")
            guard mine == session else { throw CancellationError() }
            do {
                let data = try await send(request, body: body)
                guard mine == session else { throw CancellationError() }
                return data
            } catch let e as Failure where e.status == 401 && !lastTry {
                guard mine == session else { throw CancellationError() }
                token = nil
            }
        }
        throw Failure(status: 401)
    }

    @discardableResult
    private func post(_ path: String, _ body: some Encodable, cookies: [HTTPCookie]? = nil, from origin: URL? = nil) async throws -> Data {
        var request = URLRequest(url: auth.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Neon refuses a cookie without a trusted Origin. Its own address will do, except for Google.
        let origin = origin ?? auth
        request.setValue("\(origin.scheme ?? "https")://\(origin.host() ?? "")", forHTTPHeaderField: "Origin")
        if let cookies {
            request.httpShouldHandleCookies = false
            request.setValue(HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], forHTTPHeaderField: "Cookie")
        }
        return try await send(request, body: JSONEncoder().encode(body))
    }

    @discardableResult
    func send(_ request: URLRequest, body: Data? = nil) async throws -> Data {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = if let body { try await URLSession.shared.upload(for: request, from: body) } else { try await URLSession.shared.data(for: request) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard 200..<300 ~= status else { throw Failure(status: status, body: data) }
        return data
    }

    private func forget() {
        session += 1
        token = nil
        HTTPCookieStorage.shared.cookies(for: auth)?.forEach(HTTPCookieStorage.shared.deleteCookie)
    }
}
