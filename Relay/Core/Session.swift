import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import SwiftUI

/// Who is signed in, to which Relay server. The token lives in the Keychain; the server URL and
/// the OAuth client id (not secret) live in UserDefaults.
@Observable
final class Session {
    static let callbackScheme = "relayapp"
    static let redirectURI = "relayapp://oauth"

    private(set) var serverURL: URL?
    private(set) var api: RelayAPI?
    private(set) var me: Me?
    var lastError: String?

    var isSignedIn: Bool { api != nil }

    init() {
        if let s = UserDefaults.standard.string(forKey: "serverURL"), let url = URL(string: s), let token = Keychain.get("token") {
            connect(url, token: token)
        }
    }

    // MARK: - Sign in

    /// Normalises what the user typed ("relay.example.workers.dev" → https://relay.example.workers.dev).
    static func normalise(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), let scheme = url.scheme, ["https", "http"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    /// OAuth 2.1 + PKCE in the system browser sheet. The consent page asks for the "human" kind,
    /// so this app's own changes don't need sign-off.
    func signInWithBrowser(server: URL, web: WebAuthenticationSession) async {
        lastError = nil
        do {
            try await checkServer(server)
            let clientId = try await registeredClient(server)
            let verifier = Self.randomURLSafe(32)
            let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
            let state = Self.randomURLSafe(16)
            var c = URLComponents(url: server.appendingPathComponent("oauth/authorize"), resolvingAgainstBaseURL: false)!
            c.queryItems = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "scope", value: "relay human"),
            ]
            let callback = try await web.authenticate(
                using: c.url!,
                callback: .customScheme(Self.callbackScheme),
                preferredBrowserSession: nil,
                additionalHeaderFields: [:]
            )
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
            if let error = item("error") { throw SignInError(error == "access_denied" ? "You denied access." : "Sign-in failed (\(error)).") }
            guard item("state") == state, let code = item("code") else { throw SignInError("Sign-in was interrupted. Try again.") }

            let token = try await exchange(server: server, body: [
                "grant_type": "authorization_code", "code": .string(code), "code_verifier": .string(verifier),
                "client_id": .string(clientId), "redirect_uri": .string(Self.redirectURI),
            ])
            try await finish(server: server, token: token)
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            // User closed the sheet: not an error.
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Paste a token created in Relay → Settings → Tokens (kind: human).
    func signIn(server: URL, token: String) async {
        lastError = nil
        do {
            try await checkServer(server)
            try await finish(server: server, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() {
        Keychain.set(nil, for: "token")
        Keychain.set(nil, for: "refreshToken")
        api = nil
        me = nil
    }

    func refreshMe() async {
        guard let api else { return }
        me = try? await api.get("/me")
    }

    // MARK: - Internals

    private func connect(_ server: URL, token: String) {
        serverURL = server
        let api = RelayAPI(baseURL: server, token: token)
        api.onUnauthorized = { [weak self] in
            self?.lastError = "Your Relay token was revoked. Sign in again."
            self?.signOut()
        }
        self.api = api
    }

    private func finish(server: URL, token: String) async throws {
        let probe = RelayAPI(baseURL: server, token: token)
        let me: Me = try await probe.get("/me")
        if me.apiVersion != 1 { throw SignInError("This server speaks API v\(me.apiVersion); update the app.") }
        Keychain.set(token, for: "token")
        UserDefaults.standard.set(server.absoluteString, forKey: "serverURL")
        connect(server, token: token)
        self.me = me
    }

    private struct Health: Decodable { var ok: Bool; var configured: Bool?; var apiVersion: Int?
        enum CodingKeys: String, CodingKey { case ok, configured; case apiVersion = "api_version" }
    }

    private func checkServer(_ server: URL) async throws {
        let (data, _) = try await URLSession.shared.data(from: server.appendingPathComponent("healthz"))
        guard let h = try? JSONDecoder().decode(Health.self, from: data), h.ok else {
            throw SignInError("That address doesn't look like a Relay server.")
        }
        if h.configured == false { throw SignInError("That Relay server isn't set up yet (no admin token).") }
    }

    private func registeredClient(_ server: URL) async throws -> String {
        let key = "oauthClient:" + server.absoluteString
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        struct Registered: Decodable { var client_id: String }
        let body: JSONBody = ["client_name": "Relay for iOS", "redirect_uris": [.string(Self.redirectURI)]]
        var req = URLRequest(url: server.appendingPathComponent("oauth/register"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 201, let r = try? JSONDecoder().decode(Registered.self, from: data) else {
            throw SignInError("Couldn't register the app with this server.")
        }
        UserDefaults.standard.set(r.client_id, forKey: key)
        return r.client_id
    }

    private func exchange(server: URL, body: JSONBody) async throws -> String {
        struct TokenResponse: Decodable { var access_token: String; var refresh_token: String? }
        var req = URLRequest(url: server.appendingPathComponent("oauth/token"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let t = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
            throw SignInError("The server refused the sign-in. Try again.")
        }
        Keychain.set(t.refresh_token, for: "refreshToken")
        return t.access_token
    }

    private static func randomURLSafe(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return base64url(data)
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

struct SignInError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
