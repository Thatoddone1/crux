//
//  NewRoomView.swift
//  Crux
//
//  Created by Joshua Kellman on 7/28/26.
//

import SwiftUI
import MatrixRustSDK

// I realize this view a bit un-apple-ly, but I wanted to emphasize this part a lot
struct NewRoomView: View {
    private enum Mode: Equatable { case dm, group }
    private enum Step { case mode, details }

    @Environment(UserSession.self) var session
    @Binding var path: NavigationPath

    @State private var step: Step = .mode
    @State private var mode: Mode?
    @State private var peopleModel: PeopleSearchModel?
    @State private var query = ""
    @State private var selectedPeople: [UserProfile] = []
    @State private var roomName = ""
    @State private var isEncrypted = true
    @State private var isPublic = false
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var createdTick = 0

    var body: some View {
        Group {
            switch step {
            case .mode: modeStep
            case .details: detailsStep
            }
        }
        .navigationTitle(step == .mode ? "New Chat" : (mode == .dm ? "Just Us" : "New Group"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if peopleModel == nil { peopleModel = PeopleSearchModel(session: session) } }
        .sensoryFeedback(.impact(weight: .medium), trigger: mode)
        .sensoryFeedback(.selection, trigger: selectedPeople.map(\.userId))
    }

    // MARK: - Step 1: mode

    private var modeStep: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Who's this for?")
                .font(.title2.weight(.bold))
            HStack(spacing: 16) {
                modeCard(.dm, title: "Just Us", subtitle: "A direct message",
                         icon: "person.fill", colors: [.blue, .cyan])
                modeCard(.group, title: "A Group", subtitle: "A few people",
                         icon: "person.3.fill", colors: [.purple, .pink])
            }
            .padding(.horizontal, 24)
            Spacer()
            Spacer()
        }
    }

    private func modeCard(_ target: Mode, title: String, subtitle: String, icon: String, colors: [Color]) -> some View {
        Button {
            mode = target
            withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { step = .details }
        } label: {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 30))
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .opacity(0.85)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 160)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .shadow(color: colors[0].opacity(0.35), radius: 12, y: 6)
        }
        .buttonStyle(BouncyButtonStyle())
    }

    // MARK: - Step 2: people + details

    private var detailsStep: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !selectedPeople.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(selectedPeople, id: \.userId) { person in
                                PersonChip(person: person) { remove(person) }
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.75), value: selectedPeople.map(\.userId))
                }

                if mode == .group || selectedPeople.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Search for someone to add", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: query) { _, new in
                                peopleModel?.search(new, excluding: Set(selectedPeople.map(\.userId)))
                            }

                        ForEach(peopleModel?.suggestions ?? [], id: \.userId) { user in
                            Button { add(user) } label: {
                                HStack(spacing: 12) {
                                    AvatarView(avatarUrl: user.avatarUrl, size: 40,
                                               name: user.displayName ?? user.userId, id: user.userId)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.displayName ?? user.userId)
                                            .foregroundColor(.primary)
                                        if user.displayName != nil {
                                            Text(user.userId)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if mode == .group && !selectedPeople.isEmpty {
                    TextField("Group name", text: $roomName)
                        .textFieldStyle(.roundedBorder)
                        .transition(.opacity)
                }

                VStack(spacing: 0) {
                    Toggle("Encrypted", isOn: $isEncrypted)
                        .padding(.vertical, 10)
                    if mode == .group {
                        Divider()
                        Toggle("Public", isOn: $isPublic)
                            .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 12)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundColor(.red)
                        .font(.footnote)
                }

                createButton
            }
            .padding()
            .animation(.easeInOut, value: selectedPeople.isEmpty)
        }
    }

    private var createButton: some View {
        Button(action: createChat) {
            Group {
                if isCreating {
                    ProgressView().tint(.white)
                } else {
                    Text(mode == .dm ? "Start Chat" : "Create Group")
                        .font(.headline)
                }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding()
        }
        .background(
            LinearGradient(colors: canCreate ? [.blue, .purple] : [.gray.opacity(0.3), .gray.opacity(0.3)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .disabled(!canCreate || isCreating)
        .buttonStyle(BouncyButtonStyle())
        .sensoryFeedback(.success, trigger: createdTick)
    }

    // MARK: - Logic

    private var canCreate: Bool {
        guard let mode else { return false }
        switch mode {
        case .dm: return selectedPeople.count == 1
        case .group: return !selectedPeople.isEmpty && !roomName.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func add(_ user: UserProfile) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            selectedPeople.append(user)
            query = ""
        }
        peopleModel?.clear()
    }

    private func remove(_ user: UserProfile) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            selectedPeople.removeAll { $0.userId == user.userId }
        }
    }

    private func createChat() {
        guard let mode else { return }
        isCreating = true
        errorMessage = nil
        Task {
            do {
                let roomId: String
                switch mode {
                case .dm:
                    roomId = try await session.createDM(with: selectedPeople[0].userId, isEncrypted: isEncrypted)
                case .group:
                    roomId = try await session.createRoom(name: roomName, isEncrypted: isEncrypted,
                                                           isPublic: isPublic, invite: selectedPeople.map(\.userId))
                }
                createdTick += 1
                path.removeLast()
                path.append(RoomListRoute.room(id: roomId))
            } catch {
                errorMessage = error.localizedDescription
            }
            isCreating = false
        }
    }
}


private struct PersonChip: View {
    let person: UserProfile
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                AvatarView(avatarUrl: person.avatarUrl, size: 52,
                           name: person.displayName ?? person.userId, id: person.userId)
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .secondary)
                        .background(Circle().fill(.background))
                }
                .offset(x: 4, y: -4)
            }
            Text(person.displayName ?? person.userId)
                .font(.caption2)
                .lineLimit(1)
                .frame(width: 60)
        }
    }
}

/// a nice push down effect for this view at least
private struct BouncyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
