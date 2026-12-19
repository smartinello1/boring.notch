# Agenti nel notch — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show Claude Code sessions, Antigravity sessions and GitHub Actions runs in the Boring Notch fork: icons in the closed notch, a banner on state changes, an attention dot, and an "Agenti" tab.

**Architecture:** All pure logic (models, event→state reducer, payload decoding, HTTP request parsing, GitHub/device-flow decoding) lives in a local Swift package `Packages/AgentsKit`, tested with `swift test`. The app gets a file-system-synchronized folder `boringNotch/agents/` with the side-effectful parts (localhost HTTP server on `NWListener`, GitHub client/poller, Keychain, SwiftUI views) and minimal hook-ins in existing files.

**Tech Stack:** Swift 5.9+, SwiftUI, Network.framework, URLSession, Security (Keychain), Defaults (already a dependency), XCTest.

**Spec:** `docs/superpowers/specs/2026-12-19-agents-notch-design.md`

## Global Constraints

- macOS deployment target 14.0 (app and package).
- No new third-party dependencies.
- App stays sandboxed; use only existing entitlements (`network.server`, `network.client`).
- Server listens on `127.0.0.1` only, default port `47474`; responds `204` immediately; rejects non-loopback.
- Endpoints: `POST /claude`, `POST /antigravity`, `GET /health`; optional header `X-Git-Remote`.
- Timings: banner `3 s`; stale after `600 s` without events; finished/stale removed after `1800 s`; Action icon stays `10 s` after completion; finished Actions listed `1800 s`; auto-follow repo `4 h` (`14400 s`); GitHub polling `15 s` with an active run, else `60 s`.
- Closed notch: max `3` icons then `+N`; dot orange = waiting, red = failed (red wins).
- New app code only under `boringNotch/agents/`; existing files touched only at the hook-in points listed per task.
- User-facing strings in Italian, as in the spec.
- Never modify `~/.claude/settings.json` or `~/.gemini/config/hooks.json`, and never register a GitHub App, without the user's explicit yes in chat (Task 12).

## Review Focus

1. A request body split across several TCP reads, or a request without/with wrong `Content-Length` → server waits for the full body / answers `400`, never crashes (Task 7 tests).
2. Hook payloads with unknown event names, unknown tools, missing optional fields or extra fields → ignored or mapped to `thinking`, never a decode failure that drops the session (Tasks 2–3 tests).
3. `Notification` arriving after `Stop` (Claude idle reminder) → session stays `finished`, no orange dot (Task 2 test).
4. Two sessions in folders with the same name → distinct titles `name` and `name (2)` (Task 2 test).
5. GitHub: `304 Not Modified` keeps the previous runs; `401` triggers one refresh then signed-out; `404/403` on a repo marks only that repo as not accessible (Tasks 5 and 9 tests).

---

### Task 1: Scaffolding — AgentsKit package and synchronized `agents` folder

