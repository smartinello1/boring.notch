import Foundation

extension ActivityStore {
    public mutating func apply(codex e: CodexHookEvent, gitHubRepo: String?, locator: SessionLocator? = nil,
                               now: Date) -> [Banner] {
        let id = "codex:\(e.session_id)"
        defer { if activities[id] != nil { mergeLocator(locator, into: id) } }
        func upsert(_ update: (inout Activity) -> Void) {
            upsertSession(id: id, source: .codex, cwd: e.cwd, repo: gitHubRepo, now: now, update)
        }
        switch e.hook_event_name {
        case "SessionStart":
            upsert { _ in }
            return []
        case "UserPromptSubmit":
            upsert { $0.state = .thinking; $0.detail = nil; $0.hasPrompt = true; $0.needsAttention = false }
            return []
        case "PreToolUse":
            let (state, detail) = Self.codexToolState(e)
            upsert { $0.state = state; $0.detail = detail; $0.hasPrompt = true; $0.needsAttention = false }
            return []
        case "PostToolUse":
            upsert { $0.state = .thinking; $0.hasPrompt = true; $0.needsAttention = false }
            return []
        case "PermissionRequest":
            if activities[id]?.state == .finished { return [] }
            upsert {
                $0.state = .waiting
                $0.detail = e.toolDescription ?? e.command.map { String($0.prefix(60)) }
                $0.hasPrompt = true
                $0.needsAttention = true
            }
            return banner(for: id)
        case "Stop":
            upsert { $0.state = .finished; $0.needsAttention = false }
            return banner(for: id)
        case "SessionEnd":
            activities[id] = nil
            return []
        default:
            return []
        }
    }

    static func codexToolState(_ e: CodexHookEvent) -> (ActivityState, String?) {
        let tool = (e.tool_name ?? "").lowercased()
        let fileName = e.filePath.map { ($0 as NSString).lastPathComponent }
        switch tool {
        case "apply_patch", "edit", "write", "multiedit":
            return (.writingCode, fileName)
        case "bash", "shell", "local_shell", "exec_command", "unified_exec", "container.exec":
            return (.runningCommand, e.command.map { String($0.prefix(60)) })
        case "read", "read_file", "view_image", "grep", "glob", "list_dir":
            return (.reading, nil)
        case "web_search", "websearch", "web_fetch", "webfetch":
            return (.searchingWeb, nil)
        case "spawn_agent", "task", "agent":
            return (.subagent, nil)
        default:
            return (.thinking, nil)
        }
    }
}
