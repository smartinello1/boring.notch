import XCTest
@testable import AgentsKit

final class ClaudeReducerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func ev(_ json: String) -> ClaudeHookEvent {
        try! ClaudeHookEvent.decode(Data(json.utf8))
    }

    func event(_ name: String, session: String = "s1", cwd: String = "/Users/x/dev/boring.notch", extra: String = "") -> ClaudeHookEvent {
        let tail = extra.isEmpty ? "" : ", \(extra)"
        return ev(#"{"session_id":"\#(session)","cwd":"\#(cwd)","hook_event_name":"\#(name)"\#(tail)}"#)
    }

    func tool(_ name: String, input: String = "{}", session: String = "s1") -> ClaudeHookEvent {
        event("PreToolUse", session: session, extra: #""tool_name":"\#(name)","tool_input":\#(input)"#)
    }

    @discardableResult
    func apply(_ store: inout ActivityStore, _ e: ClaudeHookEvent, repo: String? = nil) -> [Banner] {
        store.apply(claude: e, gitHubRepo: repo, now: t0)
    }

    func test_userPromptSubmit_setsThinking() {
        var store = ActivityStore()
        apply(&store, event("SessionStart"))
        apply(&store, event("UserPromptSubmit"))
        let a = store.activities["claude:s1"]
        XCTAssertEqual(a?.state, .thinking)
        XCTAssertEqual(a?.title, "boring.notch")
        XCTAssertEqual(a?.hasPrompt, true)
        XCTAssertEqual(a?.source, .claudeCode)
    }

    func test_sessionStart_alone_hasNoPrompt() {
        var store = ActivityStore()
        apply(&store, event("SessionStart"))
        XCTAssertEqual(store.activities["claude:s1"]?.hasPrompt, false)
    }

    func test_preToolUse_mapsTools() {
        var store = ActivityStore()
        apply(&store, tool("Edit", input: #"{"file_path":"/a/ContentView.swift"}"#))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .writingCode)
        XCTAssertEqual(store.activities["claude:s1"]?.detail, "ContentView.swift")

        apply(&store, tool("Bash", input: #"{"command":"xcodebuild build"}"#))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .runningCommand)
        XCTAssertEqual(store.activities["claude:s1"]?.detail, "xcodebuild build")

        apply(&store, tool("Grep"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .reading)
        apply(&store, tool("WebFetch"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .searchingWeb)
        apply(&store, tool("Task"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .subagent)
        apply(&store, tool("mcp__foo__bar"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .thinking)
    }

    func test_bashDetail_truncatedTo60() {
        var store = ActivityStore()
        let long = String(repeating: "a", count: 100)
        apply(&store, tool("Bash", input: #"{"command":"\#(long)"}"#))
        XCTAssertEqual(store.activities["claude:s1"]?.detail?.count, 60)
    }

    func test_postToolUse_backToThinking() {
        var store = ActivityStore()
        apply(&store, tool("Bash", input: #"{"command":"ls"}"#))
        apply(&store, event("PostToolUse", extra: #""tool_name":"Bash""#))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .thinking)
    }

    func test_notification_setsWaitingWithAttention_andBanner() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"))
        let banners = apply(&store, event("Notification", extra: #""message":"Claude needs your permission to use Bash""#))
        let a = store.activities["claude:s1"]
        XCTAssertEqual(a?.state, .waiting)
        XCTAssertEqual(a?.needsAttention, true)
        XCTAssertEqual(a?.detail, "Claude needs your permission to use Bash")
        XCTAssertEqual(banners, [Banner(activityID: "claude:s1", source: .claudeCode, title: "boring.notch", state: .waiting)])
    }

    func test_eventAfterWaiting_clearsAttention() {
        var store = ActivityStore()
        apply(&store, event("Notification", extra: #""message":"m""#))
        apply(&store, event("PostToolUse", extra: #""tool_name":"Bash""#))
        XCTAssertEqual(store.activities["claude:s1"]?.needsAttention, false)
        XCTAssertEqual(store.activities["claude:s1"]?.state, .thinking)
    }

    func test_notificationAfterStop_isIgnored() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"))
        apply(&store, event("Stop"))
        let banners = apply(&store, event("Notification", extra: #""message":"Claude is waiting for your input""#))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .finished)
        XCTAssertEqual(store.activities["claude:s1"]?.needsAttention, false)
        XCTAssertEqual(banners, [])
    }

    func test_stop_finishedWithBanner() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"))
        let banners = apply(&store, event("Stop"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .finished)
        XCTAssertEqual(banners, [Banner(activityID: "claude:s1", source: .claudeCode, title: "boring.notch", state: .finished)])
    }

    func test_sessionEnd_removes() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"))
        apply(&store, event("SessionEnd", extra: #""reason":"exit""#))
        XCTAssertNil(store.activities["claude:s1"])
    }

    func test_unknownEvent_andExtraFields_ignored() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"))
        let before = store.activities
        let e = event("Foo", extra: #""transcript_path":"/x","whatever":{"a":[1,2]}"#)
        let banners = apply(&store, e)
        XCTAssertEqual(store.activities, before)
        XCTAssertEqual(banners, [])
    }

    func test_eventWithoutSessionStart_createsActivity() {
        var store = ActivityStore()
        apply(&store, tool("Read"))
        XCTAssertEqual(store.activities["claude:s1"]?.state, .reading)
        XCTAssertEqual(store.activities["claude:s1"]?.hasPrompt, true)
    }

    func test_sameFolderName_getsSuffix() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit", session: "a", cwd: "/a/app"))
        apply(&store, event("UserPromptSubmit", session: "b", cwd: "/b/app"))
        XCTAssertEqual(store.activities["claude:a"]?.title, "app")
        XCTAssertEqual(store.activities["claude:b"]?.title, "app (2)")
    }

    func test_gitHubRepo_stored() {
        var store = ActivityStore()
        apply(&store, event("UserPromptSubmit"), repo: "o/r")
        XCTAssertEqual(store.activities["claude:s1"]?.gitHubRepo, "o/r")
    }
}
