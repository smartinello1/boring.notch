//
//  AgentActivityRow.swift
//  boringNotch
//
//  Shared pieces of the Agenti and GitHub tabs.
//

import AgentsKit
import Defaults
import SwiftUI

struct AgentActivityRow: View {
    let activity: Activity
    @ObservedObject var agents = AgentsManager.shared
    @Default(.agentsFollowedRepos) var followedRepos

    var body: some View {
        let a = activity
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
        .onTapGesture { SessionOpener.open(a) }
        .contextMenu {
            if a.source == .githubActions, let repo = a.gitHubRepo, followedRepos.contains(repo) {
                Button("Smetti di seguire \(repo)") { agents.unfollow(repo) }
            }
        }
    }

    private func elapsed(since date: Date) -> String {
        let s = max(0, Int(agents.now.timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h"
    }
}

struct AgentTabSection<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.gray)
                Spacer()
                trailing()
            }
            content()
        }
    }
}

extension AgentTabSection where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

func agentEmptyText(_ text: String) -> some View {
    Text(text).font(.system(size: 11)).foregroundStyle(.gray)
}
