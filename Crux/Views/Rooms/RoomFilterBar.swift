//
//  RoomFilterBar.swift
//  Crux
//

import SwiftUI

// like sorting chips or something like that
struct RoomFilterBar: View {
    @Binding var selection: RoomListModel.RoomFilter

    private struct Option: Identifiable {
        let id: RoomListModel.RoomFilter
        let title: String
        let icon: String
        var filter: RoomListModel.RoomFilter { id }
    }

    private let options: [Option] = [
        Option(id: .all, title: "All", icon: "tray.fill"),
        Option(id: .unread, title: "Unreads", icon: "circle.fill"),
        Option(id: .people, title: "People", icon: "person.fill"),
        Option(id: .rooms, title: "Groups", icon: "person.2.fill"),
        Option(id: .favourites, title: "Favorites", icon: "star.fill"),
        Option(id: .invites, title: "Invites", icon: "envelope.fill"),
        Option(id: .lowPriority, title: "Low Priority", icon: "arrow.down.circle.fill"),
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(options) { option in
                        Chip(icon: option.icon, label: option.title, color: .accentColor,
                             size: .large,
                             isInteractive: true, isFilled: selection == option.filter) {
                            selection = selection == option.filter ? .all : option.filter
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
