import Foundation

public enum AttentionDot: Equatable, Sendable {
    case none, orange, red
}

extension ActivityStore {
    static let staleAfter: TimeInterval = 600
    static let removeAfter: TimeInterval = 1800
    static let completedRunVisibleFor: TimeInterval = 10
    static let autoFollowFor: TimeInterval = 14400

    static let completedRunStates: Set<ActivityState> = [.succeeded, .failed, .cancelled]

    public mutating func tick(now: Date) {
        for (id, a) in activities {
            let age = now.timeIntervalSince(a.updatedAt)
            if a.source == .githubActions {
                if Self.completedRunStates.contains(a.state), age > Self.removeAfter {
                    activities[id] = nil
                    dismissedRunIDs.insert(id)
                }
                continue
            }
            if Self.workingStates.contains(a.state), age > Self.staleAfter {
                activities[id]?.state = .stale
            } else if [.finished, .stale, .failed].contains(a.state), age > Self.removeAfter {
                activities[id] = nil
            }
        }
    }

    public mutating func markAllSeen() {
        for (id, a) in activities where a.state == .failed && a.needsAttention {
            activities[id]?.needsAttention = false
        }
    }

    public var dotColor: AttentionDot {
        let attention = activities.values.filter(\.needsAttention)
        if attention.contains(where: { $0.state == .failed }) { return .red }
        if attention.contains(where: { $0.state == .waiting }) { return .orange }
        return .none
    }

    public func closedNotchItems(max: Int, now: Date) -> (items: [Activity], overflow: Int) {
        let visible = activities.values.filter { a in
            switch a.source {
            case .githubActions:
                if a.state == .queued || a.state == .running { return true }
                return Self.completedRunStates.contains(a.state)
                    && now.timeIntervalSince(a.updatedAt) <= Self.completedRunVisibleFor
            case .claudeCode, .antigravity, .codex:
                return a.hasPrompt && (Self.workingStates.contains(a.state) || a.state == .waiting || a.state == .stale)
            }
        }
        .sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
        return (Array(visible.prefix(max)), Swift.max(0, visible.count - max))
    }

    public func autoFollowedRepos(now: Date) -> Set<String> {
        Set(repoLastSeen.filter { now.timeIntervalSince($0.value) <= Self.autoFollowFor }.keys)
    }
}
