//
//  GitHubSettingsView.swift
//  boringNotch
//

import AgentsKit
import AppKit
import Defaults
import SwiftUI

struct GitHubSettingsView: View {
    @ObservedObject var agents = AgentsManager.shared
    @ObservedObject var auth = AgentsManager.shared.githubAuth
    @Default(.agentsFollowedRepos) var followedRepos
    @Default(.agentsGitHubClientID) var clientID
    @Default(.agentsGitHubEnabled) var gitHubEnabled
    @State private var newRepo = ""
    @State private var personalToken = ""

    var body: some View {
        Form {
            if !gitHubEnabled {
                Section {
                    Label("GitHub Actions è disattivato in Agenti → Sorgenti.", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    switch auth.state {
                    case .signedIn(let login):
                        Label("Connesso come \(login)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Button("Esci") { auth.signOut() }
                    case .awaitingUser(let code, let url):
                        Text("Codice: \(code)").font(.system(.body, design: .monospaced))
                        Spacer()
                        Button("Apri GitHub") { NSWorkspace.shared.open(url) }
                        Button("Annulla") { auth.cancelSignIn() }
                    case .signedOut, .error:
                        if case .error(let message) = auth.state {
                            Text(message).foregroundStyle(.red)
                        } else {
                            Text("Non connesso").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Accedi con GitHub") { auth.signIn() }
                            .disabled(clientID.isEmpty)
                    }
                }
                SettingsTextField(label: "Client ID", example: "Iv23li…", text: $clientID, width: 240)
            } header: {
                Text("Account")
            } footer: {
                Text("Il Client ID è quello della tua GitHub App (Device Flow attivo, Actions e Metadata in sola lettura).")
            }

            Section {
                ForEach(followedRepos, id: \.self) { repo in
                    HStack {
                        Text(repo)
                        if let error = agents.store.repoErrors[repo] {
                            Text(error).font(.caption).foregroundStyle(.orange)
                        }
                        Spacer()
                        Button(role: .destructive) { agents.unfollow(repo) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                    }
                }
                SettingsTextField(label: "Aggiungi repo", example: "owner/repo", text: $newRepo,
                                  width: 240, onSubmit: addRepo) {
                    Button("Segui", action: addRepo).disabled(!isValidRepo)
                }
            } header: {
                Text("Repo seguiti")
            } footer: {
                Text("Vengono seguiti anche, per 4 ore, i repo in cui lavora una sessione di Claude Code.")
            }

            Section {
                SettingsTextField(label: "Token personale", example: "ghp_… oppure github_pat_…",
                                  text: $personalToken, width: 240, secure: true, onSubmit: usePersonalToken) {
                    Button("Usa token", action: usePersonalToken).disabled(personalToken.isEmpty)
                }
            } header: {
                Text("Avanzate")
            } footer: {
                Text("Alternativa all'accesso con la GitHub App. Serve un token con accesso in lettura alle Actions.")
            }
        }
        .accentColor(.effectiveAccent)
        .navigationTitle("GitHub")
    }

    private var isValidRepo: Bool {
        newRepo.split(separator: "/").count == 2
    }

    private func addRepo() {
        guard isValidRepo else { return }
        agents.follow(newRepo)
        newRepo = ""
    }

    private func usePersonalToken() {
        guard !personalToken.isEmpty else { return }
        let token = personalToken
        personalToken = ""
        Task { await auth.usePersonalToken(token) }
    }
}
