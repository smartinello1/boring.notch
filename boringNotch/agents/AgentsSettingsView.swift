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
    @Default(.agentsServerPort) var port
    @Default(.agentsBannerDuration) var bannerDuration
    @Default(.agentsMaxClosedIcons) var maxIcons
    @State private var portText = ""

    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .agentsClaudeEnabled) { Text("Claude Code") }
                Defaults.Toggle(key: .agentsAntigravityEnabled) { Text("Antigravity") }
                Defaults.Toggle(key: .agentsCodexEnabled) { Text("Codex") }
                Defaults.Toggle(key: .agentsGitHubEnabled) { Text("GitHub Actions") }
            } header: {
                Text("Sorgenti")
            }

            Section {
                SettingsTextField(label: "Porta", example: "47474", text: $portText, width: 80, onSubmit: applyPort) {
                    Button("Applica", action: applyPort)
                        .disabled(Int(portText) == nil || Int(portText) == port)
                    Spacer()
                    serverStatusView
                }
                snippet("Claude Code — da unire in ~/.claude/settings.json",
                        HookSnippets.claudeSettingsJSON(port: port))
                snippet("Antigravity — da unire in ~/.gemini/config/hooks.json",
                        HookSnippets.antigravityHooksJSON(port: port))
                snippet("Codex — da unire in ~/.codex/hooks.json (poi approvalo con /hooks)",
                        HookSnippets.codexHooksJSON(port: port))
            } header: {
                Text("Server locale e hook")
            }

            Section {
                Stepper("Durata avviso: \(Int(bannerDuration)) s", value: $bannerDuration, in: 1...10, step: 1)
                Stepper("Icone nel notch chiuso: \(maxIcons)", value: $maxIcons, in: 1...5)
            } header: {
                Text("Aspetto")
            } footer: {
                Text("Accesso a GitHub e repo seguiti sono nella voce GitHub delle impostazioni.")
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
}
