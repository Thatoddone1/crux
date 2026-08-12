//
//  MountainTuningView.swift
//  Crux
//

import SwiftUI

struct MountainTuningView: View {
    @Environment(UserSession.self) private var session

    var body: some View {
        List {
            Section {
                Text("These sliders influence how your cards are ranked. You can adjust them and see changes to your current stack in real time at the bottom.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Signals") {
                ForEach(MountainSignal.rankingSignals) { signal in
                    SignalDialRow(signal: signal, onPreview: { preview(signal, $0) }, onCommit: { session.mountain.reweight() })
                }
            }
            Section {
                NavigationLink("Teach it about you") {
                    TeachModelView()
                }
                if !MountainModel.aiAvailability.isActive {
                    Text("Needs on-device AI, turned off below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .opacity(MountainModel.aiAvailability.isActive ? 1 : 0.5)
            AIAvailabilitySection()
            ModelTestSection()
            LiveOrderPreview()
        }
        .navigationTitle("Tune Ranking")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ signal: MountainSignal, _ value: Double) {
        session.mountain.previewReweight(session.mountain.weights.overriding(signal, with: value))
    }
}

// MARK: - Signal dials


struct SignalDialRow: View {
    let signal: MountainSignal
    var isEnabled = true
    var onPreview: (Double) -> Void = { _ in }
    var onCommit: () -> Void = {}
    @State private var intensity: Double
    @State private var snapTick = 0

    init(signal: MountainSignal, isEnabled: Bool = true,
         onPreview: @escaping (Double) -> Void = { _ in }, onCommit: @escaping () -> Void = {}) {
        self.signal = signal
        self.isEnabled = isEnabled
        self.onPreview = onPreview
        self.onCommit = onCommit
        _intensity = State(initialValue: signal.weight)
    }

    private static let stops: [Double] = [-1.6, -1.0, 0, 1.0, 1.6]

    private var magnitude: Double { min(abs(intensity) / 1.6, 1) }

    private var tintColor: Color {
        if abs(intensity) < 0.15 { return .secondary }
        return intensity > 0 ? .accentColor : .red
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: signal.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(tintColor.gradient, in: RoundedRectangle(cornerRadius: 9))
                    .scaleEffect(1 + magnitude * 0.12)

                VStack(alignment: .leading, spacing: 1) {
                    Text(signal.label).font(.subheadline.weight(.semibold))
                    Text(signal.caption).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: intensity > 0.15 ? "arrow.up" : "arrow.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tintColor)
                    .opacity(abs(intensity) < 0.15 ? 0 : 1)
            }

            HStack(spacing: 8) {
                Image(systemName: "minus.circle").font(.caption).foregroundStyle(.secondary)
                Slider(value: $intensity, in: -1.6...1.6) { editing in
                    guard !editing else { return }
                    intensity = Self.stops.min(by: { abs($0 - intensity) < abs($1 - intensity) }) ?? intensity
                    signal.weight = intensity
                    onCommit()
                    snapTick += 1
                }
                .tint(tintColor)
                .disabled(!isEnabled)
                .onChange(of: intensity) { _, newValue in onPreview(newValue) }
                Image(systemName: "plus.circle").font(.caption).foregroundStyle(.secondary)
            }

            Text(signal.sentence(forIntensity: intensity))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .opacity(isEnabled ? 1 : 0.5)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: intensity)
        .sensoryFeedback(.selection, trigger: snapTick)
    }
}

// MARK: - Shared pieces

private struct AIAvailabilitySection: View {
    @Environment(UserSession.self) private var session
    @AppStorage(AppConfiguration.Mountain.aiEnabledKey, store: AppConfiguration.defaults)
    private var aiEnabled = true

    var body: some View {
        Section {
            Toggle(isOn: $aiEnabled) {
                Label {
                    Text("Use on-device AI")
                } icon: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .disabled(!MountainModel.isAIDeviceCapable)
            .onChange(of: aiEnabled) { _, isOn in
                if isOn {
                    Task { await session.mountain.rescoreInPlace(unread: session.roomList.unread) }
                } else {
                    session.mountain.reweight()
                }
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            SignalDialRow(signal: .tone, isEnabled: MountainModel.aiAvailability.isActive,
                          onPreview: { session.mountain.previewReweight(session.mountain.weights.overriding(.tone, with: $0)) },
                          onCommit: { session.mountain.reweight() })
        } header: {
            Text("On-device AI")
        }
    }

    private var caption: String {
        MountainModel.deviceUnavailableReason
            ?? "Reads the tone of your most recent unread message, entirely on this device. Off falls back to mentions, favorites, and mutes only."
    }
}

private struct ModelTestSection: View {
    @State private var testMessage = "Hey, are you still coming tonight?"
    @State private var results: [Int?] = []
    @State private var isRunning = false

    private var summary: (label: String, agreement: Int, total: Int)? {
        let values = results.compactMap { $0 }
        guard !values.isEmpty else { return nil }
        let counts = Dictionary(grouping: values.map(MountainModel.urgencyLabel(forRawScore:)), by: { $0 }).mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }) else { return nil }
        return (top.key, top.value, values.count)
    }

    var body: some View {
        Section {
            TextField("Try a message…", text: $testMessage)
            Button {
                Task { await run() }
            } label: {
                if isRunning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Checking…")
                    }
                } else {
                    Label("See how your AI reads this", systemImage: "sparkle.magnifyingglass")
                }
            }
            .disabled(isRunning || testMessage.isEmpty || !MountainModel.aiAvailability.isActive)

            if let summary {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Mostly read as \"\(summary.label)\"", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                    Text(summary.agreement == summary.total
                         ? "Consistent across all \(summary.total) tries."
                         : "Agreed \(summary.agreement) of \(summary.total) tries — the rest varied.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
                .animation(.default, value: results.count)
            }
        } header: {
            Text("Try your trained AI")
        } footer: {
            Text("Runs this message through the model a few times so you can see how it reads tone, and whether that read is consistent.")
        }
    }

    private func run() async {
        isRunning = true
        results = []
        for _ in 0..<5 {
            results.append(await MountainModel.testTone(for: testMessage))
        }
        isRunning = false
    }
}

private struct LiveOrderPreview: View {
    @Environment(UserSession.self) private var session
    private var model: MountainModel { session.mountain }
    private var ranked: [RoomModel] { model.peak + model.slope }

    var body: some View {
        Section {
            if ranked.isEmpty {
                Text("No unread rooms to preview right now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(ranked.prefix(6).enumerated()), id: \.element.id) { index, room in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background((index == 0 ? Color.accentColor : Color.secondary).gradient, in: Circle())
                        AvatarView(avatarUrl: room.avatarUrl, size: 28, name: room.name, id: room.id)
                        Text(room.name).lineLimit(1)
                        Spacer()
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: ranked.map(\.id))
            }
        } header: {
            Text("Your deck, right now")
        } footer: {
            Text("Reordering live as you change the settings above.")
        }
    }
}
