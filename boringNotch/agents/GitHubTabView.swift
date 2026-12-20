//
//  GitHubTabView.swift
//  boringNotch
//
//  The "GitHub" tab: sign-in, followed repos and Actions runs.
//

import AgentsKit
import AppKit
import SwiftUI

struct GitHubTabView: View {
    @ObservedObject var agents = AgentsManager.shared
    @ObservedObject var auth = AgentsManager.shared.githubAuth
    @State private var addingRepo = false
    @State private var newRepo = ""

    private var runs: [Activity] {
        agents.store.activities.values
            .filter { $0.source == .githubActions }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                AgentTabSection(title: "GITHUB ACTIONS", trailing: { trailing }) {
                    content
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
        .onAppear { agents.markAllSeen() }
    }

    @ViewBuilder
    private var trailing: some View {
        if auth.login != nil {
            Button(addingRepo ? "Annulla" : "+ repo") { addingRepo.toggle(); newRepo = "" }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.gray)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch auth.state {
        case .signedOut, .error:
            HStack {
                if case let .error(message) = auth.state {
                    Text(message).font(.system(size: 11)).foregroundStyle(.red)
                }
                Spacer()
                Button("Accedi con GitHub") { auth.signIn() }
                    .controlSize(.small)
            }
        case let .awaitingUser(code, url):
            HStack(spacing: 8) {
                Text("Inserisci il codice").font(.system(size: 11)).foregroundStyle(.gray)
                Text(code).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.white)
                Spacer()
                Button("Apri GitHub") { NSWorkspace.shared.open(url) }.controlSize(.small)
            }
        case .signedIn:
            if addingRepo {
                HStack {
                    TextField("owner/repo", text: $newRepo, prompt: Text("owner/repo"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addRepo)
                    Button("Segui", action: addRepo).controlSize(.small)
                        .disabled(newRepo.split(separator: "/").count != 2)
                }
            }
            ForEach(agents.store.repoErrors.sorted(by: { $0.key < $1.key }), id: \.key) { repo, message in
                Text("\(repo): \(message)").font(.system(size: 11)).foregroundStyle(.orange)
            }
            if runs.isEmpty {
                agentEmptyText(agents.watchedRepos().isEmpty
                               ? "Nessun repo seguito. Aggiungine uno con “+ repo”."
                               : "Nessuna run recente nei repo seguiti.")
            }
            ForEach(runs) { AgentActivityRow(activity: $0) }
        }
    }

    private func addRepo() {
        let repo = newRepo.trimmingCharacters(in: .whitespaces)
        guard repo.split(separator: "/").count == 2 else { return }
        agents.follow(repo)
        newRepo = ""
        addingRepo = false
    }
}