**Files:**
- Create: `Packages/AgentsKit/Package.swift`, `Packages/AgentsKit/Sources/AgentsKit/AgentsKit.swift`, `Packages/AgentsKit/Tests/AgentsKitTests/SmokeTests.swift`
- Create: `boringNotch/agents/AgentsBootstrap.swift`
- Modify: `boringNotch.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces: library product `AgentsKit` (macOS 14), linked into target `boringNotch`; folder `boringNotch/agents` compiled into `boringNotch` automatically.

- [ ] **Step 1:** Create `Package.swift` (swift-tools-version 5.9, `platforms: [.macOS(.v14)]`, library `AgentsKit`, target `AgentsKit`, test target `AgentsKitTests`). `AgentsKit.swift` contains `public enum AgentsKit { public static let version = "0.1.0" }`. `SmokeTests.swift`: `XCTAssertEqual(AgentsKit.version, "0.1.0")`.
- [ ] **Step 2:** Run `swift test --package-path Packages/AgentsKit`. Expected: `Executed 1 test, with 0 failures`.
- [ ] **Step 3:** Edit `project.pbxproj`, copying the existing patterns:
  - a `PBXFileSystemSynchronizedRootGroup` for `agents` (pattern: `112FB72F2CCF12CC0015238C /* private */`), added to the `boringNotch` group's `children` and to the `boringNotch` target's `fileSystemSynchronizedGroups`;
  - an `XCLocalSwiftPackageReference` with `relativePath = Packages/AgentsKit;` added to the project's `packageReferences`;
  - an `XCSwiftPackageProductDependency` `AgentsKit` with `package =` the local reference, added to the target's `packageProductDependencies`;
  - a `PBXBuildFile` `AgentsKit in Frameworks` (pattern: `B19016222CC15B3D00E3F12E`) added to the target's Frameworks build phase.
  Use new unique 24-hex-char IDs.
- [ ] **Step 4:** `AgentsBootstrap.swift`: `import AgentsKit` and `enum AgentsBootstrap { static let kitVersion = AgentsKit.version }`.
- [ ] **Step 5:** Run `xcodebuild -project boringNotch.xcodeproj -scheme boringNotch -configuration Debug -derivedDataPath build/DerivedData build 2>&1 | grep -E "error:|BUILD"`. Expected: `** BUILD SUCCEEDED **`.
- [ ] **Step 6:** Commit: `git add Packages boringNotch/agents boringNotch.xcodeproj/project.pbxproj && git commit -m "agents: scaffold AgentsKit package and agents folder"`.

---

### Task 2: Activity model and Claude Code reducer

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/Activity.swift`, `ClaudeHookEvent.swift`, `ActivityStore.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/ClaudeReducerTests.swift`, fixtures inline as JSON strings

**Interfaces:**
- Produces:
  - `public enum ActivitySource: String, Codable { case claudeCode, antigravity, githubActions }`
  - `public enum ActivityState: String, Codable { case thinking, writingCode, runningCommand, reading, searchingWeb, subagent, waiting, finished, failed, stale, queued, running, succeeded, cancelled }`
  - `public struct Activity: Identifiable, Equatable { public let id: String; public let source: ActivitySource; public var title: String; public var state: ActivityState; public var detail: String?; public var startedAt: Date; public var updatedAt: Date; public var needsAttention: Bool; public var url: URL?; public var cwd: String?; public var gitHubRepo: String?; public var hasPrompt: Bool }` — `id` is `"claude:<session_id>"`, `"antigravity:<conversationId>"`, `"gh:<runId>"`.
  - `public struct Banner: Equatable { public let activityID: String; public let source: ActivitySource; public let title: String; public let state: ActivityState }`
  - `public struct ClaudeHookEvent: Decodable { session_id: String; cwd: String?; hook_event_name: String; tool_name: String?; tool_input: ToolInput?; message: String? }` with `ToolInput { file_path: String?; notebook_path: String?; command: String? }`; `public static func decode(_ data: Data) throws -> ClaudeHookEvent`.
  - `public struct ActivityStore { public private(set) var activities: [String: Activity]; public init(); public mutating func apply(claude: ClaudeHookEvent, gitHubRepo: String?, now: Date) -> [Banner] }`

