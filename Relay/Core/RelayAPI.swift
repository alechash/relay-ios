import Foundation

/// An error the server returned: `{"error": {"code", "message", "details?"}}`.
struct APIError: LocalizedError, Hashable {
    var status: Int
    /// bad_request | unauthorized | forbidden | not_found | conflict | validation_error | not_configured | internal_error
    var code: String
    var message: String

    var errorDescription: String? { message }
    var isConflict: Bool { status == 409 }
}

enum RelayError: LocalizedError {
    case notSignedIn
    case server(APIError)
    case network(URLError)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in."
        case .server(let e): return e.message
        case .network(let e): return e.code == .notConnectedToInternet ? "You're offline." : e.localizedDescription
        case .decoding(let what): return "Unexpected response from the server (\(what))."
        }
    }
}

/// Decodes any JSON object and ignores it (for calls whose result isn't needed).
struct Ignored: Decodable {}

/// Thin async client for Relay's REST API (`/api/v1`). Every operation is documented at
/// `<server>/docs` and typed in `<server>/api/v1/openapi.json`.
final class RelayAPI {
    let baseURL: URL
    let token: String
    /// Called on 401 (token revoked or expired) so the app can return to sign-in.
    var onUnauthorized: (() -> Void)?

    private let session: URLSession
    private static let clientName: String = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "Relay iOS/\(v)"
    }()

    init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    // MARK: - Requests

    func get<T: Decodable>(_ path: String, query: [String: String?] = [:], as type: T.Type = T.self) async throws -> T {
        try await perform("GET", path, query: query, body: nil, idempotencyKey: nil)
    }

    /// POST / PATCH / DELETE. Writes always carry an Idempotency-Key, and a transient network failure
    /// is retried with the same key, so a write is never applied twice.
    func send<T: Decodable>(
        _ method: String,
        _ path: String,
        _ body: JSONBody = [:],
        idempotencyKey: String = UUID().uuidString,
        as type: T.Type = T.self
    ) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await perform(method, path, query: [:], body: body, idempotencyKey: idempotencyKey)
            } catch RelayError.network(let e) where attempt < 2 && Self.isTransient(e) {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
            }
        }
    }

    private static func isTransient(_ e: URLError) -> Bool {
        [.timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet].contains(e.code)
    }

    private func url(_ path: String, query: [String: String?]) -> URL? {
        guard var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        let base = c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path
        c.path = base + "/api/v1" + path
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }.sorted { $0.name < $1.name }
        c.queryItems = items.isEmpty ? nil : items
        return c.url
    }

    private func perform<T: Decodable>(_ method: String, _ path: String, query: [String: String?], body: JSONBody?, idempotencyKey: String?) async throws -> T {
        guard let url = url(path, query: query) else { throw RelayError.decoding("bad URL") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.clientName, forHTTPHeaderField: "X-Relay-Client")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let idempotencyKey { req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        if let body, method != "GET", method != "DELETE" || !body.isEmpty {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let e as URLError {
            throw RelayError.network(e)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let err = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error
            let apiError = APIError(status: status, code: err?.code ?? "http_\(status)", message: err?.message ?? HTTPURLResponse.localizedString(forStatusCode: status))
            if status == 401 { onUnauthorized?() }
            throw RelayError.server(apiError)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw RelayError.decoding("\(T.self): missing \(Self.describe(ctx.codingPath + [key]))")
        } catch let DecodingError.typeMismatch(_, ctx), let DecodingError.valueNotFound(_, ctx) {
            throw RelayError.decoding("\(T.self): \(Self.describe(ctx.codingPath)) \(ctx.debugDescription)")
        } catch {
            throw RelayError.decoding("\(T.self)")
        }
    }

    private static func describe(_ path: [CodingKey]) -> String {
        path.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }

    private struct ErrorEnvelope: Decodable {
        struct Inner: Decodable { var code: String; var message: String }
        var error: Inner
    }
}

extension RelayError {
    /// The server's error, if this was one.
    var api: APIError? { if case .server(let e) = self { return e }; return nil }
}
