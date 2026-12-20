//
//  SessionOpener.swift
//  boringNotch
//
//  Brings the user to the exact place a session lives: the Claude desktop session,
//  the terminal tab (by tty, via AppleScript), or the editor window of the project.
//

import AgentsKit
import AppKit

@MainActor
enum SessionOpener {
    static func open(_ activity: Activity) {
        perform(SessionRouter.target(for: activity))
    }

    static func perform(_ target: SessionTarget) {
        switch target {
        case .openURL(let url):
            NSWorkspace.shared.open(url)
        case let .terminalTab(bundleID, tty):
            focusTerminal(bundleID: bundleID, tty: tty)
        case let .openFolder(bundleID, path):
            openFolder(path, with: bundleID)
        case let .openFolderIfRunning(bundleID, path, otherwise):
            if isRunning(bundleID) {
                openFolder(path, with: bundleID)
            } else {
                bringForward(otherwise, launchIfNoneRunning: true)
            }
        case .activate(let bundleIDs):
            // A single, known host app may be launched; a list of guesses only activates what runs.
            bringForward(bundleIDs, launchIfNoneRunning: bundleIDs.count == 1)
        case .none:
            break
        }
    }

    // MARK: Terminal

    private static let scriptQueue = DispatchQueue(label: "boringNotch.agents.sessionOpener")

    private static func focusTerminal(bundleID: String, tty: String) {
        guard isRunning(bundleID), let source = SessionRouter.appleScript(bundleID: bundleID, tty: tty) else {
            return activateFirst([bundleID])
        }
        // AppleScript blocks (and may show the Automation prompt): keep it off the main thread.
        scriptQueue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let found = result?.booleanValue ?? false
            if let error { NSLog("[agents] focus terminal failed: \(error)") }
            if !found {
                DispatchQueue.main.async { activateFirst([bundleID]) }
            }
        }
    }

    // MARK: Apps

    private static func openFolder(_ path: String, with bundleID: String) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return activateFirst([bundleID])
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: config) { _, error in
            if let error {
                NSLog("[agents] open folder failed: \(error.localizedDescription)")
                DispatchQueue.main.async { activateFirst([bundleID]) }
            }
        }
    }

    /// Bring forward the first of these apps that is running (or launch one, when allowed).
    /// Uses NSWorkspace, which works from a background accessory app where
    /// NSRunningApplication.activate() is often ignored.
    private static func bringForward(_ bundleIDs: [String], launchIfNoneRunning: Bool = false) {
        let running = Set(bundleIDs.filter(isRunning))
        let installed = Set(bundleIDs.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
        guard let choice = SessionRouter.appToBringForward(bundleIDs, running: running, installed: installed,
                                                           launchIfNoneRunning: launchIfNoneRunning),
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: choice.bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
            if let error { NSLog("[agents] bring \(choice.bundleID) forward failed: \(error.localizedDescription)") }
        }
    }

    private static func activateFirst(_ bundleIDs: [String]) {
        bringForward(bundleIDs)
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

}
