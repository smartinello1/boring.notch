import Foundation

/// The JSON Claude Code passes to a hook on stdin. Unknown fields are ignored.
public struct ClaudeHookEvent: Decodable, Equatable, Sendable {
    public struct ToolInput: Decodable, Equatable, Sendable {
        public let file_path: String?
        public let notebook_path: String?
        public let command: String?
    }

    public let session_id: String
    public let cwd: String?
    public let hook_event_name: String
    public let tool_name: String?
    public let tool_input: ToolInput?
    public let message: String?

    public static func decode(_ data: Data) throws -> ClaudeHookEvent {
        try JSONDecoder().decode(ClaudeHookEvent.self, from: data)
    }
}
