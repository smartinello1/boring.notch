//
//  GitHubAuth.swift
//  boringNotch
//
//  "Accedi con GitHub" via the OAuth device flow of a GitHub App, plus a personal-token fallback.
//

import AgentsKit
import AppKit
import Defaults
import Foundation

@MainActor
final class GitHubAuth: ObservableObject {
    enum State: Equatable {
        case signedOut
        case awaitingUser(userCode: String, verificationURL: URL)
        case signedIn(login: String)
        case error(String)
    }

    @Published private(set) var state: State = .signedOut

    private let client = GitHubClient()
    private var tokens: GitHubTokens?
    private var signInTask: Task<Void, Never>?
    private var refreshTask: Task<Bool, Never>?
    private static let account = "tokens"

    var login: String? {
        if case let .signedIn(login) = state { return login }
        return nil
    }

    init() {
        if let data = Keychain.load(account: Self.account),
           let saved = try? JSONDecoder().decode(GitHubTokens.self, from: data) {
            tokens = saved
            let cached = Defaults[.agentsGitHubLogin]
            if !cached.isEmpty { state = .signedIn(login: cached) }
            Task { await self.refreshLogin() }
        }
    }

    func signIn() {
        let clientID = Defaults[.agentsGitHubClientID].trimmingCharacters(in: .whitespaces)
        guard !clientID.isEmpty else {
            state = .error("Client ID mancante: configuralo nelle impostazioni")
            return
        }
        signInTask?.cancel()
        signInTask = Task {
            await self.runDeviceFlow(clientID: clientID)
            self.signInTask = nil
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        if let login = Self.cachedLogin, tokens != nil {
            state = .signedIn(login: login)
        } else {
            state = .signedOut
        }
    }

    private static var cachedLogin: String? {
        let login = Defaults[.agentsGitHubLogin]
        return login.isEmpty ? nil : login
    }

    var hasTokens: Bool { tokens != nil }

    /// Re-checks the login when tokens exist but the last check failed (e.g. no network at launch).
    func retryLoginIfNeeded() async {
        guard tokens != nil, login == nil, signInTask == nil else { return }
        await refreshLogin()
    }

    func signOut() {
        signInTask?.cancel()
        tokens = nil
        refreshTask?.cancel()
        refreshTask = nil
        Keychain.delete(account: Self.account)
        Defaults[.agentsGitHubLogin] = ""
        state = .signedOut
    }

    func usePersonalToken(_ token: String) async {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        await store(GitHubTokens(accessToken: token, refreshToken: nil, accessExpiresAt: nil, refreshExpiresAt: nil))
    }

    /// A usable access token, refreshing it first when it is about to expire.
    func validAccessToken() async -> String? {
        guard let tokens else { return nil }
        if let expiry = tokens.accessExpiresAt, expiry.timeIntervalSinceNow < 60 {
            return await refresh() ? self.tokens?.accessToken : nil
        }
        return tokens.accessToken
    }

    /// Called after a 401 or before expiry. Returns true when a new token is available.
    /// Only an explicit rejection from GitHub signs out; network errors keep the tokens.
    /// Concurrent callers share one in-flight refresh (refresh tokens are single use).
    func refresh() async -> Bool {
        if let refreshTask { return await refreshTask.value }
        let clientID = Defaults[.agentsGitHubClientID]
        guard let refreshToken = tokens?.refreshToken, !clientID.isEmpty else {
            // A personal token cannot be refreshed: a 401 means it is no longer valid.
            signOut()
            return false
        }
        let client = self.client
        let task = Task { () -> Bool in
            let result: Result<TokenPollResult, Error>
            do {
                result = .success(try await client.refresh(clientID: clientID, refreshToken: refreshToken))
            } catch {
                result = .failure(error)
            }
            switch RefreshDecision(result) {
            case .useNew(let new):
                self.tokens = new
                self.save(new)
                return true
            case .signOut:
                self.signOut()
                return false
            case .keepAndRetryLater:
                return false
            }
        }
        refreshTask = task
        let ok = await task.value
        refreshTask = nil
        return ok
    }

    // MARK: Private

    private func runDeviceFlow(clientID: String) async {
        do {
            let code = try await client.requestDeviceCode(clientID: clientID)
            state = .awaitingUser(userCode: code.user_code, verificationURL: code.verification_uri)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.user_code, forType: .string)
            NSWorkspace.shared.open(code.verification_uri)

            var interval = code.interval
            let deadline = Date().addingTimeInterval(TimeInterval(code.expires_in))
            while Date() < deadline {
                try await Task.sleep(for: .seconds(interval))
                switch try await client.pollToken(clientID: clientID, deviceCode: code.device_code) {
                case .success(let new):
                    await store(new)
                    return
                case .pending:
                    continue
                case .slowDown(let newInterval):
                    interval = newInterval ?? interval + 5
                case .expired:
                    state = .error("Codice scaduto, riprova")
                    return
                case .denied:
                    state = .error("Accesso negato su GitHub")
                    return
                case .failure(let message):
                    state = .error(message)
                    return
                }
            }
            state = .error("Codice scaduto, riprova")
        } catch is CancellationError {
            return
        } catch {
            state = .error("Accesso non riuscito: \(error)")
        }
    }

    private func store(_ new: GitHubTokens) async {
        tokens = new
        save(new)
        await refreshLogin()
    }

    private func save(_ tokens: GitHubTokens) {
        if let data = try? JSONEncoder().encode(tokens) {
            try? Keychain.save(data, account: Self.account)
        }
    }

    private func refreshLogin() async {
        guard let token = await validAccessToken() else { return }
        do {
            setSignedIn(try await client.login(token: token))
        } catch GitHubError.unauthorized {
            if await refresh(), let token = tokens?.accessToken, let login = try? await client.login(token: token) {
                setSignedIn(login)
            }
        } catch {
            // Keep a cached login so polling resumes by itself when the network is back.
            if Self.cachedLogin == nil { state = .error("GitHub non raggiungibile") }
        }
    }

    private func setSignedIn(_ login: String) {
        Defaults[.agentsGitHubLogin] = login
        state = .signedIn(login: login)
    }
}
