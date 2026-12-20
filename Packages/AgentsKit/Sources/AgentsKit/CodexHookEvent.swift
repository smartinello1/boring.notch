import Foundation

/// The JSON Codex passes to a hook on stdin. Decoded leniently: a field of an unexpected
/// type is treated as missing, so one odd payload never drops the event.
public struct CodexHookEvent: Equatable, Sendable {
    public let session_id: String
    public let cwd: String?
    public let hook_event_name: String
    public let tool_name: String?
    /// Shell command (string, or argv array joined with spaces).
    public let command: String?
    /// `tool_input.description` (set on PermissionRequest).
    public let toolDescription: String?
    /// File named by `tool_input.file_path`/`path`, or by an apply_patch header.
    public let filePath: String?

    struct Invalid: Error {}

    public static func decode(_ data: Data) throws -> CodexHookEvent {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let session = obj["session_id"] as? String,
              let name = obj["hook_event_name"] as? String else { throw Invalid() }
        let input = obj["tool_input"] as? [String: Any] ?? [:]
        let rawCommand: String? = {
            if let s = input["command"] as? String { return s }
            if let argv = input["command"] as? [String] { return Self.shellText(argv) }
            return nil
        }()
        let patchText = (input["input"] as? String) ?? (input["patch"] as? String) ?? rawCommand
        let path = (input["file_path"] as? String) ?? (input["path"] as? String)
            ?? patchText.flatMap(Self.patchFile)
        return CodexHookEvent(
            session_id: session,
            cwd: obj["cwd"] as? String,
            hook_event_name: name,
            tool_name: obj["tool_name"] as? String,
            command: rawCommand,
            toolDescription: input["description"] as? String,
            filePath: path)
    }

    /// `["bash", "-lc", "npm test"]` → `npm test`; other argv are joined with spaces.
    static func shellText(_ argv: [String]) -> String {
        if argv.count == 3, ["bash", "zsh", "sh"].contains((argv[0] as NSString).lastPathComponent),
           argv[1].hasPrefix("-") && argv[1].contains("c") {
            return argv[2]
        }
        return argv.joined(separator: " ")
    }

    /// First file named in an apply_patch body (`*** Update File: x`, `*** Add File: x`).
    static func patchFile(_ text: String) -> String? {
        for marker in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] {
            if let r = text.range(of: marker) {
                let rest = text[r.upperBound...]
                let line = rest.split(whereSeparator: \.isNewline).first.map(String.init) ?? String(rest)
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }
}