- [ ] **Step 1: Write failing tests** (`ClaudeReducerTests`), each building events from JSON strings:
  - `test_userPromptSubmit_setsThinking`: SessionStart then UserPromptSubmit for `session_id "s1"`, `cwd "/Users/x/dev/boring.notch"` → `activities["claude:s1"]?.state == .thinking`, `title == "boring.notch"`, `hasPrompt == true`.
  - `test_sessionStart_alone_hasNoPrompt`: → `hasPrompt == false`.
  - `test_preToolUse_mapsTools`: `Edit` with `file_path "/a/ContentView.swift"` → `.writingCode`, `detail == "ContentView.swift"`; `Bash` `command "xcodebuild build"` → `.runningCommand`, `detail == "xcodebuild build"`; `Grep` → `.reading`; `WebFetch` → `.searchingWeb`; `Task` → `.subagent`; `mcp__foo__bar` → `.thinking`.
  - `test_bashDetail_truncatedTo60`: 100-char command → `detail.count == 60`.
  - `test_postToolUse_backToThinking`.
  - `test_notification_setsWaitingWithAttention_andBanner`: → state `.waiting`, `needsAttention`, `detail == message`, returns `[Banner(state: .waiting)]`.
  - `test_eventAfterWaiting_clearsAttention`: Notification then PostToolUse → `needsAttention == false`, `.thinking`.
  - `test_notificationAfterStop_isIgnored`: Stop then Notification → `.finished`, `needsAttention == false`, returns `[]`.
  - `test_stop_finishedWithBanner`: returns `[Banner(state: .finished)]`.
  - `test_sessionEnd_removes`.
  - `test_unknownEvent_andExtraFields_ignored`: `hook_event_name "Foo"` plus unknown keys → no throw, no state change.
  - `test_eventWithoutSessionStart_createsActivity`: first event is PreToolUse → activity exists.
  - `test_sameFolderName_getsSuffix`: two sessions with `cwd` `/a/app` and `/b/app` → titles `"app"` and `"app (2)"`.
  - `test_gitHubRepo_stored`: `apply(..., gitHubRepo: "o/r", ...)` → `gitHubRepo == "o/r"`.
- [ ] **Step 2:** Run `swift test --package-path Packages/AgentsKit --filter ClaudeReducerTests`. Expected: FAIL (types not defined).
- [ ] **Step 3:** Implement per the spec's Claude mapping table. Tool sets: writing `Edit, Write, MultiEdit, NotebookEdit`; command `Bash`; reading `Read, Grep, Glob`; web `WebSearch, WebFetch`; subagent `Task, Agent`. Detail for writing = last path component of `file_path ?? notebook_path`.
- [ ] **Step 4:** Run the tests. Expected: all pass.
- [ ] **Step 5:** Commit `agents: activity model and Claude Code reducer`.

---

### Task 3: Antigravity reducer

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/AntigravityHookEvent.swift`; Modify: `ActivityStore.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/AntigravityReducerTests.swift`

**Interfaces:**
- Consumes: `Activity`, `ActivityStore`, `Banner` (Task 2).
- Produces: `public struct AntigravityHookEvent: Decodable { conversationId: String; cwd: String?; hookEventName: String; toolCall: ToolCall?; terminationReason: String?; error: String? }`, `ToolCall { name: String; args: Args? }`, `Args { path: String?; file_path: String?; command: String? }`; `public mutating func apply(antigravity: AntigravityHookEvent, now: Date) -> [Banner]`.

- [ ] **Step 1: Failing tests:** `PreInvocation` → `.thinking`, `hasPrompt`; `PreToolUse` `write_file`/`edit_file` → `.writingCode`; `run_command` → `.runningCommand`; `read_file` → `.reading`; `search_web` → `.searchingWeb`; unknown tool → `.thinking`; `PostToolUse` with non-empty `error` → `.thinking` and `detail == error`; `Stop` `terminationReason "ERROR"` → `.failed`, `needsAttention`, banner `.failed`; `Stop` `"USER_CANCELED"` → removed, no banner; `Stop` `"NO_TOOL_CALL"` → `.finished`, banner; `cwd ""` → title `"Antigravity"`; unknown fields ignored.
- [ ] **Step 2:** Run `--filter AntigravityReducerTests`. Expected: FAIL.
- [ ] **Step 3:** Implement per the spec's Antigravity table. Antigravity never produces `.waiting`.
- [ ] **Step 4:** Run. Expected: pass.
- [ ] **Step 5:** Commit `agents: Antigravity reducer`.

---

### Task 4: Time-based rules, closed-notch selection, attention, auto-follow

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/GitRemote.swift`; Modify: `ActivityStore.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/StoreRulesTests.swift`

