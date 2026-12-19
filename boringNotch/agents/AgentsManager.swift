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

    private var server: AgentHookServer?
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

        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        server?.stop()
        server = nil
        tickTimer?.invalidate()
        tickTimer = nil
        bannerTask?.cancel()
    }

    func restartServer() {
        let port = UInt16(clamping: Defaults[.agentsServerPort])
        server?.start(port: port)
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
            enqueue(store.apply(claude: event, gitHubRepo: repo, now: date))
        case "/antigravity":
            guard Defaults[.agentsAntigravityEnabled],
                  let event = try? AntigravityHookEvent.decode(request.body) else { return }
            enqueue(store.apply(antigravity: event, now: date))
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
