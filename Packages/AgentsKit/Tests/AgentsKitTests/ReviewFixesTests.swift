import XCTest
@testable import AgentsKit

final class ReviewFixesTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15
    let repo = "o/r"

    func run(id: Int, status: String, conclusion: String?, updated: Date) -> WorkflowRun {
        WorkflowRun(id: id, name: "build", head_branch: "main", status: status, conclusion: conclusion,
                    html_url: URL(string: "https://github.com/o/r/actions/runs/\(id)")!,
                    run_started_at: updated.addingTimeInterval(-60), created_at: updated.addingTimeInterval(-60),
                    updated_at: updated)
    }

    // Critical #1: old completed runs must not light the dot or come back after removal.
    func test_oldFailedRun_firstSeen_isIgnored() {
        var s = ActivityStore()
        _ = s.apply(runs: [run(id: 1, status: "completed", conclusion: "failure", updated: t0.addingTimeInterval(-7 * 86400))],
                    repo: repo, now: t0)
        XCTAssertNil(s.activities["gh:1"])
        XCTAssertEqual(s.dotColor, .none)
    }

    func test_recentCompletedRun_firstSeen_usesCompletionTime_noAttention() {
        var s = ActivityStore()
        let done = t0.addingTimeInterval(-300)
        _ = s.apply(runs: [run(id: 1, status: "completed", conclusion: "failure", updated: done)], repo: repo, now: t0)
        XCTAssertEqual(s.activities["gh:1"]?.updatedAt, done)
        XCTAssertEqual(s.activities["gh:1"]?.needsAttention, false)
        XCTAssertTrue(s.closedNotchItems(max: 3, now: t0).items.isEmpty)
    }

    func test_removedRun_isNotReinserted() {
        var s = ActivityStore()
        let r = run(id: 1, status: "in_progress", conclusion: nil, updated: t0)
        _ = s.apply(runs: [r], repo: repo, now: t0)
        let done = run(id: 1, status: "completed", conclusion: "success", updated: t0.addingTimeInterval(60))
        _ = s.apply(runs: [done], repo: repo, now: t0.addingTimeInterval(60))
        s.tick(now: t0.addingTimeInterval(2000))
        XCTAssertNil(s.activities["gh:1"])
        _ = s.apply(runs: [done], repo: repo, now: t0.addingTimeInterval(2100))
        XCTAssertNil(s.activities["gh:1"])
    }

    // Important #2: runs of repos no longer watched are dropped.
    func test_retainRuns_dropsUnwatchedRepos() {
        var s = ActivityStore()
        _ = s.apply(runs: [run(id: 1, status: "in_progress", conclusion: nil, updated: t0)], repo: "o/r", now: t0)
        _ = s.apply(runs: [run(id: 2, status: "in_progress", conclusion: nil, updated: t0)], repo: "o/keep", now: t0)
        s.setRepoError("o/r", message: "x")
        s.retainRuns(forRepos: ["o/keep"])
        XCTAssertNil(s.activities["gh:1"])
        XCTAssertNotNil(s.activities["gh:2"])
        XCTAssertNil(s.repoErrors["o/r"])
    }

    // Important #3: only an explicit OAuth rejection signs out.
    func test_refreshDecision() {
        let tokens = GitHubTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: nil, refreshExpiresAt: nil)
        XCTAssertEqual(RefreshDecision(.success(.success(tokens))), .useNew(tokens))
        XCTAssertEqual(RefreshDecision(.success(.failure("bad_refresh_token"))), .signOut)
        XCTAssertEqual(RefreshDecision(.success(.expired)), .signOut)
        XCTAssertEqual(RefreshDecision(.success(.denied)), .signOut)
        XCTAssertEqual(RefreshDecision(.failure(URLError(.notConnectedToInternet))), .keepAndRetryLater)
        XCTAssertEqual(RefreshDecision(.failure(CancellationError())), .keepAndRetryLater)
        XCTAssertEqual(RefreshDecision(.success(.pending)), .keepAndRetryLater)
    }

    // Important #5: browsers must not be able to post events.
    func test_hookRequestPolicy() {
        func req(_ headers: [String: String]) -> HTTPRequest {
            HTTPRequest(method: "POST", path: "/claude", headers: headers, body: Data())
        }
        XCTAssertTrue(HookRequestPolicy.allows(req(["content-type": "application/json"])))
        XCTAssertTrue(HookRequestPolicy.allows(req(["content-type": "application/json; charset=utf-8"])))
        XCTAssertFalse(HookRequestPolicy.allows(req(["content-type": "text/plain"])))
        XCTAssertFalse(HookRequestPolicy.allows(req([:])))
        XCTAssertFalse(HookRequestPolicy.allows(req(["content-type": "application/json", "origin": "https://evil.example"])))
        XCTAssertTrue(HookRequestPolicy.allows(HTTPRequest(method: "GET", path: "/health", headers: [:], body: Data())))
    }
}