**Interfaces:**
- Produces:
  - `public func gitHubRepo(fromRemote remote: String) -> String?` — accepts `https://github.com/o/r(.git)`, `git@github.com:o/r(.git)`, `ssh://git@github.com/o/r`; returns `"o/r"`; nil for other hosts/empty.
  - `public mutating func tick(now: Date)` — working sessions with `updatedAt` older than 600 s → `.stale`; `.finished/.stale/.failed` sessions older than 1800 s → removed; completed GitHub runs older than 1800 s → removed.
  - `public mutating func markAllSeen()` — clears `needsAttention` on `.failed` items.
  - `public var dotColor: AttentionDot` with `public enum AttentionDot { case none, orange, red }`.
  - `public func closedNotchItems(max: Int, now: Date) -> (items: [Activity], overflow: Int)` — sessions with `hasPrompt` in a working state or `.waiting` or `.stale`, plus GitHub runs `.queued/.running` or completed less than 10 s ago; sorted by `startedAt`.
  - `public func autoFollowedRepos(now: Date) -> Set<String>` — `gitHubRepo` of Claude sessions with `updatedAt` within 14400 s.
- [ ] **Step 1: Failing tests:** remote parsing (3 formats, `.git` suffix, gitlab → nil); stale at 601 s, not at 599 s; finished removed at 1801 s; `dotColor` red when failed+waiting, orange with only waiting; `markAllSeen` clears red, not orange; `closedNotchItems(max: 3)` with 5 active → 3 items, overflow 2; session without prompt excluded; finished session excluded; run completed 5 s ago included, 11 s ago excluded; auto-follow included at 4 h − 1 s, excluded at 4 h + 1 s.
- [ ] **Step 2:** Run `--filter StoreRulesTests`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run all package tests. Expected: pass.
- [ ] **Step 5:** Commit `agents: store time rules, closed-notch selection, auto-follow`.

---

### Task 5: GitHub runs decoding and reducer

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/GitHubModels.swift`; Modify: `ActivityStore.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/GitHubRunsTests.swift`

**Interfaces:**
- Produces:
  - `public struct WorkflowRun: Decodable, Equatable { id: Int; name: String?; head_branch: String?; status: String; conclusion: String?; html_url: URL; run_started_at: Date? ; created_at: Date }` and `public struct WorkflowRunsResponse: Decodable { workflow_runs: [WorkflowRun] }`; `public static func decodeRuns(_ data: Data) throws -> [WorkflowRun]` (ISO-8601 dates).
  - `public mutating func apply(runs: [WorkflowRun], repo: String, now: Date) -> [Banner]` — title `"<repo name> · <workflow> · <branch>"`; `queued/waiting/requested/pending` → `.queued`, `in_progress` → `.running`; `completed` + `success` → `.succeeded`; `failure/timed_out/startup_failure` → `.failed` with `needsAttention`; `cancelled/skipped` → `.cancelled`. Banner only when a run already in the store moves to a completed state (not for runs first seen already completed).
  - `public mutating func setRepoError(_ repo: String, message: String?)` and `public private(set) var repoErrors: [String: String]`.
- [ ] **Step 1: Failing tests:** decode a fixture with 2 runs; running→success emits one `.succeeded` banner; first-seen completed run emits no banner; failure sets attention; title uses the repo name only (`"boring.notch · build · main"` for repo `smartinello1/boring.notch`); applying the same runs twice (the 304 case reuses the previous array) changes nothing and emits no banner; `setRepoError` stores and clears.
- [ ] **Step 2:** Run `--filter GitHubRunsTests`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass.
- [ ] **Step 5:** Commit `agents: GitHub runs decoding and reducer`.

---

### Task 6: Device flow decoding

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/DeviceFlow.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/DeviceFlowTests.swift`

