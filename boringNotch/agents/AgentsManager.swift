//
//  AgentsManager.swift
//  boringNotch
//
//  Owns the activity store and feeds it from the hook server (and, later, GitHub).
//

import AgentsKit
import Defaults
import Foundation

@MainActor
final class AgentsManager: ObservableObject {
    static let shared = AgentsManager()

    @Published private(set) var store = ActivityStore()
    @Published private(set) var serverStatus: AgentHookServer.Status = .stopped
    @Published private(set) var currentBanner: Banner?
    /// Drives time-based views (elapsed times, the 10 s window of completed runs).
    @Published private(set) var now = Date()

    let githubAuth = GitHubAuth()
    private var server: AgentHookServer?
    private var poller: GitHubPoller?
    private var tickTimer: Timer?
    private var bannerQueue: [Banner] = []
    private var bannerTask: Task<Void, Never>?

    private init() {}

    func start() {
        let server = AgentHookServer { [weak self] request in
            Task { @MainActor in self?.handle(request) }
        }
        server.onStatusChange = { [weak self] status in
            Task { @MainActor in self?.serverStatus = status }
        }
        self.server = server
        restartServer()

        let poller = GitHubPoller(
            auth: githubAuth,
            onRuns: { [weak self] repo, runs in self?.applyRuns(runs, repo: repo) },
            onRepoError: { [weak self] repo, message in self?.setRepoError(repo, message: message) })
        self.poller = poller
        poller.start(reposProvider: { [weak self] in self?.watchedRepos() ?? [] },
                     hasActiveRun: { [weak self] in self?.hasActiveRun ?? false })

        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        server?.stop()
        server = nil
        poller?.stop()
        poller = nil
        tickTimer?.invalidate()
        tickTimer = nil
        bannerTask?.cancel()
    }

    func restartServer() {
        let port = UInt16(clamping: Defaults[.agentsServerPort])
        server?.start(port: port)
    }

    // MARK: GitHub repos

    /// Repos polled right now: the followed ones plus those auto-followed from Claude sessions.
    func watchedRepos() -> Set<String> {
        guard Defaults[.agentsGitHubEnabled] else { return [] }
        return Set(Defaults[.agentsFollowedRepos]).union(store.autoFollowedRepos(now: Date()))
    }

    var hasActiveRun: Bool {
        store.activities.values.contains { $0.source == .githubActions && ($0.state == .queued || $0.state == .running) }
    }

    func follow(_ repo: String) {
        let repo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty, !Defaults[.agentsFollowedRepos].contains(repo) else { return }
        Defaults[.agentsFollowedRepos].append(repo)
        poller?.pollNow()
    }

    func unfollow(_ repo: String) {
        Defaults[.agentsFollowedRepos].removeAll { $0 == repo }
        store.retainRuns(forRepos: watchedRepos())
    }

    func pollGitHubNow() {
        poller?.pollNow()
    }

    func markAllSeen() {
        store.markAllSeen()
    }

    // MARK: Events

    private func handle(_ request: HTTPRequest) {
        let date = Date()
        switch request.path {
        case "/claude":
            guard Defaults[.agentsClaudeEnabled],
                  let event = try? ClaudeHookEvent.decode(request.body) else { return }
            let repo = request.headers["x-git-remote"].flatMap(gitHubRepo(fromRemote:))
            enqueue(store.apply(claude: event, gitHubRepo: repo,
                                locator: SessionLocator(headers: request.headers), now: date))
        case "/antigravity":
            guard Defaults[.agentsAntigravityEnabled],
                  let event = try? AntigravityHookEvent.decode(request.body) else { return }
            enqueue(store.apply(antigravity: event, locator: SessionLocator(headers: request.headers), now: date))
        case "/codex":
            guard Defaults[.agentsCodexEnabled],
                  let event = try? CodexHookEvent.decode(request.body) else { return }
            let repo = request.headers["x-git-remote"].flatMap(gitHubRepo(fromRemote:))
            enqueue(store.apply(codex: event, gitHubRepo: repo,
                                locator: SessionLocator(headers: request.headers), now: date))
        default:
            break
        }
    }

    func applyRuns(_ runs: [WorkflowRun], repo: String) {
        enqueue(store.apply(runs: runs, repo: repo, now: Date()))
    }

    func setRepoError(_ repo: String, message: String?) {
        store.setRepoError(repo, message: message)
    }

    private func tick() {
        now = Date()
        store.tick(now: now)
        let watched = githubAuth.login == nil ? [] : watchedRepos()
        store.retainRuns(forRepos: watched)
    }

    // MARK: Banner queue

    private func enqueue(_ banners: [Banner]) {
        guard !banners.isEmpty else { return }
        bannerQueue.append(contentsOf: banners)
        if bannerTask == nil { showNextBanner() }
    }

    private func showNextBanner() {
        guard !bannerQueue.isEmpty else {
            currentBanner = nil
            bannerTask = nil
            return
        }
        currentBanner = bannerQueue.removeFirst()
        let duration = Defaults[.agentsBannerDuration]
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.showNextBanner()
        }
    }
}
