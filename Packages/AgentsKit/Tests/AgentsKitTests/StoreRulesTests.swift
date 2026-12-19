import XCTest
@testable import AgentsKit

final class StoreRulesTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func session(_ id: String, _ state: ActivityState, at: Date? = nil, started: Date? = nil,
                 attention: Bool = false, prompt: Bool = true, repo: String? = nil) -> Activity {
        Activity(id: "claude:\(id)", source: .claudeCode, title: id, state: state,
                 startedAt: started ?? at ?? t0, updatedAt: at ?? t0, needsAttention: attention,
                 gitHubRepo: repo, hasPrompt: prompt)
    }

    func run(_ id: Int, _ state: ActivityState, at: Date? = nil, attention: Bool = false) -> Activity {
        Activity(id: "gh:\(id)", source: .githubActions, title: "r\(id)", state: state,
                 startedAt: at ?? t0, updatedAt: at ?? t0, needsAttention: attention)
    }

    func store(_ items: Activity...) -> ActivityStore {
        var s = ActivityStore()
        for a in items { s.activities[a.id] = a }
        return s
    }

    // MARK: git remote

    func test_gitHubRepo_parsesRemotes() {
        XCTAssertEqual(gitHubRepo(fromRemote: "https://github.com/o/r.git"), "o/r")
        XCTAssertEqual(gitHubRepo(fromRemote: "https://github.com/o/r"), "o/r")
        XCTAssertEqual(gitHubRepo(fromRemote: "git@github.com:o/r.git"), "o/r")
        XCTAssertEqual(gitHubRepo(fromRemote: "ssh://git@github.com/o/r"), "o/r")
        XCTAssertEqual(gitHubRepo(fromRemote: " https://github.com/o/r.git\n"), "o/r")
        XCTAssertNil(gitHubRepo(fromRemote: "https://gitlab.com/o/r.git"))
        XCTAssertNil(gitHubRepo(fromRemote: ""))
    }

    // MARK: tick

    func test_tick_staleAfter600s() {
        var s = store(session("a", .writingCode))
        s.tick(now: t0.addingTimeInterval(599))
        XCTAssertEqual(s.activities["claude:a"]?.state, .writingCode)
        s.tick(now: t0.addingTimeInterval(601))
        XCTAssertEqual(s.activities["claude:a"]?.state, .stale)
    }

    func test_tick_waitingNeverStale() {
        var s = store(session("a", .waiting, attention: true))
        s.tick(now: t0.addingTimeInterval(1000))
        XCTAssertEqual(s.activities["claude:a"]?.state, .waiting)
    }

    func test_tick_finishedRemovedAfter1800s() {
        var s = store(session("a", .finished), run(1, .succeeded))
        s.tick(now: t0.addingTimeInterval(1799))
        XCTAssertNotNil(s.activities["claude:a"])
        XCTAssertNotNil(s.activities["gh:1"])
        s.tick(now: t0.addingTimeInterval(1801))
        XCTAssertNil(s.activities["claude:a"])
        XCTAssertNil(s.activities["gh:1"])
    }

    func test_tick_runningRunNotTouched() {
        var s = store(run(1, .running))
        s.tick(now: t0.addingTimeInterval(5000))
        XCTAssertEqual(s.activities["gh:1"]?.state, .running)
    }

    // MARK: dot

    func test_dot_redWins() {
        XCTAssertEqual(store(session("a", .waiting, attention: true), run(1, .failed, attention: true)).dotColor, .red)
        XCTAssertEqual(store(session("a", .waiting, attention: true)).dotColor, .orange)
        XCTAssertEqual(store(session("a", .thinking)).dotColor, AttentionDot.none)
    }

    func test_markAllSeen_clearsRedNotOrange() {
        var s = store(session("a", .waiting, attention: true), run(1, .failed, attention: true))
        s.markAllSeen()
        XCTAssertEqual(s.dotColor, .orange)
        XCTAssertEqual(s.activities["gh:1"]?.needsAttention, false)
    }

    // MARK: closed notch

    func test_closedNotchItems_maxAndOverflow() {
        let s = store(
            session("a", .thinking, started: t0),
            session("b", .writingCode, started: t0.addingTimeInterval(1)),
            session("c", .waiting, started: t0.addingTimeInterval(2)),
            session("d", .stale, started: t0.addingTimeInterval(3)),
            run(1, .running, at: t0.addingTimeInterval(4)))
        let (items, overflow) = s.closedNotchItems(max: 3, now: t0.addingTimeInterval(5))
        XCTAssertEqual(items.map(\.id), ["claude:a", "claude:b", "claude:c"])
        XCTAssertEqual(overflow, 2)
    }

    func test_closedNotchItems_excludesNoPromptAndFinished() {
        let s = store(session("a", .thinking, prompt: false), session("b", .finished))
        XCTAssertTrue(s.closedNotchItems(max: 3, now: t0).items.isEmpty)
    }

    func test_closedNotchItems_completedRunVisibleFor10s() {
        let s = store(run(1, .succeeded, at: t0))
        XCTAssertEqual(s.closedNotchItems(max: 3, now: t0.addingTimeInterval(5)).items.count, 1)
        XCTAssertEqual(s.closedNotchItems(max: 3, now: t0.addingTimeInterval(11)).items.count, 0)
        XCTAssertEqual(store(run(2, .queued)).closedNotchItems(max: 3, now: t0).items.count, 1)
    }

    // MARK: auto-follow

    func test_autoFollowedRepos_within4h_evenAfterSessionRemoved() {
        var s = ActivityStore()
        let e = try! ClaudeHookEvent.decode(Data(#"{"session_id":"a","cwd":"/x/r","hook_event_name":"Stop"}"#.utf8))
        _ = s.apply(claude: e, gitHubRepo: "o/r", now: t0)
        s.tick(now: t0.addingTimeInterval(2000))
        XCTAssertNil(s.activities["claude:a"])
        XCTAssertEqual(s.autoFollowedRepos(now: t0.addingTimeInterval(14399)), ["o/r"])
        XCTAssertEqual(s.autoFollowedRepos(now: t0.addingTimeInterval(14401)), [])
    }
}
