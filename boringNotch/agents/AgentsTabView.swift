//
//  AgentsTabView.swift
//  boringNotch
//
//  The "Agenti" tab: Claude Code, Antigravity and Codex sessions.
//

import AgentsKit
import SwiftUI

struct AgentsTabView: View {
    @ObservedObject var agents = AgentsManager.shared

    private var sessions: [Activity] {
        agents.store.activities.values
            .filter { $0.source != .githubActions && ($0.hasPrompt || $0.state != .thinking) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                AgentTabSection(title: "SESSIONI") {
                    if sessions.isEmpty {
                        agentEmptyText("Nessuna sessione. Configura gli hook di Claude Code, Antigravity e Codex nelle impostazioni.")
                    }
                    ForEach(sessions) { AgentActivityRow(activity: $0) }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
        .onAppear { agents.markAllSeen() }
    }
}
