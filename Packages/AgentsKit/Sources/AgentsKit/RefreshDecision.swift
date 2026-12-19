import Foundation

/// What to do with the stored tokens after a refresh attempt.
public enum RefreshDecision: Equatable, Sendable {
    case useNew(GitHubTokens)
    /// GitHub explicitly rejected the refresh token.
    case signOut
    /// Network trouble, cancellation or an unexpected answer: keep the tokens and try again later.
    case keepAndRetryLater

    public init(_ result: Result<TokenPollResult, Error>) {
        switch result {
        case .success(.success(let tokens)): self = .useNew(tokens)
        case .success(.failure), .success(.expired), .success(.denied): self = .signOut
        case .success(.pending), .success(.slowDown), .failure: self = .keepAndRetryLater
        }
    }
}

/// Requests a browser page could send (no JSON content type, or any Origin) are refused,
/// so web pages cannot inject fake sessions through the local server.
public enum HookRequestPolicy {
    public static func allows(_ request: HTTPRequest) -> Bool {
        guard request.method == "POST" else { return true }
        if request.headers["origin"] != nil { return false }
        let type = request.headers["content-type"]?.lowercased() ?? ""
        return type.hasPrefix("application/json")
    }
}
