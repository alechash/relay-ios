import AuthenticationServices
import SwiftUI

/// Connect the app to your Relay server: the browser approval flow (recommended) or a token.
struct SignInView: View {
    @Environment(Session.self) private var session
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @AppStorage("serverURL") private var savedServer = ""
    @State private var server = ""
    @State private var token = ""
    @State private var useToken = false
    @State private var working = false

    private var serverURL: URL? { Session.normalise(server) }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                VStack(spacing: Theme.Space.m) {
                    Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Theme.canvas)
                        .frame(width: 76, height: 76)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Relay")
                        .font(Theme.Typo.display)
                    Text("Your days, kept by you and your agents.")
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, Theme.Space.xxl)

                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Eyebrow(text: "Your Relay server")
                        TextField("relay.example.workers.dev", text: $server)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            #endif
                            .raisedWell()
                        Text("The address of your Relay deployment on Cloudflare.")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                    }

                    if useToken {
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Eyebrow(text: "Token")
                            SecureField("rly_…", text: $token)
                                .raisedWell()
                            Text("Create one on the Relay website under Settings → Tokens, with kind “human” so your own changes don't need sign-off.")
                                .font(Theme.Typo.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let error = session.lastError {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error)
                        }
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(Theme.danger)
                    }

                    Button {
                        guard let url = serverURL else { return }
                        if useToken {
                            run { await session.signIn(server: url, token: token) }
                        } else {
                            run { await session.signInWithBrowser(server: url, web: webAuthenticationSession) }
                        }
                    } label: {
                        HStack(spacing: Theme.Space.s) {
                            if working { ProgressView().tint(Theme.canvas) }
                            Text(useToken ? "Sign in with token" : "Sign in")
                        }
                    }
                    .buttonStyle(.relayPrimary)
                    .disabled(serverURL == nil || working || (useToken && token.isEmpty))
                }
                .surfaceCard(padding: Theme.Space.xl)

                Button(useToken ? "Sign in with the browser instead" : "Use a token instead") {
                    withAnimation(Theme.animation) { useToken.toggle() }
                }
                .font(Theme.Typo.rowSubtitle.weight(.medium))
                .foregroundStyle(Theme.accent)

                if !useToken {
                    Text("Signing in opens Relay's approval page. Choose “Human / app” and approve.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, Theme.Space.page)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear { if server.isEmpty { server = savedServer } }
    }

    private func run(_ work: @escaping () async -> Void) {
        working = true
        Task {
            await work()
            working = false
        }
    }
}
