//
//  LocationShareDurationPicker.swift
//  Crux
//

import SwiftUI

/// sheet to pick how long we want to share for
struct LocationShareDurationPicker: View {
    var onShare: (TimeInterval) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var days = 0
    @State private var hours = 1
    @State private var minutes = 0

    private static let minuteOptions = Array(stride(from: 0, to: 60, by: 5))
    private static let quickPresets: [(label: String, days: Int, hours: Int, minutes: Int)] = [
        ("15 min", 0, 0, 15), ("1 hr", 0, 1, 0), ("8 hr", 0, 8, 0), ("1 day", 1, 0, 0)
    ]

    private var duration: TimeInterval {
        TimeInterval(days * 86_400 + hours * 3_600 + minutes * 60)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Others in this chat will see your location update in real time until you stop sharing or the time runs out.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.top, 8)

                quickPresetsRow

                HStack(spacing: 0) {
                    wheel(Array(0...7), selection: $days, suffix: { "day\($0 == 1 ? "" : "s")" })
                    wheel(Array(0...23), selection: $hours, suffix: { _ in "hr" })
                    wheel(Self.minuteOptions, selection: $minutes, suffix: { _ in "min" })
                }
                .frame(height: 170)
            }
            .navigationTitle("Share Live Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") {
                        onShare(duration)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(duration <= 0)
                }
            }
        }
        .presentationDetents([.height(360)])
    }

    private var quickPresetsRow: some View {
        HStack(spacing: 8) {
            ForEach(Self.quickPresets, id: \.label) { preset in
                Button(preset.label) {
                    days = preset.days
                    hours = preset.hours
                    minutes = preset.minutes
                }
                .buttonStyle(.glass)
                .font(.caption.weight(.medium))
            }
        }
    }

    private func wheel(_ values: [Int], selection: Binding<Int>, suffix: @escaping (Int) -> String) -> some View {
        Picker("", selection: selection) {
            ForEach(values, id: \.self) { value in
                Text("\(value) \(suffix(value))").tag(value)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
    }
}

#if DEBUG
#Preview {
    LocationShareDurationPicker(onShare: { _ in })
}
#endif
