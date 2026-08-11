//
//  VerificationView.swift
//  Crux
//
//  Created by Joshua Kellman on 7/26/26.
//

import SwiftUI

struct VerificationView: View {
    @Environment(UserSession.self) var session

    var body: some View {
        Group {
            switch session.verification.phase {
            case .cancelled:
                ContentUnavailableView("Verification Cancelled", systemImage: "exclamationmark.square",
                                       description: Text("You can try again, or restart the app if this keeps happening."))
                Spacer()
                Button("Try Again") {
                    Task {
                        try await session.verification.requestDeviceVerification()
                    }
                }
                .buttonStyle(.glassProminent)
            case .comparing(let emojis):
                VStack(spacing: 4) {
                    Text("Do These Match?")
                        .font(.title2.bold())
                    Text("Check that the same emoji, in the same order, are showing on your other device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top)

                Spacer(minLength: 0)
                HStack {
                    ForEach(emojis) { emoji in
                        VStack {
                            Text(emoji.symbol)
                                .font(.largeTitle)
                            Text(emoji.name)
                                .font(.caption)
                        }
                    }
                }
                .padding()

                Spacer()
                VStack {
                    Button("They Match") { Task {try await session.verification.approve()} }
                        .buttonStyle(.glassProminent)
                    Button("They Don't Match") { Task {try await session.verification.decline()} }
                        .buttonStyle(.glass)

                }

            case .failed:
                ContentUnavailableView("Verification Failed", systemImage: "exclamationmark.square",
                                       description: Text("Something went wrong. You can try again from Settings."))
            case .finished:
                Label("Verified", systemImage: "checkmark.circle")
                    .font(.title3)
                    .fontWeight(.bold)
            case .idle:
                if session.verification.isDeviceVerified {
                    Label("This Device Is Verified", systemImage: "checkmark.circle")
                        .font(.title3.bold())
                } else {
                    Text("Verify This Device")
                        .font(.title)
                        .fontWeight(.heavy)
                        .padding()
                    Text("This confirms it's really you signing in, so your other devices trust it and can share your encrypted message history with it.")
                        .padding(.horizontal)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                    // Emoji verification needs another signed-in device.
                    if session.verification.hasOtherDevices {
                        Button("Verify With Another Device") {
                            Task {
                                try await session.verification.requestDeviceVerification()
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                    }

                    if session.verification.canVerifyWithRecoveryKey {
                        NavigationLink("Verify With Recovery Key") {
                            RecoveryKeyVerificationView()
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }

                    if !session.verification.hasOtherDevices && !session.verification.canVerifyWithRecoveryKey {
                        ContentUnavailableView("Can't Verify Yet",
                                               systemImage: "key.slash",
                                               description: Text("You'll need another signed-in device to verify against. Sign in on one, then come back here."))
                    }
                }
            case .incomingRequest:
                VStack(spacing: 4) {
                    Text("Verify This Device?")
                        .font(.title2.bold())
                    Text("Another one of your signed-in devices wants to confirm it's really you.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                Spacer(minLength: 0)
                VStack {
                    Button("Accept") { Task{ try await session.verification.accept() }}
                        .buttonStyle(.glassProminent)
                    Button("Deny") { Task {try await session.verification.cancel()}}
                        .buttonStyle(.glass)
                }
            case .requesting:
                Text("Starting Verification…")
                    .font(.title2)
                ProgressView()
                    .controlSize(.extraLarge)
            case .waitingForOtherParty:
                Text("Waiting for Your Other Device…")
                    .font(.title3)
                ProgressView()
                    .controlSize(.large)
            }
        }
        .navigationTitle("Verification")
    }
}

