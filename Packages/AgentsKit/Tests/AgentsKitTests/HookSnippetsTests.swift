import XCTest
@testable import AgentsKit

final class HookSnippetsTests: XCTestCase {
    func object(_ json: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
    }

    func test_claude_allEventsWithCurlToPort() {
        let root = object(HookSnippets.claudeSettingsJSON(port: 47474))
        let hooks = root["hooks"] as! [String: Any]
        XCTAssertEqual(Set(hooks.keys), ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                                         "Notification", "Stop", "SessionEnd"])
        let groups = hooks["PreToolUse"] as! [[String: Any]]
        XCTAssertEqual(groups.first?["matcher"] as? String, "*")
        let handler = (groups.first?["hooks"] as! [[String: Any]]).first!
        XCTAssertEqual(handler["type"] as? String, "command")
        let command = handler["command"] as! String
        XCTAssertTrue(command.contains("curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:47474/claude"))
        XCTAssertTrue(command.contains(#"X-Git-Remote: $(git -C "$CLAUDE_PROJECT_DIR" remote get-url origin 2>/dev/null)"#))
        XCTAssertTrue(command.contains("--data-binary @-"))
        XCTAssertTrue(command.hasSuffix("|| true"))
    }

    func test_antigravity_eventsAndNoGitRemote() {
        let root = object(HookSnippets.antigravityHooksJSON(port: 5000))
        let hook = root["boring-notch"] as! [String: Any]
        XCTAssertEqual(Set(hook.keys), ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"])
        let stop = (hook["Stop"] as! [[String: Any]]).first!
        let command = stop["command"] as! String
        XCTAssertTrue(command.contains("http://127.0.0.1:5000/antigravity"))
        XCTAssertFalse(command.contains("X-Git-Remote"))
        let pre = (hook["PreToolUse"] as! [[String: Any]]).first!
        XCTAssertEqual(pre["matcher"] as? String, ".*")
        XCTAssertNotNil(pre["hooks"] as? [[String: Any]])
    }
}
