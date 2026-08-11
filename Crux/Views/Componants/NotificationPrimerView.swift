//
//  NotificationPrimerView.swift
//  Crux
//

import SwiftUI


struct NotificationPrimerView: View {
    let onEnable: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(Color.accentColor.gradient)
                .clipShape(Circle())
                .padding(.top, 12)

            VStack(spacing: 8) {
                Text("Stay on top of your messages")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Crux can let you know when someone messages you. You can change this anytime in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)

            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Button(action: onEnable) {
                    Text("Turn On Notifications")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .cornerRadius(14)
                }
                Button("Not Now", action: onNotNow)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}
