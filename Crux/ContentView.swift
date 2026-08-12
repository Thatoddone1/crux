//
//  ContentView.swift
//  Crux
//

import SwiftUI

struct ContentView: View {
    @Environment(MatrixService.self) private var matrix
    @Environment(AppRouter.self) private var router
    @Environment(PushModel.self) private var push
    @State var settingsIsPresented = false
    @State private var showVerificationSheet = false
    @AppStorage("verification.bannerDismissed") private var dismissedVerificationBanner = false

    var body: some View {
        @Bindable var router = router

        Group {
            switch matrix.state {
            case .restoring:
                ProgressView()
            case .signedOut:
                SignedOutView()
            case .signedIn(let session):
                TabView(selection: $router.selectedTab) {
                    Tab("Mountain", systemImage: "mountain.2", value: AppRouter.Tab.mountain) {
                        MountainView()
                    }
                    Tab("Rooms", systemImage: "house.fill", value: AppRouter.Tab.rooms) {
                        RoomListView()
                    }
                    Tab("Spaces", systemImage: "person.3.fill", value: AppRouter.Tab.spaces) {
                        SpaceListView()
                    }
                    Tab(value: AppRouter.Tab.search, role: .search) {
                        SearchView()
                    }
                }
                .task(id: router.pendingRoomId) { router.openPendingRoom() }
                .task(id: router.pendingCallRoomId) {
                    guard let roomId = router.consumePendingCall() else { return }
                    session.callViewModel.joinCall(roomId: roomId)
                }
                .task { await push.refresh() }
                .overlay(alignment: .top) {
                    VStack(spacing: 8) {
                        callActivityBanner(router: router, session: session)
                        if !dismissedVerificationBanner {
                            verificationBanner(session: session, onOpen: { showVerificationSheet = true },
                                               onDismiss: { dismissedVerificationBanner = true })
                        }
                    }
                }
                .sheet(isPresented: $showVerificationSheet) {
                    NavigationStack { VerificationView() }
                }
                .environment(session)
            }
        }
        .task { await matrix.restoreSession() }
    }
}

/// nudge verifying this device
@ViewBuilder
private func verificationBanner(session: UserSession, onOpen: @escaping () -> Void, onDismiss: @escaping () -> Void) -> some View {
    let verification = session.verification
    if !verification.isDeviceVerified, verification.hasOtherDevices {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Verify this device")
                        .font(.subheadline.weight(.semibold))
                    Text("So it's trusted by other devices and can read your older messages")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture { onOpen() }
            Button("Dismiss", systemImage: "xmark") { onDismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal)
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.default, value: verification.isDeviceVerified)
    }
}

///call started banner across the entire app
@ViewBuilder
private func callActivityBanner(router: AppRouter, session: UserSession) -> some View {
    if let alert = CallActivityCenter.shared.alert,
       alert.roomId != router.visibleRoomId,
       alert.roomId != session.callViewModel.activeRoomId {
        HStack(spacing: 12) {
            Image(systemName: "phone.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Call in \(alert.roomName)")
                    .font(.subheadline.weight(.semibold))
                Text("Tap to join")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Join") {
                router.openCall(roomId: alert.roomId)
                CallActivityCenter.shared.dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal)
        .padding(.top, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            router.openCall(roomId: alert.roomId)
            CallActivityCenter.shared.dismiss()
        }
        .task(id: alert.id) {
            try? await Task.sleep(for: .seconds(12))
            if CallActivityCenter.shared.alert?.id == alert.id {
                CallActivityCenter.shared.dismiss()
            }
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.default, value: alert.id)
    }
}

///what to show when signed out
private struct SignedOutView: View {
    @State private var showOnboarding = true

    var body: some View {
        LoginView()
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView()
            }
    }
}
