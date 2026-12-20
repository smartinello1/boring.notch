import Foundation

extension ActivityStore {
    public mutating func apply(antigravity e: AntigravityHookEvent, locator: SessionLocator? = nil, now: Date) -> [Banner] {
        let id = "antigravity:\(e.conversationId)"
        defer { if activities[id] != nil { mergeLocator(locator, into: id) } }
        switch e.hookEventName {
        case "SessionStart":
            upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) { _ in }
            return []
        case "PreInvocation":
            upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) {
                $0.state = .thinking; $0.hasPrompt = true; $0.needsAttention = false
            }
            return []
        case "PreToolUse":
            let (state, detail) = Self.antigravityToolState(e.toolCall)
            upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) {
                $0.state = state; $0.detail = detail; $0.hasPrompt = true; $0.needsAttention = false
            }
            return []
        case "PostToolUse":
            let err = (e.error ?? "").isEmpty ? nil : e.error
            upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) {
                $0.state = .thinking; $0.hasPrompt = true
                if let err { $0.detail = err }
            }
            return []
        case "Stop":
            switch e.terminationReason {
            case "USER_CANCELED":
                activities[id] = nil
                return []
            case "ERROR":
                upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) {
                    $0.state = .failed; $0.needsAttention = true
                    if let err = e.error, !err.isEmpty { $0.detail = err }
                }
            default:
                upsertSession(id: id, source: .antigravity, cwd: e.cwd, repo: nil, now: now) {
                    $0.state = .finished; $0.needsAttention = false
                }
            }
            return banner(for: id)
        default:
            return []
        }
    }

    static func antigravityToolState(_ call: AntigravityHookEvent.ToolCall?) -> (ActivityState, String?) {
        let path = call?.args?.file_path ?? call?.args?.path
        switch call?.name ?? "" {
        case "write_file", "edit_file":
            return (.writingCode, path.map { ($0 as NSString).lastPathComponent })
        case "run_command":
            return (.runningCommand, call?.args?.command.map { String($0.prefix(60)) })
        case "read_file":
            return (.reading, nil)
        case "search_web":
            return (.searchingWeb, nil)
        default:
            return (.thinking, nil)
        }
    }
}
