import Foundation

/// What a click on a session should do.
public enum SessionTarget: Equatable, Sendable {
    case openURL(URL)
    /// Focus the tab/split whose terminal is `tty` (via AppleScript), else activate the app.
    case terminalTab(bundleID: String, tty: String)
    /// Open the project folder with that app (editors focus the window that has it open).
    case openFolder(bundleID: String, path: String)
    /// Open the folder with `bundleID` only if it is already running; otherwise activate the first running of `otherwise`.
    case openFolderIfRunning(bundleID: String, path: String, otherwise: [String])
    /// Bring forward the first of these apps that is running.
    case activate(bundleIDs: [String])
    case none
}

public enum SessionRouter {
    public static let claudeDesktop = "com.anthropic.claudefordesktop"
    public static let scriptableTerminals: Set<String> = ["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2"]
    public static let editors: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
                                              "com.google.antigravity-ide", "com.exafunction.windsurf"]
    /// Antigravity.app is the agent manager: it opens no documents or folders, it can only be activated.
    public static let antigravityAgentManager = "com.google.antigravity"
    public static let antigravityIDE = "com.google.antigravity-ide"
    /// Apps that can host an Antigravity agent session; the Gemini app runs them through its `agy` helper.
    public static let geminiApp = "com.google.GeminiMacOS"
    public static let antigravityApps = ["com.google.antigravity", "com.google.antigravity-ide", geminiApp]
    public static let claudeFallbackApps = [claudeDesktop, "com.mitchellh.ghostty", "com.googlecode.iterm2",
                                            "com.apple.Terminal", "dev.warp.Warp-Stable", "com.microsoft.VSCode"]

    static let hostSessionPattern = #/^local_[A-Za-z0-9-]{1,64}$/#
    static let ttyPattern = #/^[A-Za-z0-9]{1,32}$/#

    public struct AppChoice: Equatable, Sendable {
        public let bundleID: String
        /// True when the app is not running and must be launched.
        public let launch: Bool
        public init(bundleID: String, launch: Bool) { self.bundleID = bundleID; self.launch = launch }
    }

    /// The first running candidate; if none runs and launching is allowed, the first installed one.
    public static func appToBringForward(_ candidates: [String], running: Set<String>, installed: Set<String>,
                                         launchIfNoneRunning: Bool) -> AppChoice? {
        if let id = candidates.first(where: running.contains) { return AppChoice(bundleID: id, launch: false) }
        guard launchIfNoneRunning, let id = candidates.first(where: installed.contains) else { return nil }
        return AppChoice(bundleID: id, launch: true)
    }

    public static func target(for a: Activity) -> SessionTarget {
        switch a.source {
        case .githubActions:
            return a.url.map(SessionTarget.openURL) ?? .none
        case .claudeCode:
            return claudeTarget(a)
        case .codex:
            return codexTarget(a)
        case .antigravity:
            if let bundle = a.locator?.appBundleID {
                if editors.contains(bundle), let cwd = a.cwd { return .openFolder(bundleID: bundle, path: cwd) }
                return .activate(bundleIDs: [bundle])
            }
            if let cwd = a.cwd { return .openFolderIfRunning(bundleID: antigravityIDE, path: cwd, otherwise: antigravityApps) }
            return .activate(bundleIDs: antigravityApps)
        }
    }

    public static let codexDesktop = "com.openai.codex"
    public static let codexFallbackApps = [codexDesktop, "com.mitchellh.ghostty", "com.googlecode.iterm2",
                                           "com.apple.Terminal", "dev.warp.Warp-Stable", "com.microsoft.VSCode"]

    /// Codex has no documented deep link to a thread: terminal tab by tty, editor window, or the app.
    static func codexTarget(_ a: Activity) -> SessionTarget {
        guard let bundle = a.locator?.appBundleID else { return .activate(bundleIDs: codexFallbackApps) }
        if scriptableTerminals.contains(bundle), let tty = a.locator?.tty { return .terminalTab(bundleID: bundle, tty: tty) }
        if editors.contains(bundle), let cwd = a.cwd { return .openFolder(bundleID: bundle, path: cwd) }
        return .activate(bundleIDs: [bundle])
    }

    static func claudeTarget(_ a: Activity) -> SessionTarget {
        let l = a.locator
        if let id = l?.hostSessionID, id.wholeMatch(of: hostSessionPattern) != nil,
           let url = URL(string: "claude://code/continue?session=\(id)") {
            return .openURL(url)
        }
        guard let bundle = l?.appBundleID else { return .activate(bundleIDs: claudeFallbackApps) }
        if scriptableTerminals.contains(bundle), let tty = l?.tty { return .terminalTab(bundleID: bundle, tty: tty) }
        if editors.contains(bundle), let cwd = a.cwd { return .openFolder(bundleID: bundle, path: cwd) }
        return .activate(bundleIDs: [bundle])
    }

    /// Script that focuses the terminal on `tty` and returns true, or false when no terminal has it.
    public static func appleScript(bundleID: String, tty: String) -> String? {
        guard tty.wholeMatch(of: ttyPattern) != nil else { return nil }
        let match = #"(tty of t is "/dev/\#(tty)" or tty of t is "\#(tty)")"#
        switch bundleID {
        case "com.mitchellh.ghostty":
            return """
            tell application id "com.mitchellh.ghostty"
                repeat with t in terminals
                    if \(match) then
                        focus t
                        activate
                        return true
                    end if
                end repeat
            end tell
            return false
            """
        case "com.apple.Terminal":
            return """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if \(match) then
                            set selected tab of w to t
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end tell
            return false
            """
        case "com.googlecode.iterm2":
            return """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with k in tabs of w
                        repeat with t in sessions of k
                            if \(match) then
                                select w
                                select k
                                select t
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return false
            """
        default:
            return nil
        }
    }
}
