//
//  Chip.swift
//  Crux
//
//  Created by Joshua Kellman on 8/5/26.
//

import SwiftUI


struct Chip: View {
    enum Size: Hashable {
        case small, large

        var font: Font { self == .large ? .subheadline.weight(.medium) : .caption2.weight(.semibold) }
        var iconScale: Image.Scale { self == .large ? .medium : .small }
        var spacing: CGFloat { self == .large ? 5 : 3 }
        var verticalPadding: CGFloat { self == .large ? 6 : 3 }

        func horizontalPadding(hasLabel: Bool) -> CGFloat {
            switch (self, hasLabel) {
            case (.large, true): 12
            case (.large, false): 8
            case (.small, true): 7
            case (.small, false): 5
            }
        }


        var fillsSolid: Bool { self == .large }
        var fillOpacity: Double { fillsSolid ? 1 : 0.2 }
    }

    /// nil for text-only chips, which always keep their label
    var icon: String? = nil
    let label: String
    let color: Color
    var size: Size = .small
    /// dropped when a row has more chips than fit
    var showsLabel = true
    var isInteractive = false
    var isFilled = true
    var action: (() -> Void)? = nil //action on tap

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

    /// An icon-less chip has nothing left to show once its label is dropped.
    private var displaysLabel: Bool { showsLabel || icon == nil }

    private var foreground: Color {
        guard isFilled else { return .primary }
        return size.fillsSolid ? .white : color
    }

    private var fill: Color { isFilled ? color.opacity(size.fillOpacity) : .clear }

    private var chipLabel: some View {
        HStack(spacing: size.spacing) {
            if let icon { Image(systemName: icon).imageScale(size.iconScale) }
            if displaysLabel { Text(label) }
        }
        .font(size.font)
        .foregroundStyle(foreground)
        .padding(.horizontal, size.horizontalPadding(hasLabel: displaysLabel))
        .padding(.vertical, size.verticalPadding)
    }

    @ViewBuilder
    private var content: some View {
        if isInteractive {
            chipLabel
                .glassEffect(isFilled ? .regular.tint(fill).interactive() : .regular.interactive(),
                             in: .capsule)
        } else {
            chipLabel
                .background(fill)
                .background(.thinMaterial)
                .clipShape(.capsule)
        }
    }

    func showingLabel(_ shows: Bool) -> Chip {
        var copy = self
        copy.showsLabel = shows
        return copy
    }

    func sized(_ size: Size) -> Chip {
        var copy = self
        copy.size = size
        return copy
    }

    enum Presets {
        static let muted = Chip(icon: "bell.slash.fill", label: "Muted", color: .secondary)
        static let lowPriority = Chip(icon: "arrow.down.circle.fill", label: "Low", color: .gray)
        static let group = Chip(icon: "person.2.fill", label: "Group", color: .purple)
        static let direct = Chip(icon: "person.fill", label: "Direct", color: .blue)
        static let favorite = Chip(icon: "star.fill", label: "Favorite", color: .yellow)
        /// Unread messages that mention you.
        static let mentioned = Chip(icon: "at", label: "Mentioned", color: .red)
        static let mentionsOnly = Chip(icon: "bell.badge.fill", label: "Mentions Only", color: .orange)
        static let allMessages = Chip(icon: "bell.fill", label: "All Messages", color: .teal)
        static let sharingLocation = Chip(icon: "location.fill", label: "Sharing Location", color: .green)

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
    var isSharingLocation = false
    /// room notificaiton settings
    var notification: RoomModel.NotificationLabel?
    /// `.large` gives the row the sorting-bar footprint.
    var size: Chip.Size = .small

    var body: some View {
        //default to smaller view if it doesnt fit
        ViewThatFits(in: .horizontal) {
            row(showsLabels: true)
            row(showsLabels: false)
        }
    }

    private func row(showsLabels: Bool) -> some View {
        HStack(spacing: size == .large ? 8 : 5) {
            styled(isDirect ? Chip.Presets.direct : Chip.Presets.group, showsLabels)
            if isMentioned { styled(Chip.Presets.mentioned, showsLabels) }
            if isFavorite { styled(Chip.Presets.favorite, showsLabels) }
            if isLowPriority { styled(Chip.Presets.lowPriority, showsLabels) }
            if isSharingLocation { styled(Chip.Presets.sharingLocation, showsLabels) }
            if let notification { styled(Chip.Presets.notification(notification), showsLabels) }
        }
    }

    private func styled(_ chip: Chip, _ showsLabels: Bool) -> Chip {
        chip.showingLabel(showsLabels).sized(size)
    }
}

extension RoomChips {
    @MainActor
    init(_ room: RoomModel, isSharingLocation: Bool = false) {
        self.init(isMentioned: room.unreadMentions > 0,
                  isFavorite: room.isFavorite,
                  isDirect: room.isDirect,
                  isLowPriority: room.isLowPriority,
                  isSharingLocation: isSharingLocation,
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
        RoomChips(isFavorite: true, notification: .allMessages, size: .large)

        Divider()
        // Each pair: flat chip, then the same chip in glass.
        ForEach([Chip.Size.small, .large], id: \.self) { size in
            HStack(spacing: 8) {
                Chip(icon: "star.fill", label: "Starred", color: .blue, size: size)
                Chip(icon: "star.fill", label: "Starred", color: .blue, size: size,
                     isInteractive: true) {}
                Chip(icon: "star.fill", label: "Starred", color: .blue, size: size,
                     isInteractive: true, isFilled: false) {}
                Chip(label: "Important", color: .orange, size: size, isInteractive: true) {}
            }
        }
    }
    .padding()
}
#endif
