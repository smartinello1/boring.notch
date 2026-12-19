import Foundation

public struct DeviceCode: Decodable, Equatable, Sendable {
    public let device_code: String
    public let user_code: String
    public let verification_uri: URL
    public let expires_in: Int
    public let interval: Int
}

public struct GitHubTokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var accessExpiresAt: Date?
    public var refreshExpiresAt: Date?

    public init(accessToken: String, refreshToken: String?, accessExpiresAt: Date?, refreshExpiresAt: Date?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessExpiresAt = accessExpiresAt
        self.refreshExpiresAt = refreshExpiresAt
    }
}

public enum TokenPollResult: Equatable, Sendable {
    case success(GitHubTokens)
    case pending
    /// `nil` means GitHub gave no interval: the caller adds 5 seconds to its current one.
    case slowDown(newInterval: Int?)
    case expired
    case denied
    case failure(String)
}

private struct TokenResponse: Decodable {
    let access_token: String?
    let expires_in: Int?
    let refresh_token: String?
    let refresh_token_expires_in: Int?
    let error: String?
    let error_description: String?
    let interval: Int?
}

/// Parses GitHub's response to a device-flow or refresh-token request.
public func parseTokenResponse(_ data: Data, now: Date) -> TokenPollResult {
    guard let r = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
        return .failure("Risposta non valida da GitHub")
    }
    if let token = r.access_token {
        return .success(GitHubTokens(
            accessToken: token,
            refreshToken: r.refresh_token,
            accessExpiresAt: r.expires_in.map { now.addingTimeInterval(TimeInterval($0)) },
            refreshExpiresAt: r.refresh_token_expires_in.map { now.addingTimeInterval(TimeInterval($0)) }))
    }
    switch r.error {
    case "authorization_pending": return .pending
    case "slow_down": return .slowDown(newInterval: r.interval)
    case "expired_token": return .expired
    case "access_denied": return .denied
    default: return .failure(r.error_description ?? r.error ?? "Risposta non valida da GitHub")
    }
}
