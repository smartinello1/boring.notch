import Foundation

/// The JSON Antigravity passes to a hook on stdin. Unknown fields are ignored.
public struct AntigravityHookEvent: Decodable, Equatable, Sendable {
    public struct ToolCall: Decodable, Equatable, Sendable {
        public struct Args: Decodable, Equatable, Sendable {
            public let path: String?
            public let file_path: String?
            public let command: String?
        }
        public let name: String
        public let args: Args?
    }

    public let conversationId: String
    public let cwd: String?
    public let hookEventName: String
    public let toolCall: ToolCall?
    public let terminationReason: String?
    public let error: String?

    public static func decode(_ data: Data) throws -> AntigravityHookEvent {
        try JSONDecoder().decode(AntigravityHookEvent.self, from: data)
    }
}