**Interfaces:**
- Produces:
  - `public struct DeviceCode: Decodable, Equatable { device_code: String; user_code: String; verification_uri: URL; expires_in: Int; interval: Int }`
  - `public struct GitHubTokens: Codable, Equatable { accessToken: String; refreshToken: String?; accessExpiresAt: Date?; refreshExpiresAt: Date? }`
  - `public enum TokenPollResult: Equatable { case success(GitHubTokens), pending, slowDown(newInterval: Int), expired, denied, failure(String) }`
  - `public func parseTokenResponse(_ data: Data, now: Date) -> TokenPollResult` — maps GitHub's `error` values `authorization_pending`, `slow_down` (uses `interval` field, else +5), `expired_token`, `access_denied`; success converts `expires_in`/`refresh_token_expires_in` to dates.
- [ ] **Step 1: Failing tests** for each case above, plus a success without refresh token (classic token) → `refreshToken == nil`, `accessExpiresAt == nil`.
- [ ] **Step 2:** Run `--filter DeviceFlowTests`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass.
- [ ] **Step 5:** Commit `agents: device flow token parsing`.

---

### Task 7: Minimal HTTP request parser

**Files:**
- Create: `Packages/AgentsKit/Sources/AgentsKit/HTTPRequestParser.swift`
- Test: `Packages/AgentsKit/Tests/AgentsKitTests/HTTPRequestParserTests.swift`

**Interfaces:**
- Produces: `public struct HTTPRequest: Equatable { method: String; path: String; headers: [String: String] /* lowercased keys */; body: Data }`; `public enum HTTPParseResult: Equatable { case incomplete, complete(HTTPRequest, consumed: Int), invalid }`; `public enum HTTPRequestParser { public static func parse(_ buffer: Data, maxBodyBytes: Int = 1_048_576) -> HTTPParseResult }`.
- [ ] **Step 1: Failing tests:** full POST with `Content-Length` → `.complete` with exact body; same request cut in the middle of the headers → `.incomplete`; cut in the middle of the body → `.incomplete`; GET without body → `.complete`; malformed request line → `.invalid`; `Content-Length` above `maxBodyBytes` → `.invalid`; header names case-insensitive (`x-git-remote`).
- [ ] **Step 2:** Run `--filter HTTPRequestParserTests`. Expected: FAIL.
- [ ] **Step 3:** Implement (split on `\r\n\r\n`; no chunked encoding support → `.invalid` when `Transfer-Encoding: chunked`).
- [ ] **Step 4:** Run. Expected: pass.
- [ ] **Step 5:** Commit `agents: minimal HTTP request parser`.

---

### Task 8: Hook server and AgentsManager in the app

**Files:**
- Create: `boringNotch/agents/AgentsDefaults.swift`, `boringNotch/agents/AgentHookServer.swift`, `boringNotch/agents/AgentsManager.swift`
- Modify: `boringNotch/boringNotchApp.swift` (start in `applicationDidFinishLaunching`, stop on terminate); delete `boringNotch/agents/AgentsBootstrap.swift`

**Interfaces:**
- Consumes: `ActivityStore`, `ClaudeHookEvent.decode`, `AntigravityHookEvent`, `HTTPRequestParser`, `gitHubRepo(fromRemote:)`.
- Produces:
  - `Defaults.Keys`: `agentsServerPort` (Int, 47474), `agentsClaudeEnabled` (Bool, true), `agentsAntigravityEnabled` (Bool, true), `agentsGitHubEnabled` (Bool, true), `agentsFollowedRepos` ([String], []), `agentsBannerDuration` (Double, 3.0), `agentsMaxClosedIcons` (Int, 3), `agentsGitHubClientID` (String, "").
  - `final class AgentHookServer { enum Status: Equatable { case stopped, listening(port: UInt16), failed(String) }; init(onRequest: @escaping (HTTPRequest) -> Void); func start(port: UInt16); func stop(); var onStatusChange: ((Status) -> Void)? }` — `NWListener` with `requiredLocalEndpoint` `127.0.0.1`, accumulates bytes per connection until `.complete`, replies `HTTP/1.1 204 No Content` (`200` with body `ok` for `/health`, `404` unknown path, `400` invalid), closes.
  - `@MainActor final class AgentsManager: ObservableObject { static let shared; @Published private(set) var store: ActivityStore; @Published private(set) var serverStatus: AgentHookServer.Status; @Published private(set) var currentBanner: Banner?; func start(); func stop(); func markAllSeen() }` — routes `/claude` and `/antigravity` (respecting the enabled flags), a 30 s `tick` timer, and a banner queue showing each `Banner` for `agentsBannerDuration` seconds.
