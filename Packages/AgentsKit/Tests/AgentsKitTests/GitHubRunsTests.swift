import XCTest
@testable import AgentsKit

final class GitHubRunsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let repo = "smartinello1/boring.notch"

    func json(status: String, conclusion: String?, id: Int = 1) -> String {
        let c = conclusion.map { "\"\($0)\"" } ?? "null"
        return #"{"id":\#(id),"name":"build","head_branch":"main","status":"\#(status)","conclusion":\#(c),"html_url":"https://github.com/o/r/actions/runs/\#(id)","run_started_at":"2026-12-19T10:00:00Z","created_at":"2026-12-19T09:59:00Z","actor":{"login":"x"}}"#
    }

    func runs(_ items: String...) -> [WorkflowRun] {
        try! WorkflowRun.decodeRuns(Data(#"{"total_count":\#(items.count),"workflow_runs":[\#(items.joined(separator: ","))]}"#.utf8))
    }

    func test_decode_twoRuns() {
        let r = runs(json(status: "in_progress", conclusion: nil, id: 1), json(status: "completed", conclusion: "success", id: 2))
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].id, 1)
        XCTAssertEqual(r[0].status, "in_progress")
        XCTAssertNil(r[0].conclusion)
        XCTAssertEqual(r[1].conclusion, "success")
        XCTAssertEqual(r[0].html_url.absoluteString, "https://github.com/o/r/actions/runs/1")
        XCTAssertNotNil(r[0].run_started_at)
    }

    func test_runningToSuccess_emitsOneBanner() {
        var s = ActivityStore()
        XCTAssertEqual(s.apply(runs: runs(json(status: "in_progress", conclusion: nil)), repo: repo, now: t0), [])
        XCTAssertEqual(s.activities["gh:1"]?.state, .running)
        let b = s.apply(runs: runs(json(status: "completed", conclusion: "success")), repo: repo, now: t0.addingTimeInterval(30))
        XCTAssertEqual(b, [Banner(activityID: "gh:1", source: .githubActions, title: "boring.notch · build · main", state: .succeeded)])
        XCTAssertEqual(s.activities["gh:1"]?.updatedAt, t0.addingTimeInterval(30))
    }

    func test_firstSeenCompleted_noBanner() {
        var s = ActivityStore()
        XCTAssertEqual(s.apply(runs: runs(json(status: "completed", conclusion: "success")), repo: repo, now: t0), [])
        XCTAssertEqual(s.activities["gh:1"]?.state, .succeeded)
    }

    func test_failure_setsAttention() {
        var s = ActivityStore()
        _ = s.apply(runs: runs(json(status: "queued", conclusion: nil)), repo: repo, now: t0)
        XCTAssertEqual(s.activities["gh:1"]?.state, .queued)
        let b = s.apply(runs: runs(json(status: "completed", conclusion: "failure")), repo: repo, now: t0)
        XCTAssertEqual(b.map(\.state), [.failed])
        XCTAssertEqual(s.activities["gh:1"]?.needsAttention, true)
    }

    func test_statusMapping() {
        var s = ActivityStore()
        _ = s.apply(runs: runs(json(status: "waiting", conclusion: nil, id: 1),
                               json(status: "completed", conclusion: "timed_out", id: 2),
                               json(status: "completed", conclusion: "cancelled", id: 3),
                               json(status: "completed", conclusion: "skipped", id: 4)), repo: repo, now: t0)
        XCTAssertEqual(s.activities["gh:1"]?.state, .queued)
        XCTAssertEqual(s.activities["gh:2"]?.state, .failed)
        XCTAssertEqual(s.activities["gh:3"]?.state, .cancelled)
        XCTAssertEqual(s.activities["gh:4"]?.state, .cancelled)
        XCTAssertEqual(s.activities["gh:1"]?.url?.absoluteString, "https://github.com/o/r/actions/runs/1")
        XCTAssertEqual(s.activities["gh:1"]?.gitHubRepo, repo)
    }

    func test_sameRunsTwice_noChange() {
        var s = ActivityStore()
        let r = runs(json(status: "in_progress", conclusion: nil))
        _ = s.apply(runs: r, repo: repo, now: t0)
        let before = s
        XCTAssertEqual(s.apply(runs: r, repo: repo, now: t0.addingTimeInterval(60)), [])
        XCTAssertEqual(s, before)
    }

    func test_repoError_storeAndClear() {
        var s = ActivityStore()
        s.setRepoError(repo, message: "Repo non accessibile")
        XCTAssertEqual(s.repoErrors[repo], "Repo non accessibile")
        s.setRepoError(repo, message: nil)
        XCTAssertNil(s.repoErrors[repo])
    }
}
