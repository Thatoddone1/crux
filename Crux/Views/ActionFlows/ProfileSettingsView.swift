//
//  ProfileSettingsView.swift
//  Crux
//

import SwiftUI
import PhotosUI

/// for own user profile, not others'
struct ProfileSettingsView: View {
    @Environment(UserSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var avatar: UIImage?
    @State private var pickedItem: PhotosPickerItem?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showIDExplainer = false

    private var hasNameChange: Bool {
        let trimmed = displayName.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed != (session.displayName ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        avatarPicker
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Display name") {
                    TextField("Display name", text: $displayName)
                        .textInputAutocapitalization(.words)
                        .onSubmit(saveName)
                }

                Section {
                    LabeledContent("Matrix ID", value: session.userId)
                        .foregroundStyle(.secondary)

                    DisclosureGroup("What does this mean?", isExpanded: $showIDExplainer) {
                        MatrixIDAnatomy(userId: session.userId)
                            .padding(.top, 8)
                    }
                    .font(.subheadline)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("Save", action: saveName)
                            .disabled(!hasNameChange)
                    }
                }
            }
            .onAppear { displayName = session.displayName ?? "" }
            .task(id: session.avatarUrl) {
                guard let url = session.avatarUrl else { avatar = nil; return }
                avatar = await MediaLoader.shared.avatar(for: url, client: session.client, pixelSize: 256)
            }
            .onChange(of: pickedItem) { _, newItem in
                Task { await applyPicked(newItem) }
            }
        }
    }

    private var avatarPicker: some View {
        PhotosPicker(selection: $pickedItem, matching: .images) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let avatar {
                        Image(uiImage: avatar).resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(.circle)

                Image(systemName: "camera.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.accentColor)
                    .background(.background, in: .circle)
            }
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .contextMenu {
            if avatar != nil {
                Button("Remove Photo", systemImage: "trash", role: .destructive, action: removeAvatar)
            }
        }
    }

    private func applyPicked(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                errorMessage = "Couldn't read that image."
                return
            }
            avatar = image
            try await session.setAvatar(data: jpeg, mimeType: "image/jpeg")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeAvatar() {
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await session.removeAvatar()
                avatar = nil
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func saveName() {
        guard hasNameChange else { return }
        let trimmed = displayName.trimmingCharacters(in: .whitespaces)
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await session.setDisplayName(trimmed)
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// explain matrix ids
private struct MatrixIDAnatomy: View {
    let userId: String

    private enum Part: CaseIterable {
        case sigil, username, separator, server

        var explanation: String {
            switch self {
            case .sigil: "Every Matrix address starts with @. It simply means \"a person.\""
            case .username: "Your username — chosen when you made your account, and it can't be changed."
            case .separator: "The colon separates who you are from where your account lives."
            case .server: "Your homeserver — the community that hosts your account, like the part after @ in an email address."
            }
        }
    }


    private var parts: (username: String, server: String)? {
        guard userId.hasPrefix("@"), let colon = userId.firstIndex(of: ":") else { return nil }
        let username = userId[userId.index(after: userId.startIndex)..<colon]
        let server = userId[userId.index(after: colon)...]
        guard !username.isEmpty, !server.isEmpty else { return nil }
        return (String(username), String(server))
    }

    @State private var selected: Part?

    var body: some View {
        if let parts {
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        segment("@", part: .sigil)
                        segment(parts.username, part: .username)
                        segment(":", part: .separator)
                        segment(parts.server, part: .server)
                    }
                    .padding(.horizontal, 2)
                }
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .cornerRadius(16)

                Text(selected?.explanation ?? "Tap each part above to learn what it means.")
                    .font(.footnote)
                    .foregroundColor(selected == nil ? .secondary : .primary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(minHeight: 44, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.easeInOut, value: selected)

                Text("This address works to sign in to any Matrix app, not just Crux — you can find others at [matrix.org/ecosystem/clients](https://matrix.org/ecosystem/clients/).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func segment(_ text: String, part: Part) -> some View {
        Text(text)
            .foregroundColor(selected == part ? .white : color(for: part))
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected == part ? color(for: part) : .clear)
            )
            .onTapGesture {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selected = (selected == part) ? nil : part
                }
            }
    }

    private func color(for part: Part) -> Color {
        switch part {
        case .sigil, .separator: .secondary
        case .username: .accentColor
        case .server: .purple
        }
    }
}
