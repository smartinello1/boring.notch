//
//  ActivityIcon.swift
//  boringNotch
//

import AgentsKit
import SwiftUI

extension ActivityState {
    /// Italian label shown in the banner and the Agenti tab.
    var label: String {
        switch self {
        case .thinking: return "pensa"
        case .writingCode: return "scrive codice"
        case .runningCommand: return "esegue un comando"
        case .reading: return "legge il codice"
        case .searchingWeb: return "cerca sul web"
        case .subagent: return "subagente"
        case .waiting: return "ti aspetta"
        case .finished: return "ha finito"
        case .failed: return "errore"
        case .stale: return "inattiva"
        case .queued: return "in coda"
        case .running: return "in corso"
        case .succeeded: return "riuscita"
        case .cancelled: return "annullata"
        }
    }
}

extension Activity {
    var symbolName: String {
        switch state {
        case .thinking: return "sparkle"
        case .writingCode: return "pencil"
        case .runningCommand: return "terminal"
        case .reading: return "magnifyingglass"
        case .searchingWeb: return "globe"
        case .subagent: return "person.2"
        case .waiting: return "hand.raised.fill"
        case .finished: return "checkmark"
        case .failed: return source == .githubActions ? "xmark.circle.fill" : "exclamationmark.triangle.fill"
        case .stale: return "moon.zzz"
        case .queued: return "clock"
        case .running: return "arrow.triangle.2.circlepath"
        case .succeeded: return "checkmark.circle.fill"
        case .cancelled: return "minus.circle"
        }
    }

    var tint: Color {
        switch state {
        case .waiting: return .orange
        case .failed: return .red
        case .succeeded: return .green
        case .stale, .cancelled: return .gray
        default:
            switch source {
            case .claudeCode: return Color(red: 0.85, green: 0.47, blue: 0.34)
            case .antigravity: return .cyan
            case .codex: return Color(red: 0.62, green: 0.58, blue: 1.0)
            case .githubActions: return .white
            }
        }
    }
}

struct ActivityIcon: View {
    let activity: Activity
    var size: CGFloat = 14
    @State private var spin = false

    var body: some View {
        Image(systemName: activity.symbolName)
            .font(.system(size: size * 0.8, weight: .semibold))
            .foregroundStyle(activity.tint)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(activity.state == .running && spin ? 360 : 0))
            .animation(activity.state == .running
                       ? .linear(duration: 1.2).repeatForever(autoreverses: false) : .default,
                       value: spin)
            .symbolEffect(.pulse, options: .repeating, isActive: Self.pulses.contains(activity.state))
            .onAppear { spin = true }
            .help("\(activity.title) · \(activity.state.label)")
    }

    private static let pulses: Set<ActivityState> = [.thinking, .writingCode, .runningCommand, .reading, .searchingWeb, .subagent, .waiting, .queued]
}