- [ ] **Step 1:** Implement the three files and the start/stop calls.
- [ ] **Step 2:** Build (command from Task 1 Step 5). Expected: `BUILD SUCCEEDED`.
- [ ] **Step 3:** Launch `build/DerivedData/Build/Products/Debug/Boring Notch.app`, then run `curl -s -w '%{http_code}' http://127.0.0.1:47474/health`. Expected: `ok200`.
- [ ] **Step 4:** Run `echo '{"session_id":"t1","cwd":"/tmp/demo","hook_event_name":"UserPromptSubmit"}' | curl -s -o /dev/null -w '%{http_code}' -X POST --data-binary @- http://127.0.0.1:47474/claude`. Expected: `204`. Then quit the app and run the same command with `-m 1`: it must return in under 1 s with code `000`.
- [ ] **Step 5:** Start a second app copy or `nc -l 47474` before launching to occupy the port → `serverStatus == .failed(...)`, the app does not crash (check with `log stream --predicate 'process == "Boring Notch"'` or a temporary print).
- [ ] **Step 6:** Commit `agents: localhost hook server and AgentsManager`.

---

### Task 9: GitHub sign-in, client and poller

**Files:**
- Create: `boringNotch/agents/Keychain.swift`, `boringNotch/agents/GitHubAuth.swift`, `boringNotch/agents/GitHubClient.swift`, `boringNotch/agents/GitHubPoller.swift`
- Modify: `boringNotch/agents/AgentsManager.swift` (own the poller, expose auth)

**Interfaces:**
- Consumes: `DeviceCode`, `GitHubTokens`, `parseTokenResponse`, `WorkflowRun.decodeRuns`, `ActivityStore.apply(runs:repo:now:)`, `setRepoError`, `autoFollowedRepos`, Defaults keys from Task 8.
- Produces:
  - `enum Keychain { static func save(_ data: Data, account: String) throws; static func load(account: String) -> Data?; static func delete(account: String) }` — generic password, service `"<bundle id>.github"`.
  - `@MainActor final class GitHubAuth: ObservableObject { enum State: Equatable { case signedOut, awaitingUser(userCode: String, verificationURL: URL), signedIn(login: String), error(String) }; @Published private(set) var state; func signIn() async; func signOut(); func usePersonalToken(_ token: String) async; func validAccessToken() async -> String? }` — device flow: `POST https://github.com/login/device/code` (`client_id`), open the verification URL with `NSWorkspace`, poll `POST https://github.com/login/oauth/access_token` with `grant_type=urn:ietf:params:oauth:grant-type:device_code` at `interval`; refresh with `grant_type=refresh_token` when `accessExpiresAt` is within 60 s; login via `GET https://api.github.com/user`. `Accept: application/json` on oauth endpoints. If `agentsGitHubClientID` is empty, `signIn()` sets `.error("Client ID mancante: configuralo nelle impostazioni")`.
  - `struct GitHubClient { func runs(repo: String, actor: String, token: String, etag: String?) async throws -> RunsResult }` with `enum RunsResult { case notModified, runs([WorkflowRun], etag: String?) }` and `enum GitHubError: Error { case unauthorized, notAccessible, http(Int), network(String) }` — `GET /repos/{repo}/actions/runs?actor={login}&per_page=10`, headers `Authorization: Bearer`, `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28`, `If-None-Match`.
  - `@MainActor final class GitHubPoller { init(auth: GitHubAuth, onRuns: @escaping (String, [WorkflowRun]) -> Void, onRepoError: @escaping (String, String?) -> Void); func start(reposProvider: @escaping () -> Set<String>, hasActiveRun: @escaping () -> Bool); func stop(); func pollNow() }` — interval 15 s / 60 s, keeps per-repo ETag and last runs (on `.notModified` re-sends the cached array), on `.unauthorized` asks `auth` for one refresh and retries once, then leaves auth `.signedOut`; `.notAccessible` → `onRepoError(repo, "Repo non accessibile: installa la GitHub App su questo account")`.
