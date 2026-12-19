//
//  GitHubPoller.swift
//  boringNotch
//

import AgentsKit
import Foundation

@MainActor
final class GitHubPoller {
    static let activeInterval: TimeInterval = 15
    static let idleInterval: TimeInterval = 60

    private let auth: GitHubAuth
    private let client = GitHubClient()
    private let onRuns: (String, [WorkflowRun]) -> Void
    private let onRepoError: (String, String?) -> Void
    private var reposProvider: () -> Set<String> = { [] }
    private var hasActiveRun: () -> Bool = { false }
    private var loop: Task<Void, Never>?
    private var etags: [String: String] = [:]
    private var lastRuns: [String: [WorkflowRun]] = [:]

    init(auth: GitHubAuth, onRuns: @escaping (String, [WorkflowRun]) -> Void,
         onRepoError: @escaping (String, String?) -> Void) {
        self.auth = auth
        self.onRuns = onRuns
        self.onRepoError = onRepoError
    }

    func start(reposProvider: @escaping () -> Set<String>, hasActiveRun: @escaping () -> Bool) {
        self.reposProvider = reposProvider
        self.hasActiveRun = hasActiveRun
        restartLoop()
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func pollNow() {
        restartLoop()
    }

    private func restartLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce()
                let interval = self.hasActiveRun() ? Self.activeInterval : Self.idleInterval
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func pollOnce() async {
        if auth.login == nil { await auth.retryLoginIfNeeded() }
        guard let login = auth.login else { return }
        for repo in reposProvider().sorted() {
            guard !Task.isCancelled else { return }
            await poll(repo: repo, login: login, retryOnUnauthorized: true)
        }
    }

    private func poll(repo: String, login: String, retryOnUnauthorized: Bool) async {
        guard let token = await auth.validAccessToken() else { return }
        do {
            switch try await client.runs(repo: repo, actor: login, token: token, etag: etags[repo]) {
            case .notModified:
                if let cached = lastRuns[repo] { onRuns(repo, cached) }
            case .runs(let runs, let etag):
                etags[repo] = etag
                lastRuns[repo] = runs
                onRuns(repo, runs)
            }
            onRepoError(repo, nil)
        } catch GitHubError.unauthorized {
            if retryOnUnauthorized, await auth.refresh() {
                await poll(repo: repo, login: login, retryOnUnauthorized: false)
            }
        } catch is CancellationError {
            return
        } catch GitHubError.network(_) where Task.isCancelled {
            return
        } catch GitHubError.notAccessible {
            onRepoError(repo, "Repo non accessibile: installa la GitHub App su questo account")
        } catch {
            onRepoError(repo, "GitHub non raggiungibile")
        }
    }
}
