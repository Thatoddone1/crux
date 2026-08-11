//
//  Chip.swift
//  Crux
//
//  Created by Joshua Kellman on 8/5/26.
//

import SwiftUI


struct Chip: View {
    let icon: String
    let label: String
    let color: Color
    /// dropped when a row has more chips than fit
    var showsLabel = true
    var isInteractive = false //glass control
    var isSelected = false
    var action: (() -> Void)? //action on tap

    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }
        }
        .fixedSize()
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var content: some View {
        if isInteractive {
            HStack(spacing: 5) {
                Image(systemName: icon).imageScale(.medium)
                if showsLabel { Text(label) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, showsLabel ? 12 : 8)
            .padding(.vertical, 6)
            .glassEffect(isSelected ? .regular.tint(color).interactive() : .regular.interactive(), in: .capsule)
        } else {
            HStack(spacing: 3) {
                Image(systemName: icon).imageScale(.small)
                if showsLabel { Text(label) }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, showsLabel ? 7 : 5)
            .padding(.vertical, 3)
            .background(color.opacity(0.2))
            .background(.thinMaterial)
            .clipShape(.capsule)
        }
    }

    func showingLabel(_ shows: Bool) -> Chip {
        Chip(icon: icon, label: label, color: color, showsLabel: shows,
             isInteractive: isInteractive, isSelected: isSelected, action: action)
    }

    enum Presets {
        static let muted = Chip(icon: "bell.slash.fill", label: "Muted", color: .secondary)
        static let lowPriority = Chip(icon: "arrow.down.circle.fill", label: "Low", color: .gray)
        static let group = Chip(icon: "person.2.fill", label: "Group", color: .purple)
        static let direct = Chip(icon: "person.fill", label: "Direct", color: .blue)
        static let favorite = Chip(icon: "star.fill", label: "Favorite", color: .yellow)
        /// Unread messages that mention you.
        static let mentioned = Chip(icon: "at", label: "Mentioned", color: .red)
        static let urgent = Chip(icon: "flame.fill", label: "Urgent", color: .orange)
        static let mentionsOnly = Chip(icon: "bell.badge.fill", label: "Mentions Only", color: .orange)
        static let allMessages = Chip(icon: "bell.fill", label: "All Messages", color: .teal)

        static func notification(_ label: RoomModel.NotificationLabel) -> Chip {
            switch label {
            case .muted: muted
            case .mentionsOnly: mentionsOnly
            case .allMessages: allMessages
            }
        }
    }

}


struct RoomChips: View {
    var isMentioned = false
    var isFavorite = false
    var isDirect = false
    var isLowPriority = false
    /// room notificaiton settings
    var notification: RoomModel.NotificationLabel?
    var isUrgent = false

    var body: some View {
        //default to smaller view if it doesnt fit
        ViewThatFits(in: .horizontal) {
            row(showsLabels: true)
            row(showsLabels: false)
        }
    }

    private func row(showsLabels: Bool) -> some View {
        HStack(spacing: 5) {
            (isDirect ? Chip.Presets.direct : Chip.Presets.group).showingLabel(showsLabels)
            if isMentioned { Chip.Presets.mentioned.showingLabel(showsLabels) }
            if isFavorite { Chip.Presets.favorite.showingLabel(showsLabels) }
            if isUrgent { Chip.Presets.urgent.showingLabel(showsLabels) }
            if isLowPriority { Chip.Presets.lowPriority.showingLabel(showsLabels) }
            if let notification {
                Chip.Presets.notification(notification).showingLabel(showsLabels)
            }
        }
    }
}

extension RoomChips {
    @MainActor
    init(_ room: RoomModel) {
        self.init(isMentioned: room.unreadMentions > 0,
                  isFavorite: room.isFavorite,
                  isDirect: room.isDirect,
                  isLowPriority: room.isLowPriority,
                  notification: room.notificationLabel)
    }
}

#if DEBUG
#Preview(traits: .sizeThatFitsLayout) {
    VStack(alignment: .leading, spacing: 12) {
        RoomChips(isDirect: true)
        RoomChips(isMentioned: true, isFavorite: true)
        RoomChips(isMentioned: true, isDirect: true, notification: .muted)
        RoomChips(isLowPriority: true, notification: .mentionsOnly)
        RoomChips(isFavorite: true, notification: .allMessages)
        Chip(icon: "star.fill", label: "Starred", color: .blue, isInteractive: true)
    }
    .padding()
}
#endif
