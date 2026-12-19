//
//  AgentsTabView.swift
//  boringNotch
//
//  The "Agenti" tab: sessions and GitHub Actions runs.
//

import AgentsKit
import AppKit
import Defaults
import SwiftUI

struct AgentsTabView: View {
    @ObservedObject var agents = AgentsManager.shared
    @ObservedObject var auth = AgentsManager.shared.githubAuth
    @Default(.agentsFollowedRepos) var followedRepos
    @State private var addingRepo = false
    @State private var newRepo = ""

    private var sessions: [Activity] {
        agents.store.activities.values
            .filter { $0.source != .githubActions && ($0.hasPrompt || $0.state != .thinking) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    private var runs: [Activity] {
        agents.store.activities.values
            .filter { $0.source == .githubActions }
            .sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                section("SESSIONI") {
                    if sessions.isEmpty {
                        emptyText("Nessuna sessione. Configura gli hook di Claude Code e Antigravity nelle impostazioni.")
                    }
                    ForEach(sessions) { row($0) }
                }
                Divider().overlay(Color.white.opacity(0.1))
                section("GITHUB ACTIONS", trailing: githubTrailing) {
                    githubBody
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
        .onAppear { agents.markAllSeen() }
    }

    // MARK: Sections

    @ViewBuilder
    private func section<Content: View>(_ title: String, trailing: AnyView? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.gray)
                Spacer()
                trailing
            }
            content()
        }
    }

    private var githubTrailing: AnyView? {
        guard auth.login != nil else { return nil }
        return AnyView(
            Button(addingRepo ? "Annulla" : "+ repo") { addingRepo.toggle(); newRepo = "" }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.gray))
    }

    @ViewBuilder
    private var githubBody: some View {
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
                    TextField("owner/repo", text: $newRepo)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addRepo)
                    Button("Segui", action: addRepo).controlSize(.small)
                        .disabled(!newRepo.contains("/"))
                }
            }
            ForEach(agents.store.repoErrors.sorted(by: { $0.key < $1.key }), id: \.key) { repo, message in
                Text("\(repo): \(message)").font(.system(size: 11)).foregroundStyle(.orange)
            }
            if runs.isEmpty {
                emptyText(agents.watchedRepos().isEmpty
                          ? "Nessun repo seguito. Aggiungine uno con “+ repo”."
                          : "Nessuna run recente nei repo seguiti.")
            }
            ForEach(runs) { row($0) }
        }
    }

    // MARK: Rows

    private func row(_ a: Activity) -> some View {
        HStack(spacing: 8) {
            ActivityIcon(activity: a, size: 14)
            Text(a.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text([a.state.label, a.detail].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.gray)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(elapsed(since: a.startedAt))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.gray)
            if a.needsAttention {
                Circle().fill(a.state == .failed ? Color.red : Color.orange).frame(width: 6, height: 6)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open(a) }
        .contextMenu {
            if a.source == .githubActions, let repo = a.gitHubRepo, followedRepos.contains(repo) {
                Button("Smetti di seguire \(repo)") { agents.unfollow(repo) }
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.gray)
    }

    private func elapsed(since date: Date) -> String {
        let s = max(0, Int(agents.now.timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h"
    }

    // MARK: Actions

    private func addRepo() {
        let repo = newRepo.trimmingCharacters(in: .whitespaces)
        guard repo.split(separator: "/").count == 2 else { return }
        agents.follow(repo)
        newRepo = ""
        addingRepo = false
    }

    private func open(_ a: Activity) {
        switch a.source {
        case .githubActions:
            if let url = a.url { NSWorkspace.shared.open(url) }
        case .claudeCode:
            activateFirst(["com.anthropic.claudefordesktop", "com.mitchellh.ghostty", "com.googlecode.iterm2",
                           "com.apple.Terminal", "dev.warp.Warp-Stable", "com.microsoft.VSCode"])
        case .antigravity:
            activateFirst(["com.google.antigravity", "com.google.antigravity.ide"])
        }
    }

    /// Best effort: bring forward the first of these apps that is running.
    private func activateFirst(_ bundleIDs: [String]) {
        for id in bundleIDs {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                app.activate()
                return
            }
        }
    }
}
