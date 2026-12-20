import Foundation

public enum ActivitySource: String, Codable, Sendable {
    case claudeCode, antigravity, codex, githubActions
}

public enum ActivityState: String, Codable, Sendable {
    case thinking, writingCode, runningCommand, reading, searchingWeb, subagent, waiting
    case finished, failed, stale
    case queued, running, succeeded, cancelled
}

public struct Activity: Identifiable, Equatable, Sendable {
    public let id: String
    public let source: ActivitySource
    public var title: String
    public var state: ActivityState
    public var detail: String?
    public var startedAt: Date
    public var updatedAt: Date
    public var needsAttention: Bool
    public var url: URL?
    public var cwd: String?
    public var gitHubRepo: String?
    public var hasPrompt: Bool
    /// Where the session lives (terminal tab, desktop session…), for jumping to it on click.
    public var locator: SessionLocator?

    public init(id: String, source: ActivitySource, title: String, state: ActivityState, detail: String? = nil,
                startedAt: Date, updatedAt: Date, needsAttention: Bool = false, url: URL? = nil,
                cwd: String? = nil, gitHubRepo: String? = nil, hasPrompt: Bool = false) {
        self.id = id
        self.source = source
        self.title = title
        self.state = state
        self.detail = detail
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.needsAttention = needsAttention
        self.url = url
        self.cwd = cwd
        self.gitHubRepo = gitHubRepo
        self.hasPrompt = hasPrompt
    }
}

public struct Banner: Equatable, Sendable {
    public let activityID: String
    public let source: ActivitySource
    public let title: String
    public let state: ActivityState

    public init(activityID: String, source: ActivitySource, title: String, state: ActivityState) {
        self.activityID = activityID
        self.source = source
        self.title = title
        self.state = state
    }
}
