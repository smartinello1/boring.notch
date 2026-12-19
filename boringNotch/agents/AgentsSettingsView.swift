//
//  AgentsSettingsView.swift
//  boringNotch
//

import AgentsKit
import AppKit
import Defaults
import SwiftUI

struct AgentsSettingsView: View {
    @ObservedObject var agents = AgentsManager.shared
    @ObservedObject var auth = AgentsManager.shared.githubAuth
    @Default(.agentsServerPort) var port
    @Default(.agentsFollowedRepos) var followedRepos
    @Default(.agentsGitHubClientID) var clientID
    @Default(.agentsBannerDuration) var bannerDuration
    @Default(.agentsMaxClosedIcons) var maxIcons
    @State private var portText = ""
    @State private var newRepo = ""
    @State private var personalToken = ""

    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .agentsClaudeEnabled) { Text("Claude Code") }
                Defaults.Toggle(key: .agentsAntigravityEnabled) { Text("Antigravity") }
                Defaults.Toggle(key: .agentsGitHubEnabled) { Text("GitHub Actions") }
            } header: {
                Text("Sorgenti")
            }

            Section {
                HStack {
                    Text("Porta")
                    TextField("47474", text: $portText)
                        .frame(width: 80)
                        .onSubmit(applyPort)
                    Button("Applica", action: applyPort)
                        .disabled(Int(portText) == nil || Int(portText) == port)
                    Spacer()
                    serverStatusView
                }
                snippet("Claude Code — da unire in ~/.claude/settings.json",
                        HookSnippets.claudeSettingsJSON(port: port))
                snippet("Antigravity — da unire in ~/.gemini/config/hooks.json",
                        HookSnippets.antigravityHooksJSON(port: port))
            } header: {
                Text("Server locale e hook")
            }

            Section {
                HStack {
                    switch auth.state {
                    case .signedIn(let login):
                        Text("Connesso come \(login)")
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
                        }
                        Spacer()
                        Button("Accedi con GitHub") { auth.signIn() }
                    }
                }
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
                HStack {
                    TextField("owner/repo", text: $newRepo).onSubmit(addRepo)
                    Button("Segui", action: addRepo).disabled(newRepo.split(separator: "/").count != 2)
                }
            } header: {
                Text("GitHub")
            } footer: {
                Text("Vengono seguiti anche, per 4 ore, i repo in cui lavora una sessione di Claude Code.")
            }

            Section {
                Stepper("Durata avviso: \(Int(bannerDuration)) s", value: $bannerDuration, in: 1...10, step: 1)
                Stepper("Icone nel notch chiuso: \(maxIcons)", value: $maxIcons, in: 1...5)
            } header: {
                Text("Aspetto")
            }

            Section {
                TextField("Client ID della GitHub App", text: $clientID)
                HStack {
                    SecureField("Token personale (riserva)", text: $personalToken)
                    Button("Usa token") {
                        let token = personalToken
                        personalToken = ""
                        Task { await auth.usePersonalToken(token) }
                    }
                    .disabled(personalToken.isEmpty)
                }
            } header: {
                Text("Avanzate")
            }
        }
        .onAppear { portText = String(port) }
        .accentColor(.effectiveAccent)
        .navigationTitle("Agenti")
    }

    @ViewBuilder
    private var serverStatusView: some View {
        switch agents.serverStatus {
        case .listening(let p): Label("In ascolto su \(p)", systemImage: "circle.fill").foregroundStyle(.green)
        case .failed(let message): Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .stopped: Label("Fermo", systemImage: "circle").foregroundStyle(.gray)
        }
    }

    private func snippet(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Button("Copia") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
            ScrollView(.horizontal) {
                Text(text).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
            }
            .frame(maxHeight: 120)
        }
    }

    private func applyPort() {
        guard let value = Int(portText), (1024...65535).contains(value) else { return }
        port = value
        agents.restartServer()
    }

    private func addRepo() {
        guard newRepo.split(separator: "/").count == 2 else { return }
        agents.follow(newRepo)
        newRepo = ""
    }
}
