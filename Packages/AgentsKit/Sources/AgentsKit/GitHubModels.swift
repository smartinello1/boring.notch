import Foundation

public struct WorkflowRun: Decodable, Equatable, Sendable {
    public let id: Int
    public let name: String?
    public let head_branch: String?
    public let status: String
    public let conclusion: String?
    public let html_url: URL
    public let run_started_at: Date?
    public let created_at: Date
    public let updated_at: Date?

    public static func decodeRuns(_ data: Data) throws -> [WorkflowRun] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WorkflowRunsResponse.self, from: data).workflow_runs
    }
}

public struct WorkflowRunsResponse: Decodable, Sendable {
    public let workflow_runs: [WorkflowRun]
}
