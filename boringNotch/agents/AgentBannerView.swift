//
//  AgentBannerView.swift
//  boringNotch
//
//  Temporary line under the closed notch when an agent or run changes state.
//

import AgentsKit
import SwiftUI

struct AgentBannerView: View {
    let banner: Banner

    private var activity: Activity {
        Activity(id: banner.activityID, source: banner.source, title: banner.title, state: banner.state,
                 startedAt: .now, updatedAt: .now)
    }

    var body: some View {
        HStack(spacing: 6) {
            ActivityIcon(activity: activity, size: 12)
            Text("\(banner.title) · \(banner.state.label)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}
