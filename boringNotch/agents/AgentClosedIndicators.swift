//
//  AgentClosedIndicators.swift
//  boringNotch
//
//  The right wing of the closed notch: one icon per active agent/run, "+N", attention dot.
//

import AgentsKit
import Defaults
import SwiftUI

struct AgentClosedIndicators: View {
    let items: [Activity]
    let overflow: Int
    let dot: AttentionDot
    let height: CGFloat

    static let spacing: CGFloat = 4
    static let dotSize: CGFloat = 6
    static let overflowWidth: CGFloat = 18

    /// Width the indicators need, so the notch can widen both wings symmetrically.
    static func width(count: Int, overflow: Int, dot: AttentionDot, height: CGFloat) -> CGFloat {
        let icon = iconSize(height)
        var parts: [CGFloat] = Array(repeating: icon, count: count)
        if overflow > 0 { parts.append(overflowWidth) }
        if dot != .none { parts.append(dotSize) }
        guard !parts.isEmpty else { return 0 }
        return parts.reduce(0, +) + spacing * CGFloat(parts.count - 1)
    }

    static func iconSize(_ height: CGFloat) -> CGFloat {
        max(10, min(16, height - 14))
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(items) { item in
                ActivityIcon(activity: item, size: Self.iconSize(height))
                    .contentShape(Rectangle())
                    .onTapGesture { SessionOpener.open(item) }
                    .transition(.scale.combined(with: .opacity))
            }
            if overflow > 0 {
                Text("+\(overflow)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.gray)
                    .frame(width: Self.overflowWidth)
            }
            if dot != .none {
                Circle()
                    .fill(dot == .red ? Color.red : Color.orange)
                    .frame(width: Self.dotSize, height: Self.dotSize)
            }
        }
        .animation(.smooth, value: items.map(\.id))
        .frame(height: height)
    }
}