- [ ] **Step 1:** Implement Keychain and verify with a throwaway call in a `#if DEBUG` block or a temporary button: save, load equal, delete, load nil. Remove the throwaway code.
- [ ] **Step 2:** Implement `GitHubAuth`, `GitHubClient`, `GitHubPoller`; repos = `agentsFollowedRepos ∪ store.autoFollowedRepos(now:)`.
- [ ] **Step 3:** Build. Expected: `BUILD SUCCEEDED`.
- [ ] **Step 4:** Real GitHub calls are verified in Task 12 Step 4, once the sign-in UI exists. Here, check only that with GitHub disabled or signed out the poller makes no requests and the app runs normally.
- [ ] **Step 5:** Commit `agents: GitHub sign-in, client and poller`.

---

### Task 10: Closed notch — icons, dot and banner

**Files:**
- Create: `boringNotch/agents/AgentClosedIndicators.swift`, `boringNotch/agents/AgentBannerView.swift`, `boringNotch/agents/ActivityIcon.swift`
- Modify: `boringNotch/ContentView.swift` (right side of `MusicLiveActivity()`, the closed-state `if/else` chain around lines 260–300, the sneak-peek area around line 303), `boringNotch/BoringViewCoordinator.swift` (only if a new `SneakContentType` case is needed; prefer driving the banner from `AgentsManager.currentBanner`)

**Interfaces:**
- Consumes: `AgentsManager.shared.store.closedNotchItems(max:now:)`, `.dotColor`, `.currentBanner`.
- Produces: `struct ActivityIcon: View { let activity: Activity }` (SF Symbols: `sparkle` breathing = thinking, `pencil` = writingCode, `terminal` = runningCommand, `magnifyingglass` = reading, `globe` = searchingWeb, `person.2` = subagent, orange tint = waiting, gray = stale; Actions: `arrow.triangle.2.circlepath` rotating, green `checkmark.circle`, red `xmark.circle`; Antigravity sessions use a distinct base shape/tint from Claude); `struct AgentClosedIndicators: View` (up to `agentsMaxClosedIcons` icons, `+N` text, dot at the far right); `struct AgentBannerView: View { let banner: Banner }` (text `"<titolo> · <stato>"`, Italian state labels: pensa, scrive codice, esegue un comando, legge il codice, cerca sul web, subagente, ti aspetta, ha finito, errore, inattiva, in coda, in corso, riuscita, fallita, annullata).
- [ ] **Step 1:** Implement the views.
- [ ] **Step 2:** In `MusicLiveActivity()` replace the right-side content with `AgentClosedIndicators()` when `closedNotchItems` is non-empty or the dot is not `.none`; otherwise keep the visualizer. The right side width must not exceed the current one.
- [ ] **Step 3:** Add a branch to the closed chain: no music playing and agents active → face/empty on the left (as today), `AgentClosedIndicators()` on the right.
- [ ] **Step 4:** Show `AgentBannerView` below the closed notch while `currentBanner != nil`, the same way the existing standard sneak peek is laid out.
- [ ] **Step 5:** Build, launch, and drive it with curl: send `UserPromptSubmit`, `PreToolUse` (`Edit`), `Notification`, `Stop` for two sessions, with and without music playing. Check by eye (ask the user to look if no screenshot access): icons appear on the right, music stays on the left, orange then no dot, banner for 3 s, `+N` with 4+ sessions.
- [ ] **Step 6:** Commit `agents: closed-notch indicators, dot and banner`.

