import XCTest
@testable import AgentsKit

final class SessionRoutingTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func claudeEvent(_ name: String, session: String = "s1") -> ClaudeHookEvent {
        try! ClaudeHookEvent.decode(Data(#"{"session_id":"\#(session)","cwd":"/Users/x/dev/app","hook_event_name":"\#(name)"}"#.utf8))
    }

    func activity(source: ActivitySource = .claudeCode, cwd: String? = "/Users/x/dev/app",
                  url: URL? = nil, locator: SessionLocator? = nil) -> Activity {
        var a = Activity(id: "x", source: source, title: "app", state: .thinking, startedAt: t0, updatedAt: t0,
                         url: url, cwd: cwd)
        a.locator = locator
        return a
    }

    // MARK: Locator parsing

    func test_locator_fromHeaders() {
        let l = SessionLocator(headers: [
            "x-claude-entrypoint": "cli",
            "x-claude-host-session": "local_abc-123",
            "x-tty": "  ttys004 ",
            "x-app-bundle": "com.mitchellh.ghostty",
            "x-term-program": "ghostty",
        ])
        XCTAssertEqual(l?.entrypoint, "cli")
        XCTAssertEqual(l?.hostSessionID, "local_abc-123")
        XCTAssertEqual(l?.tty, "ttys004")
        XCTAssertEqual(l?.appBundleID, "com.mitchellh.ghostty")
    }

    func test_locator_ignoresEmptyAndNoTTY() {
        XCTAssertNil(SessionLocator(headers: ["x-tty": "??", "x-app-bundle": "", "x-claude-entrypoint": " "]))
        XCTAssertNil(SessionLocator(headers: [:]))
    }

    func test_locator_normalizesDevPrefix() {
        XCTAssertEqual(SessionLocator(headers: ["x-tty": "/dev/ttys009"])?.tty, "ttys009")
        XCTAssertEqual(SessionLocator.normalizeTTY("/dev/ttys009"), "ttys009")
    }

    func test_locator_termProgramFallsBackToBundle() {
        XCTAssertEqual(SessionLocator(headers: ["x-term-program": "Apple_Terminal"])?.appBundleID, "com.apple.Terminal")
        XCTAssertEqual(SessionLocator(headers: ["x-term-program": "iTerm.app"])?.appBundleID, "com.googlecode.iterm2")
        XCTAssertEqual(SessionLocator(headers: ["x-term-program": "ghostty"])?.appBundleID, "com.mitchellh.ghostty")
        // An explicit bundle wins over TERM_PROGRAM (e.g. VS Code forks report "vscode").
        XCTAssertEqual(SessionLocator(headers: ["x-term-program": "vscode", "x-app-bundle": "com.google.antigravity"])?.appBundleID,
                       "com.google.antigravity")
    }

    // MARK: Store keeps the locator

    func test_store_storesAndMergesLocator() {
        var store = ActivityStore()
        let first = SessionLocator(headers: ["x-tty": "ttys001", "x-app-bundle": "com.mitchellh.ghostty"])
        _ = store.apply(claude: claudeEvent("SessionStart"), gitHubRepo: nil, locator: first, now: t0)
        _ = store.apply(claude: claudeEvent("UserPromptSubmit"), gitHubRepo: nil, locator: nil, now: t0)
        XCTAssertEqual(store.activities["claude:s1"]?.locator?.tty, "ttys001")
        let second = SessionLocator(headers: ["x-claude-entrypoint": "cli"])
        _ = store.apply(claude: claudeEvent("PreToolUse"), gitHubRepo: nil, locator: second, now: t0)
        let merged = store.activities["claude:s1"]?.locator
        XCTAssertEqual(merged?.tty, "ttys001")
        XCTAssertEqual(merged?.entrypoint, "cli")
    }

    func test_store_antigravityStoresLocator() {
        var store = ActivityStore()
        let e = try! AntigravityHookEvent.decode(Data(#"{"conversationId":"c1","cwd":"/p","hookEventName":"PreInvocation"}"#.utf8))
        _ = store.apply(antigravity: e, locator: SessionLocator(headers: ["x-app-bundle": "com.google.antigravity-ide"]), now: t0)
        XCTAssertEqual(store.activities["antigravity:c1"]?.locator?.appBundleID, "com.google.antigravity-ide")
    }

    // MARK: Routing

    func test_route_githubRunOpensURL() {
        let url = URL(string: "https://github.com/o/r/actions/runs/1")!
        XCTAssertEqual(SessionRouter.target(for: activity(source: .githubActions, url: url)), .openURL(url))
    }

    func test_route_claudeDesktopOpensExactSession() {
        let l = SessionLocator(headers: ["x-claude-entrypoint": "claude-desktop",
                                         "x-claude-host-session": "local_67dc949e-dcac-4bc0-a5b1-9751c0cdd8dd",
                                         "x-app-bundle": "com.anthropic.claudefordesktop"])
        XCTAssertEqual(SessionRouter.target(for: activity(locator: l)),
                       .openURL(URL(string: "claude://code/continue?session=local_67dc949e-dcac-4bc0-a5b1-9751c0cdd8dd")!))
    }

    func test_route_rejectsMalformedHostSession() {
        let l = SessionLocator(headers: ["x-claude-host-session": "local_../../evil?x=1",
                                         "x-app-bundle": "com.anthropic.claudefordesktop"])
        XCTAssertEqual(SessionRouter.target(for: activity(locator: l)),
                       .activate(bundleIDs: ["com.anthropic.claudefordesktop"]))
    }

    func test_route_terminalTabByTTY() {
        for bundle in ["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2"] {
            let l = SessionLocator(headers: ["x-tty": "ttys007", "x-app-bundle": bundle])
            XCTAssertEqual(SessionRouter.target(for: activity(locator: l)), .terminalTab(bundleID: bundle, tty: "ttys007"))
        }
    }

    func test_route_unscriptableTerminalJustActivates() {
        let l = SessionLocator(headers: ["x-tty": "ttys007", "x-app-bundle": "dev.warp.Warp-Stable"])
        XCTAssertEqual(SessionRouter.target(for: activity(locator: l)), .activate(bundleIDs: ["dev.warp.Warp-Stable"]))
    }

    func test_route_editorOpensProjectFolder() {
        let l = SessionLocator(headers: ["x-tty": "ttys002", "x-app-bundle": "com.microsoft.VSCode"])
        XCTAssertEqual(SessionRouter.target(for: activity(locator: l)),
                       .openFolder(bundleID: "com.microsoft.VSCode", path: "/Users/x/dev/app"))
    }

    func test_route_claudeWithoutLocatorFallsBack() {
        XCTAssertEqual(SessionRouter.target(for: activity()), .activate(bundleIDs: SessionRouter.claudeFallbackApps))
    }

    func test_route_antigravityOpensFolderInItsApp() {
        let l = SessionLocator(headers: ["x-app-bundle": "com.google.antigravity-ide"])
        XCTAssertEqual(SessionRouter.target(for: activity(source: .antigravity, locator: l)),
                       .openFolder(bundleID: "com.google.antigravity-ide", path: "/Users/x/dev/app"))
    }

    func test_route_antigravityWithoutBundleOpensFolderOnlyInRunningIDE() {
        XCTAssertEqual(SessionRouter.target(for: activity(source: .antigravity)),
                       .openFolderIfRunning(bundleID: "com.google.antigravity-ide", path: "/Users/x/dev/app",
                                            otherwise: SessionRouter.antigravityApps))
        XCTAssertEqual(SessionRouter.target(for: activity(source: .antigravity, cwd: nil)),
                       .activate(bundleIDs: SessionRouter.antigravityApps))
    }

    // MARK: AppleScript

    func test_appleScript_ghosttyFocusesTerminalByTTY() {
        let s = SessionRouter.appleScript(bundleID: "com.mitchellh.ghostty", tty: "ttys007")!
        XCTAssertTrue(s.contains(#"tell application id "com.mitchellh.ghostty""#))
        XCTAssertTrue(s.contains(#""/dev/ttys007""#))
        XCTAssertTrue(s.contains("focus"))
    }

    func test_appleScript_terminalAndITerm() {
        XCTAssertTrue(SessionRouter.appleScript(bundleID: "com.apple.Terminal", tty: "ttys001")!.contains("selected tab"))
        XCTAssertTrue(SessionRouter.appleScript(bundleID: "com.googlecode.iterm2", tty: "ttys001")!.contains("select"))
        XCTAssertNil(SessionRouter.appleScript(bundleID: "dev.warp.Warp-Stable", tty: "ttys001"))
    }

    func test_appleScript_refusesUnsafeTTY() {
        XCTAssertNil(SessionRouter.appleScript(bundleID: "com.mitchellh.ghostty", tty: #"ttys1" & do shell script "x"#))
    }

    // MARK: Snippets send the locator headers

    func test_snippets_sendLocatorHeaders() {
        let c = HookSnippets.claudeCommand(port: 47474)
        XCTAssertTrue(c.contains(#"-H "X-Claude-Entrypoint: $CLAUDE_CODE_ENTRYPOINT""#))
        XCTAssertTrue(c.contains(#"-H "X-Claude-Host-Session: $CLAUDE_CODE_HOST_SESSION_ID""#))
        XCTAssertTrue(c.contains(#"-H "X-TTY: $(ps -o tty= -p $PPID 2>/dev/null)""#))
        XCTAssertTrue(c.contains(#"-H "X-App-Bundle: $__CFBundleIdentifier""#))
        XCTAssertTrue(c.contains(#"-H "X-Term-Program: $TERM_PROGRAM""#))
        let a = HookSnippets.antigravityCommand(port: 47474)
        XCTAssertTrue(a.contains(#"-H "X-App-Bundle: $__CFBundleIdentifier""#))
    }

    // Antigravity.app (the agent manager) declares no document types: asking it to open a folder
    // makes macOS show "non può aprire il documento". It must only be activated.
    func test_route_antigravityAgentManagerIsActivatedNotAskedToOpenFolder() {
        let l = SessionLocator(headers: ["x-app-bundle": "com.google.antigravity"])
        XCTAssertEqual(SessionRouter.target(for: activity(source: .antigravity, locator: l)),
                       .activate(bundleIDs: ["com.google.antigravity"]))
    }

    func test_route_claudeInAntigravityAgentManagerIsActivated() {
        let l = SessionLocator(headers: ["x-app-bundle": "com.google.antigravity"])
        XCTAssertEqual(SessionRouter.target(for: activity(source: .claudeCode, locator: l)),
                       .activate(bundleIDs: ["com.google.antigravity"]))
    }
}

final class AppChoiceTests: XCTestCase {
    let ag = SessionRouter.antigravityApps

    func test_prefersFirstRunningApp() {
        XCTAssertEqual(SessionRouter.appToBringForward(ag, running: ["com.google.antigravity-ide"], installed: Set(ag), launchIfNoneRunning: true),
                       .init(bundleID: "com.google.antigravity-ide", launch: false))
    }

    // Clicking an Antigravity session with Antigravity closed did nothing: it must open the app.
    func test_launchesFirstInstalledWhenNoneRuns() {
        XCTAssertEqual(SessionRouter.appToBringForward(ag, running: [], installed: ["com.google.antigravity-ide"], launchIfNoneRunning: true),
                       .init(bundleID: "com.google.antigravity-ide", launch: true))
    }

    func test_noLaunchWhenNotAllowed_orNothingInstalled() {
        XCTAssertNil(SessionRouter.appToBringForward(ag, running: [], installed: Set(ag), launchIfNoneRunning: false))
        XCTAssertNil(SessionRouter.appToBringForward(ag, running: [], installed: [], launchIfNoneRunning: true))
    }
}

final class GeminiAppRoutingTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func antigravitySession(bundle: String?) -> Activity {
        var a = Activity(id: "antigravity:c1", source: .antigravity, title: "app", state: .thinking,
                         startedAt: t0, updatedAt: t0, cwd: "/Users/x/dev/app")
        a.locator = bundle.map { SessionLocator(headers: ["x-app-bundle": $0]) } ?? nil
        return a
    }

    // Antigravity agents also run inside the Gemini app (its `agy` helper reads ~/.gemini/config/hooks.json).
    func test_sessionInGeminiApp_bringsGeminiForward() {
        XCTAssertEqual(SessionRouter.target(for: antigravitySession(bundle: "com.google.GeminiMacOS")),
                       .activate(bundleIDs: ["com.google.GeminiMacOS"]))
    }

    func test_withoutLocator_geminiAppIsACandidate() {
        XCTAssertTrue(SessionRouter.antigravityApps.contains("com.google.GeminiMacOS"))
        // Running Gemini is chosen when it is the only one of the candidates running.
        XCTAssertEqual(SessionRouter.appToBringForward(SessionRouter.antigravityApps, running: ["com.google.GeminiMacOS"],
                                                       installed: Set(SessionRouter.antigravityApps), launchIfNoneRunning: true),
                       .init(bundleID: "com.google.GeminiMacOS", launch: false))
    }
}
