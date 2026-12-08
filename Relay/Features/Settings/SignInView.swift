import AuthenticationServices
import SwiftUI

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
        NavigationStack {
            Form {
                Section {
                    TextField("relay.example.workers.dev", text: $server)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                } header: {
                    Text("Your Relay server")
                } footer: {
                    Text("The address of your Relay deployment on Cloudflare.")
                }

                if useToken {
                    Section {
                        SecureField("rly_…", text: $token)
                        Button {
                            run { await session.signIn(server: serverURL!, token: token) }
                        } label: {
                            Text("Sign in with token")
                        }
                        .disabled(serverURL == nil || token.isEmpty || working)
                    } footer: {
                        Text("Create a token in Relay → Settings → Tokens. Choose kind “human” so your changes don't need sign-off.")
                    }
                } else {
                    Section {
                        Button {
                            run { await session.signInWithBrowser(server: serverURL!, web: webAuthenticationSession) }
                        } label: {
                            HStack {
                                Text("Sign in")
                                Spacer()
                                if working { ProgressView() }
                            }
                        }
                        .disabled(serverURL == nil || working)
                    } footer: {
                        Text("Opens Relay's approval page. Choose “Human / app” and approve.")
                    }
                }

                Section {
                    Button(useToken ? "Sign in with the browser instead" : "Paste a token instead") { useToken.toggle() }
                        .font(.footnote)
                }

                if let error = session.lastError {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Relay")
            .onAppear { if server.isEmpty { server = savedServer } }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        working = true
        Task {
            await work()
            working = false
        }
    }
}
