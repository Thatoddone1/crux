//
//  LocationFreshnessBadge.swift
//  Crux
//

import SwiftUI

/// small ui element to say how old an avatar location is in the map
struct LocationFreshnessBadge: View {
    let updatedAt: Date

    var body: some View {
        TimelineView(.periodic(from: updatedAt, by: 1)) { context in
            Text(Self.label(from: updatedAt, to: context.date))
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.green, in: .capsule)
                .overlay(Capsule().stroke(.background, lineWidth: 1.5))
        }
    }

    private static func label(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h"
    }
}

#if DEBUG
#Preview(traits: .sizeThatFitsLayout) {
    LocationFreshnessBadge(updatedAt: Date().addingTimeInterval(-38))
        .padding()
}
#endif
