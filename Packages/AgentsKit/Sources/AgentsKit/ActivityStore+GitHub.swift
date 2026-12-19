import Foundation

extension ActivityStore {
    public mutating func apply(runs: [WorkflowRun], repo: String, now: Date) -> [Banner] {
        var banners: [Banner] = []
        let repoName = repo.split(separator: "/").last.map(String.init) ?? repo
        for run in runs {
            let id = "gh:\(run.id)"
            let state = Self.runState(run)
            if dismissedRunIDs.contains(id) { continue }
            if var existing = activities[id] {
                guard existing.state != state else { continue }
                let wasActive = existing.state == .queued || existing.state == .running
                existing.state = state
                existing.updatedAt = now
                existing.needsAttention = state == .failed
                activities[id] = existing
                if wasActive, Self.completedRunStates.contains(state) {
                    banners.append(Banner(activityID: id, source: .githubActions, title: existing.title, state: state))
                }
            } else {
                var updatedAt = now
                if Self.completedRunStates.contains(state) {
                    // First seen already finished: show it as history only, never as news.
                    let completedAt = run.updated_at ?? now
                    if now.timeIntervalSince(completedAt) > Self.removeAfter {
                        dismissedRunIDs.insert(id)
                        continue
                    }
                    updatedAt = completedAt
                }
                let title = [repoName, run.name, run.head_branch].compactMap { $0 }.joined(separator: " · ")
                activities[id] = Activity(
                    id: id, source: .githubActions, title: title, state: state,
                    startedAt: run.run_started_at ?? run.created_at, updatedAt: updatedAt,
                    needsAttention: false, url: run.html_url, gitHubRepo: repo)
            }
        }
        return banners
    }

    /// Drops runs (and errors) of repos that are no longer polled, so nothing stays stuck "in corso".
    public mutating func retainRuns(forRepos repos: Set<String>) {
        for (id, a) in activities where a.source == .githubActions {
            if let repo = a.gitHubRepo, !repos.contains(repo) { activities[id] = nil }
        }
        for repo in repoErrors.keys where !repos.contains(repo) { repoErrors[repo] = nil }
    }

    public mutating func setRepoError(_ repo: String, message: String?) {
        repoErrors[repo] = message
    }

    static func runState(_ run: WorkflowRun) -> ActivityState {
        switch run.status {
        case "in_progress": return .running
        case "completed":
            switch run.conclusion ?? "" {
            case "success", "neutral": return .succeeded
            case "cancelled", "skipped", "stale": return .cancelled
            default: return .failed
            }
        default: return .queued
        }
    }
}
