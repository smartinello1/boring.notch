import Foundation

public struct ActivityStore: Equatable, Sendable {
    public internal(set) var activities: [String: Activity] = [:]
    /// Last time a session reported each GitHub repo; outlives the sessions themselves.
    public internal(set) var repoLastSeen: [String: Date] = [:]
    /// Per-repo error shown in the GitHub section (nil = ok).
    public internal(set) var repoErrors: [String: String] = [:]
    /// Runs already shown and removed (or too old to show): never inserted again.
    var dismissedRunIDs: Set<String> = []

    public init() {}

    static let workingStates: Set<ActivityState> = [.thinking, .writingCode, .runningCommand, .reading, .searchingWeb, .subagent]

    // MARK: Claude Code

    public mutating func apply(claude e: ClaudeHookEvent, gitHubRepo: String?, locator: SessionLocator? = nil,
                               now: Date) -> [Banner] {
        let id = "claude:\(e.session_id)"
        defer { if activities[id] != nil { mergeLocator(locator, into: id) } }
        switch e.hook_event_name {
        case "SessionStart":
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) { _ in }
            return []
        case "UserPromptSubmit":
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) {
                $0.state = .thinking; $0.detail = nil; $0.hasPrompt = true; $0.needsAttention = false
            }
            return []
        case "PreToolUse":
            let (state, detail) = Self.claudeToolState(e)
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) {
                $0.state = state; $0.detail = detail; $0.hasPrompt = true; $0.needsAttention = false
            }
            return []
        case "PostToolUse":
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) {
                $0.state = .thinking; $0.hasPrompt = true; $0.needsAttention = false
            }
            return []
        case "Notification":
            if activities[id]?.state == .finished { return [] }
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) {
                $0.state = .waiting; $0.detail = e.message; $0.hasPrompt = true; $0.needsAttention = true
            }
            return banner(for: id)
        case "Stop":
            upsertSession(id: id, source: .claudeCode, cwd: e.cwd, repo: gitHubRepo, now: now) {
                $0.state = .finished; $0.needsAttention = false
            }
            return banner(for: id)
        case "SessionEnd":
            activities[id] = nil
            return []
        default:
            return []
        }
    }

    static func claudeToolState(_ e: ClaudeHookEvent) -> (ActivityState, String?) {
        switch e.tool_name ?? "" {
        case "Edit", "Write", "MultiEdit", "NotebookEdit":
            let path = e.tool_input?.file_path ?? e.tool_input?.notebook_path
            return (.writingCode, path.map { ($0 as NSString).lastPathComponent })
        case "Bash":
            return (.runningCommand, e.tool_input?.command.map { String($0.prefix(60)) })
        case "Read", "Grep", "Glob":
            return (.reading, nil)
        case "WebSearch", "WebFetch":
            return (.searchingWeb, nil)
        case "Task", "Agent":
            return (.subagent, nil)
        default:
            return (.thinking, nil)
        }
    }

    // MARK: Helpers

    mutating func upsertSession(id: String, source: ActivitySource, cwd: String?, repo: String?, now: Date,
                                _ update: (inout Activity) -> Void) {
        var a = activities[id] ?? Activity(
            id: id, source: source, title: uniqueTitle(Self.baseTitle(cwd: cwd, source: source), excluding: id),
            state: .thinking, startedAt: now, updatedAt: now, cwd: cwd)
        if let repo { a.gitHubRepo = repo; repoLastSeen[repo] = now }
        a.updatedAt = now
        update(&a)
        activities[id] = a
    }

    static func baseTitle(cwd: String?, source: ActivitySource) -> String {
        let name = (cwd ?? "").split(separator: "/").last.map(String.init) ?? ""
        if !name.isEmpty { return name }
        switch source {
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        default: return "Claude"
        }
    }

    func uniqueTitle(_ base: String, excluding id: String) -> String {
        let taken = Set(activities.values.filter { $0.id != id }.map(\.title))
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(base) (\(n))") { n += 1 }
        return "\(base) (\(n))"
    }

    mutating func mergeLocator(_ locator: SessionLocator?, into id: String) {
        guard let locator, var a = activities[id] else { return }
        a.locator = (a.locator ?? SessionLocator()).merged(with: locator)
        activities[id] = a
    }

    func banner(for id: String) -> [Banner] {
        guard let a = activities[id] else { return [] }
        return [Banner(activityID: a.id, source: a.source, title: a.title, state: a.state)]
    }
}
