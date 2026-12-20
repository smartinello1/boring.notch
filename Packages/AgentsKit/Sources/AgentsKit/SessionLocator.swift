import Foundation

/// Where a session lives on this Mac, as reported by the hook command's headers.
public struct SessionLocator: Equatable, Sendable {
    /// `CLAUDE_CODE_ENTRYPOINT`: "cli", "claude-desktop", "claude-vscode"…
    public var entrypoint: String?
    /// `CLAUDE_CODE_HOST_SESSION_ID`: the Claude desktop session ("local_<uuid>").
    public var hostSessionID: String?
    /// Controlling terminal of the agent process, without "/dev/" ("ttys004").
    public var tty: String?
    /// Bundle id of the app hosting the session (`__CFBundleIdentifier`, else from `TERM_PROGRAM`).
    public var appBundleID: String?

    public init(entrypoint: String? = nil, hostSessionID: String? = nil, tty: String? = nil, appBundleID: String? = nil) {
        self.entrypoint = entrypoint
        self.hostSessionID = hostSessionID
        self.tty = tty
        self.appBundleID = appBundleID
    }

    /// Reads the `X-…` headers sent by `HookSnippets` (names lowercased). Nil when none carry a value.
    public init?(headers: [String: String]) {
        func value(_ name: String) -> String? {
            let v = headers[name]?.trimmingCharacters(in: .whitespaces) ?? ""
            return v.isEmpty ? nil : v
        }
        self.init(entrypoint: value("x-claude-entrypoint"),
                  hostSessionID: value("x-claude-host-session"),
                  tty: value("x-tty").flatMap(Self.normalizeTTY),
                  appBundleID: value("x-app-bundle") ?? value("x-term-program").flatMap(Self.bundleID(termProgram:)))
        if self == SessionLocator() { return nil }
    }

    /// "/dev/ttys004" → "ttys004"; "??" (no terminal) → nil.
    public static func normalizeTTY(_ raw: String) -> String? {
        var t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("/dev/") { t.removeFirst(5) }
        guard !t.isEmpty, t != "?", t != "??", t != "-" else { return nil }
        return t
    }

    static func bundleID(termProgram: String) -> String? {
        switch termProgram {
        case "ghostty": return "com.mitchellh.ghostty"
        case "Apple_Terminal": return "com.apple.Terminal"
        case "iTerm.app": return "com.googlecode.iterm2"
        case "WarpTerminal": return "dev.warp.Warp-Stable"
        case "vscode": return "com.microsoft.VSCode"
        default: return nil
        }
    }

    /// Fields of `newer` replace ours only where it has a value.
    func merged(with newer: SessionLocator?) -> SessionLocator {
        guard let newer else { return self }
        return SessionLocator(entrypoint: newer.entrypoint ?? entrypoint,
                              hostSessionID: newer.hostSessionID ?? hostSessionID,
                              tty: newer.tty ?? tty,
                              appBundleID: newer.appBundleID ?? appBundleID)
    }
}
