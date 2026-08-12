//
//  MountainCardHeader.swift
//  Crux
//

import SwiftUI

/// The glass pill above a `MountainCard`: avatar, room name, and chips
/// explaining why the deck sorted it here.
struct MountainCardHeader: View {
    let roomName: String
    var roomId: String? = nil
    let avatarUrl: String?
    let unreadCount: Int
    let isFavorite: Bool
    let isDirect: Bool
    let isLowPriority: Bool
    let notification: RoomModel.NotificationLabel?
    let isMentioned: Bool
    let breakdown: MountainModel.ScoreBreakdown?
    var isFocused: Bool = true
    var onOpen: (() -> Void)? = nil

    private var shape: some Shape { .rect(cornerRadius: 20) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AvatarView(avatarUrl: avatarUrl, unreadCount: unreadCount,
                           name: roomName, id: roomId)
                Text(roomName)
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                if onOpen != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                RoomChips(isMentioned: isMentioned && (breakdown?.mention ?? 0) != 0,
                          isFavorite: isFavorite && (breakdown?.favorite ?? 0) != 0,
                          isDirect: isDirect,
                          isLowPriority: isLowPriority && (breakdown?.lowPriority ?? 0) != 0,
                          notification: notification,
                          isUrgent: (breakdown?.tone ?? 0) >= 20)
                Spacer()
                PriorityChip(isMentioned: isMentioned, isFavorite: isFavorite, isDirect: isDirect,
                             isLowPriority: isLowPriority, breakdown: breakdown, isInteractive: isFocused)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .glassEffect(isFocused ? .regular.interactive() : .regular, in: shape)
        .padding(.horizontal)
        .contentShape(.rect)
        .onTapGesture { onOpen?() }
    }
}


private struct PriorityChip: View {
    let isMentioned: Bool
    let isFavorite: Bool
    let isDirect: Bool
    let isLowPriority: Bool
    let breakdown: MountainModel.ScoreBreakdown?
    let isInteractive: Bool
    @State private var showBreakdown = false

    var body: some View {
        if isInteractive, let breakdown {
            Button { showBreakdown = true } label: { chip(for: breakdown) }
                .buttonStyle(.plain)
                .popover(isPresented: $showBreakdown, arrowEdge: .top) {
                    ScoreBreakdownView(isMentioned: isMentioned, isFavorite: isFavorite, isDirect: isDirect,
                                       isLowPriority: isLowPriority, breakdown: breakdown)
                        .presentationCompactAdaptation(.popover)
                }
        } else if let breakdown {
            chip(for: breakdown)
        } else {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
                .background(.quaternary, in: .circle)
        }
    }

    private func chip(for breakdown: MountainModel.ScoreBreakdown) -> some View {
        let tint = Self.color(forTotal: breakdown.total)
        return Text(MountainModel.priorityLabel(forTotal: breakdown.total))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glassEffect(.regular.tint(tint.opacity(0.2)), in: .capsule)
    }

    private static func color(forTotal total: Int) -> Color {
        switch total {
        case ..<25: .gray
        case ..<MountainModel.peakThreshold: .blue
        case ..<75: .orange
        default: .red
        }
    }
}

private struct ScoreBreakdownView: View {
    let isMentioned: Bool
    let isFavorite: Bool
    let isDirect: Bool
    let isLowPriority: Bool
    let breakdown: MountainModel.ScoreBreakdown

    private struct InfluenceLine: Identifiable {
        let id: String
        let symbol: String
        let text: String
        let boosts: Bool
    }

    private var lines: [InfluenceLine] {
        var out: [InfluenceLine] = []
        if isMentioned, breakdown.mention != 0 {
            out.append(.init(id: MountainSignal.mention.id, symbol: MountainSignal.mention.symbol,
                              text: "Boosted \(magnitude(breakdown.mention, of: 40)) for \(MountainSignal.mention.reason)", boosts: true))
        }
        if isFavorite, breakdown.favorite != 0 {
            out.append(.init(id: MountainSignal.favorite.id, symbol: MountainSignal.favorite.symbol,
                              text: "Boosted \(magnitude(breakdown.favorite, of: 30)) for \(MountainSignal.favorite.reason)", boosts: true))
        }
        if breakdown.directness != 0 {
            let signal: MountainSignal = isDirect ? .directMessages : .groupChats
            let boosts = breakdown.directness > 0
            let verb = boosts ? "Boosted" : "Buried"
            out.append(.init(id: signal.id, symbol: signal.symbol,
                              text: "\(verb) \(magnitude(breakdown.directness, of: 10)) for \(signal.reason)", boosts: boosts))
        }
        if isLowPriority, breakdown.lowPriority != 0 {
            out.append(.init(id: MountainSignal.lowPriority.id, symbol: MountainSignal.lowPriority.symbol,
                              text: "Buried \(magnitude(breakdown.lowPriority, of: 60)) for \(MountainSignal.lowPriority.reason)", boosts: false))
        }
        if let rawTone = breakdown.rawTone, breakdown.tone != 0 {
            out.append(.init(id: MountainSignal.tone.id, symbol: MountainSignal.tone.symbol,
                              text: "AI read this as \(MountainModel.urgencyLabel(forRawScore: rawTone).lowercased())", boosts: breakdown.tone > 0))
        }
        return out
    }

    private func magnitude(_ contribution: Int, of base: Int) -> String {
        switch min(abs(Double(contribution)) / (Double(base) * 1.6), 1) {
        case ..<0.4: "a little"
        case ..<0.9: "some"
        default: "a lot"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What moved this card").font(.subheadline.weight(.bold))
            if lines.isEmpty {
                Text("Nothing's pushing this one up or down right now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(lines) { line in
                    Label {
                        Text(line.text).font(.caption)
                    } icon: {
                        Image(systemName: line.symbol)
                            .foregroundStyle(line.boosts ? .green : .red)
                    }
                }
            }
        }
        .padding()
        .frame(width: 250)
    }
}

#if DEBUG
#Preview(traits: .sizeThatFitsLayout) {
    VStack(spacing: 16) {
        MountainCardHeader(
            roomName: "Wonderful Group!",
            avatarUrl: nil,
            unreadCount: 3,
            isFavorite: true,
            isDirect: false,
            isLowPriority: false,
            notification: nil,
            isMentioned: true,
            breakdown: .init(mention: 40, favorite: 30, directness: -10, lowPriority: 0, tone: 22, rawTone: 22),
            onOpen: {}
        )
        MountainCardHeader(
            roomName: "Quiet DM",
            avatarUrl: nil,
            unreadCount: 0,
            isFavorite: false,
            isDirect: true,
            isLowPriority: true,
            notification: .muted,
            isMentioned: false,
            breakdown: .init(mention: 0, favorite: 0, directness: 10, lowPriority: -60, tone: 8, rawTone: 8),
            onOpen: {}
        )
    }
}
#endif
