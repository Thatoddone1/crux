//
//  SettingsView.swift
//  Crux
//
//  Created by Joshua Kellman on 7/20/26.
//

import SwiftUI
import StoreKit


struct SettingsView: View {
    
    
    
    
    @Environment(MatrixService.self) var matrix
    @Environment(UserSession.self) var session
    var version: String {
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
        
    var buildNumber: String {
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
    }
    
    @State var environment: String = "Loading...."
    @State private var showProfileSettings = false
    @AppStorage(AppConfiguration.RoomList.orphanedOnlyKey, store: AppConfiguration.defaults)
    private var orphanedOnly = true
    @AppStorage(AppConfiguration.Location.distanceFilterKey, store: AppConfiguration.defaults)
    private var locationDistanceFilter: Double = 25
    @AppStorage(AppConfiguration.Location.minimumIntervalKey, store: AppConfiguration.defaults)
    private var locationMinimumInterval: Double = 30
    @AppStorage(Experiment.liveLocation.id, store: AppConfiguration.defaults)
    private var liveLocationEnabled = false

    var body: some View {
        NavigationStack {
            List{
                Section {
                    Button {
                        showProfileSettings = true
                    } label: {
                        profileRow
                    }
                    .foregroundStyle(.primary)
                }
                Section() {
                    Button("Log out", role: .destructive) {
                        Task { await matrix.logOut() }
                    }
                    NavigationLink("Verification") {
                        VerificationView()
                    }
                }
                Section {
                    NavigationLink("Notifications") {
                        NotificationSettingsView()
                    }
                }
                Section {
                    Toggle("Hide Rooms Already In Spaces", isOn: $orphanedOnly)
                } footer: {
                    Text("Rooms already visible inside a space are hidden from your main room list, so it only shows rooms that aren't in any space.")
                }
                Section {
                    ForEach(Experiment.all) { ExperimentToggle($0) }
                } header: {
                    Text("Experimental")
                } footer: {
                    Text("Features that aren't entirely issue-free yet. They may be rough, change, or go away")
                }
                if liveLocationEnabled {
                    Section {
                        Picker("Minimum Distance", selection: $locationDistanceFilter) {
                            Text("Every 10 m").tag(10.0)
                            Text("Every 25 m").tag(25.0)
                            Text("Every 50 m").tag(50.0)
                            Text("Every 100 m").tag(100.0)
                        }
                        Picker("Minimum Interval", selection: $locationMinimumInterval) {
                            Text("5 seconds").tag(5.0)
                            Text("15 seconds").tag(15.0)
                            Text("30 seconds").tag(30.0)
                            Text("1 minute").tag(60.0)
                            Text("5 minutes").tag(300.0)
                        }
                    } header: {
                        Text("Location Sharing")
                    } footer: {
                        Text("How far you need to move, and how long since the last update, before Crux sends a new position while live-sharing. Every update is a message the other side's phone has to wake up and decrypt, so frequent updates cost battery on both ends — and in encrypted rooms they can produce stray notifications.")
                    }
                }
                Section {
                    NavigationLink("Delete Account") {
                        DeleteAccountView()
                    }
                    .foregroundStyle(.red)
                }
                Section("Mountain") {
                    NavigationLink("Tune Ranking") {
                        MountainTuningView()
                    }
                    Button("Rescore Mountain") {
                        Task { await session.mountain.reload(unread: session.roomList.unread) }
                    }
                }
                Section("About") {
                    NavigationLink("View Onboarding", destination: OnboardingView(showsLoginActions: false))
                    Text("Version: \(version) (\(buildNumber))")
                    Link("Reach out for support", destination: URL(string: "mailto:support@joshuarocks.me")!)
                    Text("Created by [Joshua Kellman](https://joshuarocks.me)")
                    Text("See the source code on [GitHub](https://github.com/Thatoddone1/crux)")
                }
                Section("Legal") {
                    NavigationLink("Matrix Rust SDK License") {
                        ScrollView {
                            Text(matrixRustSDKLicense)
                                .padding()
                        }
                        .navigationTitle("Matrix Rust SDK License")
                    }
                    NavigationLink("Crux License") {
                        ScrollView{
                            Text(cruxLicense)
                                .padding()
                        }
                        .navigationTitle("Crux License")
                    }
                    NavigationLink("Crux License Exceptions") {
                        ScrollView {
                            Text(cruxLicenseException)
                                .padding()
                        }
                        .navigationTitle("Crux License Exceptions")
                    }
                    Link("Privacy Policy", destination: URL(string: "https://joshuarocks.me/crux/privacy")!)
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showProfileSettings) {
                ProfileSettingsView()
            }
        }

    }

    private var profileRow: some View {
        HStack(spacing: 12) {
            AvatarView(avatarUrl: session.avatarUrl, size: 56,
                       name: session.displayName ?? session.userId, id: session.userId)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.displayName ?? session.userId)
                    .font(.headline)
                Text(session.userId)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}


/// One row of the Experimental section. Binds straight to the experiment's own
/// defaults key so a new experiment needs no wiring beyond listing it.
private struct ExperimentToggle: View {
    private let experiment: Experiment
    @AppStorage private var isEnabled: Bool

    init(_ experiment: Experiment) {
        self.experiment = experiment
        _isEnabled = AppStorage(wrappedValue: false, experiment.id, store: AppConfiguration.defaults)
    }

    var body: some View {
        Toggle(isOn: $isEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text(experiment.title)
                Text(experiment.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