---

### Task 11: "Agenti" tab

**Files:**
- Create: `boringNotch/agents/AgentsTabView.swift`
- Modify: `boringNotch/enums/generic.swift` (`case agents` in `NotchViews`), `boringNotch/components/Tabs/TabSelectionView.swift` (`TabModel(label: "Agenti", icon: "sparkles", view: .agents)`), `boringNotch/ContentView.swift` (`case .agents: AgentsTabView()` in the open-state switch)

**Interfaces:**
- Consumes: `AgentsManager.shared` (`store`, `markAllSeen()`, `githubAuth`), Defaults `agentsFollowedRepos`.
- Produces: `struct AgentsTabView: View`.
- [ ] **Step 1:** Implement per the spec mockup: section "SESSIONI" (icon, title, state label · detail, elapsed time, orange/red marker) and "GITHUB ACTIONS" (icon, title, elapsed or "fallita", `+ repo` button opening an inline `owner/repo` field validated by `GitHubClient.runs`; repo errors shown under the section; sign-in prompt when signed out). Click on a session activates the terminal/Claude/Antigravity app (`NSWorkspace` / `NSRunningApplication` best effort); click on a run opens `html_url`; context menu "Smetti di seguire il repo" removes it from `agentsFollowedRepos`. Empty state text links to settings.
- [ ] **Step 2:** Call `markAllSeen()` in `onAppear` of the tab.
- [ ] **Step 3:** Build and verify with curl events and a followed repo: rows, ordering, red dot cleared after opening the tab, `+ repo` adds and persists across relaunch.
- [ ] **Step 4:** Commit `agents: Agenti tab`.

---

### Task 12: Settings, hook installation, GitHub App, end-to-end

**Files:**
- Create: `boringNotch/agents/AgentsSettingsView.swift`, `boringNotch/agents/HookSnippets.swift`
- Modify: `boringNotch/components/Settings/SettingsView.swift` (`NavigationLink(value: "Agenti")` + `case "Agenti": AgentsSettingsView()`)

**Interfaces:**
- Produces: `enum HookSnippets { static func claudeSettingsJSON(port: Int) -> String; static func antigravityHooksJSON(port: Int) -> String }` using the exact `curl` command from the spec (Claude with `X-Git-Remote` via `$CLAUDE_PROJECT_DIR`, Antigravity without).
- [ ] **Step 1:** Implement the settings section per the spec: source toggles, port + server status, the two snippets with "Copia", "Accedi con GitHub"/"Esci" with login, advanced: Client ID field and personal token field, followed repos list, banner duration, max icons.
- [ ] **Step 2:** Build and check the section renders and Copia puts the snippet on the clipboard.
- [ ] **Step 3: User steps — ask in chat first, act only on a yes:**
  - Guide the user to register a GitHub App (Settings → Developer settings → GitHub Apps → New): callback not needed, "Enable Device Flow" on, permissions Actions: Read-only, Metadata: Read-only, then install it on their account. The user pastes the Client ID into the app's settings.
  - Ask before merging the Claude hooks block into `~/.claude/settings.json` (preserve existing keys; back up the file first) and the Antigravity block into `~/.gemini/config/hooks.json`.
- [ ] **Step 4:** End to end: sign in with the device flow; open a real Claude Code session in a repo, send a prompt → icon and states change; let it ask a permission → orange; let it finish → banner; push → run appears and completes with a banner. Repeat a short task in Antigravity; if its hooks do not fire, report it to the user (known issue) instead of working around it.
- [ ] **Step 5:** Run `swift test --package-path Packages/AgentsKit` and the full build once more. Expected: all tests pass, `BUILD SUCCEEDED`.
- [ ] **Step 6:** Commit `agents: settings section and hook snippets`.
