import XCTest
@testable import AgentsKit

final class AntigravityReducerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let id = "antigravity:c1"

    func event(_ name: String, cwd: String = "/Users/x/dev/sito", extra: String = "") -> AntigravityHookEvent {
        let tail = extra.isEmpty ? "" : ", \(extra)"
        let json = #"{"conversationId":"c1","cwd":"\#(cwd)","hookEventName":"\#(name)","workspacePaths":["/x"],"modelName":"m"\#(tail)}"#
        return try! AntigravityHookEvent.decode(Data(json.utf8))
    }

    func tool(_ name: String, extra: String = "") -> AntigravityHookEvent {
        let more = extra.isEmpty ? "" : ", \(extra)"
        return event("PreToolUse", extra: #""toolCall":{"id":"t","name":"\#(name)","args":{}},"stepIdx":3\#(more)"#)
    }

    @discardableResult
    func apply(_ store: inout ActivityStore, _ e: AntigravityHookEvent) -> [Banner] {
        store.apply(antigravity: e, now: t0)
    }

    func test_preInvocation_setsThinking() {
        var store = ActivityStore()
        apply(&store, event("PreInvocation", extra: #""invocationNum":0"#))
        XCTAssertEqual(store.activities[id]?.state, .thinking)
        XCTAssertEqual(store.activities[id]?.hasPrompt, true)
        XCTAssertEqual(store.activities[id]?.source, .antigravity)
        XCTAssertEqual(store.activities[id]?.title, "sito")
    }

    func test_preToolUse_mapsTools() {
        var store = ActivityStore()
        apply(&store, tool("write_file"))
        XCTAssertEqual(store.activities[id]?.state, .writingCode)
        apply(&store, tool("edit_file"))
        XCTAssertEqual(store.activities[id]?.state, .writingCode)
        apply(&store, tool("run_command"))
        XCTAssertEqual(store.activities[id]?.state, .runningCommand)
        apply(&store, tool("read_file"))
        XCTAssertEqual(store.activities[id]?.state, .reading)
        apply(&store, tool("search_web"))
        XCTAssertEqual(store.activities[id]?.state, .searchingWeb)
        apply(&store, tool("mcp_something"))
        XCTAssertEqual(store.activities[id]?.state, .thinking)
    }

    func test_postToolUse_withError_staysThinking_detailIsError() {
        var store = ActivityStore()
        apply(&store, tool("run_command"))
        apply(&store, event("PostToolUse", extra: #""toolCall":{"id":"t","name":"run_command"},"result":"","error":"exit 1""#))
        XCTAssertEqual(store.activities[id]?.state, .thinking)
        XCTAssertEqual(store.activities[id]?.detail, "exit 1")
    }

    func test_stopError_failedWithAttention() {
        var store = ActivityStore()
        apply(&store, event("PreInvocation"))
        let banners = apply(&store, event("Stop", extra: #""terminationReason":"ERROR","error":"boom","fullyIdle":true"#))
        XCTAssertEqual(store.activities[id]?.state, .failed)
        XCTAssertEqual(store.activities[id]?.needsAttention, true)
        XCTAssertEqual(banners.map(\.state), [.failed])
    }

    func test_stopUserCanceled_removes() {
        var store = ActivityStore()
        apply(&store, event("PreInvocation"))
        let banners = apply(&store, event("Stop", extra: #""terminationReason":"USER_CANCELED""#))
        XCTAssertNil(store.activities[id])
        XCTAssertEqual(banners, [])
    }

    func test_stopNormal_finishedWithBanner() {
        var store = ActivityStore()
        apply(&store, event("PreInvocation"))
        let banners = apply(&store, event("Stop", extra: #""terminationReason":"NO_TOOL_CALL","error":"""#))
        XCTAssertEqual(store.activities[id]?.state, .finished)
        XCTAssertEqual(banners.map(\.state), [.finished])
    }

    func test_emptyCwd_titleAntigravity() {
        var store = ActivityStore()
        apply(&store, event("PreInvocation", cwd: ""))
        XCTAssertEqual(store.activities[id]?.title, "Antigravity")
    }

    func test_unknownEvent_ignored() {
        var store = ActivityStore()
        apply(&store, event("Whatever", extra: #""foo":{"bar":1}"#))
        XCTAssertTrue(store.activities.isEmpty)
    }
}
