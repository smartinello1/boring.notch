//
//  AgentsDefaults.swift
//  boringNotch
//

import Defaults
import Foundation

extension Defaults.Keys {
    static let agentsServerPort = Key<Int>("agentsServerPort", default: 47474)
    static let agentsClaudeEnabled = Key<Bool>("agentsClaudeEnabled", default: true)
    static let agentsAntigravityEnabled = Key<Bool>("agentsAntigravityEnabled", default: true)
    static let agentsCodexEnabled = Key<Bool>("agentsCodexEnabled", default: true)
    static let agentsGitHubEnabled = Key<Bool>("agentsGitHubEnabled", default: true)
    static let agentsFollowedRepos = Key<[String]>("agentsFollowedRepos", default: [])
    static let agentsBannerDuration = Key<Double>("agentsBannerDuration", default: 3.0)
    static let agentsMaxClosedIcons = Key<Int>("agentsMaxClosedIcons", default: 3)
    static let agentsGitHubClientID = Key<String>("agentsGitHubClientID", default: "")
    /// Last known GitHub login, so a launch without network keeps polling once it is back.
    static let agentsGitHubLogin = Key<String>("agentsGitHubLogin", default: "")
}
