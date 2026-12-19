import Foundation

/// Hook configuration blocks the user pastes (or we merge) into Claude Code and Antigravity settings.
public enum HookSnippets {
    static let claudeEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                               "Notification", "Stop", "SessionEnd"]
    static let antigravityEvents = ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"]

    public static func claudeCommand(port: Int) -> String {
        "curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:\(port)/claude"
            + " -H 'Content-Type: application/json'"
            + #" -H "X-Git-Remote: $(git -C "$CLAUDE_PROJECT_DIR" remote get-url origin 2>/dev/null)""#
            + " --data-binary @- || true"
    }

    public static func antigravityCommand(port: Int) -> String {
        "curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:\(port)/antigravity"
            + " -H 'Content-Type: application/json' --data-binary @- || true"
    }

    /// `{"hooks": {...}}` for ~/.claude/settings.json.
    public static func claudeSettingsJSON(port: Int) -> String {
        let handler: [String: Any] = ["type": "command", "command": claudeCommand(port: port), "timeout": 5]
        var hooks: [String: Any] = [:]
        for event in claudeEvents {
            var group: [String: Any] = ["hooks": [handler]]
            if event == "PreToolUse" || event == "PostToolUse" { group["matcher"] = "*" }
            hooks[event] = [group]
        }
        return json(["hooks": hooks])
    }

    /// `{"boring-notch": {...}}` for ~/.gemini/config/hooks.json.
    public static func antigravityHooksJSON(port: Int) -> String {
        let handler: [String: Any] = ["type": "command", "command": antigravityCommand(port: port), "timeout": 5]
        var hook: [String: Any] = [:]
        for event in antigravityEvents {
            if event == "PreToolUse" || event == "PostToolUse" {
                hook[event] = [["matcher": ".*", "hooks": [handler]]]
            } else {
                hook[event] = [handler]
            }
        }
        return json(["boring-notch": hook])
    }

    private static func json(_ object: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object,
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}
