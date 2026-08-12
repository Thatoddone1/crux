//
//  AvatarView.swift
//  Crux
//

import SwiftUI

/// circular avatar from URL or backup placeholder
struct AvatarView: View {
    let avatarUrl: String?
    var size: CGFloat = 36
    /// Drawn as a red corner badge when above zero.
    var unreadCount: Int = 0
    /// for initials
    var name: String? = nil
    /// An mxid or room id, for backup color
    var id: String? = nil

    @Environment(UserSession.self) private var session: UserSession?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let monogram {
                Image(uiImage: monogram).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay(alignment: .topTrailing) { unreadBadge }
        .task(id: avatarUrl) {
            guard let avatarUrl, let session else { image = nil; return }
            image = await MediaLoader.shared.avatar(for: avatarUrl, client: session.client)
        }
    }

    private var monogram: UIImage? {
        guard let name, let id else { return nil }
        return AvatarImageRenderer.image(name: name, id: id, size: max(size, 44) * 2)
    }

    @ViewBuilder private var unreadBadge: some View {
        if unreadCount > 0 {
            Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(.red, in: .capsule)
                .offset(x: 4, y: -4)
        }
    }
}
