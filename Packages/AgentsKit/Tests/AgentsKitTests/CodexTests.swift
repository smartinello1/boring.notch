import XCTest
@testable import AgentsKit

final class CodexTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func event(_ json: String) -> CodexHookEvent {
        try! CodexHookEvent.decode(Data(json.utf8))
    }

    func base(_ name: String, extra: String = "") -> String {
        #"{"session_id":"c1","transcript_path":"/t.jsonl","cwd":"/Users/x/dev/app","hook_event_name":"\#(name)","model":"gpt-5","turn_id":"t1","permission_mode":"default"\#(extra)}"#
    }

    func test_promptSubmit_startsThinkingCodexSession() {
        var s = ActivityStore()
        _ = s.apply(codex: event(base("UserPromptSubmit", extra: #","prompt":"ciao""#)), gitHubRepo: "o/r", now: t0)
        let a = s.activities["codex:c1"]
        XCTAssertEqual(a?.source, .codex)
        XCTAssertEqual(a?.title, "app")
        XCTAssertEqual(a?.state, .thinking)
        XCTAssertEqual(a?.hasPrompt, true)
        XCTAssertEqual(a?.gitHubRepo, "o/r")
    }

    func test_shellCommandAsArray_isRunningCommand() {
        var s = ActivityStore()
        let e = event(base("PreToolUse", extra: #","tool_name":"Bash","tool_use_id":"u1","tool_input":{"command":["bash","-lc","npm test"],"workdir":"/x"}"#))
        _ = s.apply(codex: e, gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .runningCommand)
        XCTAssertEqual(s.activities["codex:c1"]?.detail, "npm test")
    }

    func test_shellCommandAsString_isRunningCommand() {
        var s = ActivityStore()
        _ = s.apply(codex: event(base("PreToolUse", extra: #","tool_name":"shell","tool_input":{"command":"ls -la"}"#)),
                    gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .runningCommand)
        XCTAssertEqual(s.activities["codex:c1"]?.detail, "ls -la")
    }

    func test_applyPatch_isWritingCodeWithFileName() {
        var s = ActivityStore()
        let patch = #"*** Begin Patch\n*** Update File: src/ContentView.swift\n@@\n-a\n+b\n*** End Patch"#
        _ = s.apply(codex: event(base("PreToolUse", extra: #","tool_name":"apply_patch","tool_input":{"command":"\#(patch)"}"#)),
                    gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .writingCode)
        XCTAssertEqual(s.activities["codex:c1"]?.detail, "ContentView.swift")
    }

    func test_permissionRequest_waitsWithAttentionAndBanner() {
        var s = ActivityStore()
        let banners = s.apply(codex: event(base("PermissionRequest", extra: #","tool_name":"Bash","tool_input":{"command":"rm -rf build","description":"Eliminare build?"}"#)),
                              gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .waiting)
        XCTAssertEqual(s.activities["codex:c1"]?.needsAttention, true)
        XCTAssertEqual(s.activities["codex:c1"]?.detail, "Eliminare build?")
        XCTAssertEqual(banners.first?.source, .codex)
        XCTAssertEqual(s.dotColor, .orange)
    }

    func test_stopFinishes_sessionEndRemoves() {
        var s = ActivityStore()
        _ = s.apply(codex: event(base("UserPromptSubmit")), gitHubRepo: nil, now: t0)
        let banners = s.apply(codex: event(base("Stop", extra: #","stop_hook_active":false,"last_assistant_message":"fatto""#)), gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .finished)
        XCTAssertEqual(banners.count, 1)
        _ = s.apply(codex: event(base("SessionEnd", extra: #","reason":"other""#)), gitHubRepo: nil, now: t0)
        XCTAssertNil(s.activities["codex:c1"])
    }

    func test_unknownEventsAndOddFields_neverDropTheSession() {
        var s = ActivityStore()
        _ = s.apply(codex: event(base("UserPromptSubmit")), gitHubRepo: nil, now: t0)
        let e = event(base("PostModelRequest", extra: #","status":"ok","error":{"code":1},"token_usage":{"input":3}"#))
        XCTAssertEqual(s.apply(codex: e, gitHubRepo: nil, now: t0), [])
        let odd = event(base("PreToolUse", extra: #","tool_name":"mcp__x__y","tool_input":{"command":42,"description":{"a":1}}"#))
        _ = s.apply(codex: odd, gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.activities["codex:c1"]?.state, .thinking)
    }

    func test_closedNotchShowsWorkingCodexSession() {
        var s = ActivityStore()
        _ = s.apply(codex: event(base("UserPromptSubmit")), gitHubRepo: nil, now: t0)
        XCTAssertEqual(s.closedNotchItems(max: 3, now: t0).items.map(\.id), ["codex:c1"])
    }

    func test_titleFallback_isCodex() {
        XCTAssertEqual(ActivityStore.baseTitle(cwd: nil, source: .codex), "Codex")
    }

    func test_route_codexDesktopIsActivated_terminalTabByTTY() {
        var a = Activity(id: "codex:c1", source: .codex, title: "app", state: .thinking, startedAt: t0, updatedAt: t0, cwd: "/p")
        a.locator = SessionLocator(headers: ["x-app-bundle": "com.openai.codex"])
        XCTAssertEqual(SessionRouter.target(for: a), .activate(bundleIDs: ["com.openai.codex"]))
        a.locator = SessionLocator(headers: ["x-app-bundle": "com.mitchellh.ghostty", "x-tty": "ttys003"])
        XCTAssertEqual(SessionRouter.target(for: a), .terminalTab(bundleID: "com.mitchellh.ghostty", tty: "ttys003"))
        a.locator = nil
        XCTAssertEqual(SessionRouter.target(for: a), .activate(bundleIDs: SessionRouter.codexFallbackApps))
    }

    func test_codexHooksJSON_postsToCodexForEachEvent() throws {
        let json = HookSnippets.codexHooksJSON(port: 47474)
        let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        let hooks = obj["hooks"] as! [String: Any]
        XCTAssertEqual(Set(hooks.keys), ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                                         "PermissionRequest", "Stop", "SessionEnd"])
        let cmd = HookSnippets.codexCommand(port: 47474)
        XCTAssertTrue(cmd.contains("http://127.0.0.1:47474/codex"))
        XCTAssertTrue(cmd.contains("Content-Type: application/json"))
        XCTAssertTrue(cmd.contains(#"-H "X-Git-Remote: $(git remote get-url origin 2>/dev/null)""#))
        XCTAssertTrue(cmd.contains(#"-H "X-TTY: $(ps -o tty= -p $PPID 2>/dev/null)""#))
        XCTAssertTrue(cmd.hasSuffix("|| true"))
    }
}
