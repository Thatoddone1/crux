//
//  TeachModelView.swift
//  Crux
//

import SwiftUI


struct TeachModelView: View {
    @Environment(UserSession.self) private var session
    @State private var notesAtAppear = ""
    @State private var exampleIDsAtAppear: Set<UUID> = []
    @State private var examples = MountainModel.labeledExamples
    @State private var showingRatingDeck = false

    private var isAIActive: Bool { MountainModel.aiAvailability.isActive }

    var body: some View {
        List {
            if !isAIActive {
                Section {
                    Text(unavailableCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("On-device AI is off")
                }
            }
            PersonalNotesSection()
            ExampleCardsSection(examples: $examples, onRateMore: { showingRatingDeck = true })
            LearnedProfileSection()
        }
        .disabled(!isAIActive)
        .opacity(isAIActive ? 1 : 0.5)
        .navigationTitle("Teach It About You")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            notesAtAppear = AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.personalNotesKey) ?? ""
            exampleIDsAtAppear = Set(MountainModel.labeledExamples.map(\.id))
        }
        .onDisappear(perform: refineIfNeeded)
        .fullScreenCover(isPresented: $showingRatingDeck) {
            RateConversationsView()
                .onDisappear { examples = MountainModel.labeledExamples }
        }
    }

    private var unavailableCaption: String {
        switch MountainModel.aiAvailability {
        case .disabledByUser: "You turned this off in Tune Ranking. None of this feeds the ranking until it's back on."
        case .unavailable(let reason): reason
        case .active: ""
        }
    }

    
    private func refineIfNeeded() {
        guard isAIActive else { return }
        let notesNow = AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.personalNotesKey) ?? ""
        let idsNow = Set(MountainModel.labeledExamples.map(\.id))
        guard notesNow != notesAtAppear || idsNow != exampleIDsAtAppear else { return }
        Task {
            _ = await MountainModel.refineProfile()
            await session.mountain.rescoreInPlace(unread: session.roomList.unread)
        }
    }
}

private struct PersonalNotesSection: View {
    @State private var notes = AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.personalNotesKey) ?? ""
    @State private var savedNotes = AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.personalNotesKey) ?? ""

    private static let limit = 300
    private var isDirty: Bool { notes != savedNotes }

    var body: some View {
        Section {
            TextEditor(text: $notes)
                .frame(minHeight: 80)
                .padding(6)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                .onChange(of: notes) { _, newValue in
                    if newValue.count > Self.limit { notes = String(newValue.prefix(Self.limit)) }
                }
            HStack {
                Text("\(notes.count)/\(Self.limit)")
                    .font(.caption2)
                    .foregroundStyle(notes.count > Self.limit - 20 ? .orange : .secondary)
                Spacer()
                Button(isDirty ? "Save" : "Saved") {
                    AppConfiguration.defaults.set(notes, forKey: AppConfiguration.Mountain.personalNotesKey)
                    savedNotes = notes
                }
                .disabled(!isDirty)
            }
        } header: {
            Text("Notes")
        } footer: {
            Text("A few sentences about what tends to matter to you. Feeds \"Refine\" below — not read while scoring directly.")
        }
    }
}

private struct ExampleCardsSection: View {
    @Binding var examples: [MountainModel.LabeledExample]
    let onRateMore: () -> Void

    var body: some View {
        Section {
            Button(action: onRateMore) {
                Label(examples.isEmpty ? "Rate sample conversations" : "Rate more conversations",
                      systemImage: "rectangle.stack.fill")
            }
            if !examples.isEmpty {
                DisclosureGroup {
                    ForEach(examples) { example in
                        HStack {
                            Text(example.transcript).font(.caption2).lineLimit(2)
                            Spacer()
                            Text("\(example.importance)/40")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { indices in
                        indices.forEach { MountainModel.removeLabeledExample(examples[$0].id) }
                        examples = MountainModel.labeledExamples
                    }
                } label: {
                    Label("\(examples.count) rated so far", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        } header: {
            Text("Rate sample conversations")
        } footer: {
            Text("A full-screen, one-at-a-time way to show it what matters to you.")
        }
    }
}

private struct RateConversationsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var examples = MountainModel.labeledExamples
    @State private var batch: [SampleConversation] = []

    private var ratedTranscripts: Set<String> { Set(examples.map(\.transcript)) }

    var body: some View {
        NavigationStack {
            Group {
                if batch.isEmpty {
                    ContentUnavailableView {
                        Label("All caught up", systemImage: "checkmark.circle.fill")
                    } description: {
                        Text("Rated \(examples.count) so far. Come back anytime for more.")
                    }
                } else {
                    SampleConversationDeck(items: batch) { convo, importance in
                        rate(convo, importance: importance)
                    }
                }
            }
            .navigationTitle("Rate Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            if batch.isEmpty { batch = SampleConversation.randomBatch(excluding: ratedTranscripts) }
        }
    }

    private func rate(_ convo: SampleConversation, importance: Int) {
        MountainModel.addLabeledExample(.init(transcript: convo.transcript, importance: importance))
        examples = MountainModel.labeledExamples
        withAnimation(.cardRated) {
            batch.removeAll { $0.id == convo.id }
        }
    }
}

private struct LearnedProfileSection: View {
    @Environment(UserSession.self) private var session
    @State private var profile = MountainModel.learnedProfile
    @State private var isRefining = false
    @State private var refineTick = 0

    private var isDirty: Bool { profile != MountainModel.learnedProfile }

    var body: some View {
        Section {
            if profile.isEmpty && !isRefining {
                Text("Nothing yet — add notes or ratings above, then Refine.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextEditor(text: $profile)
                .frame(minHeight: 90)
                .font(.caption)
                .padding(6)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button(isDirty ? "Save edit" : "Saved") {
                    MountainModel.learnedProfile = profile
                }
                .disabled(!isDirty)
                Spacer()
                Button {
                    Task { await refine() }
                } label: {
                    if isRefining {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Refining…")
                        }
                    } else {
                        Label("Refine", systemImage: "sparkles")
                    }
                }
                .disabled(isRefining || !MountainModel.aiAvailability.isActive)
            }
        } header: {
            Text("What it's learned")
        } footer: {
            Text("This is what the model reads every time it scores a card. Refine regenerates this from your personal notes and rated conversations")
        }
        .sensoryFeedback(.success, trigger: refineTick)
    }

    private func refine() async {
        isRefining = true
        if let result = await MountainModel.refineProfile() {
            withAnimation { profile = result }
            refineTick += 1
        }
        await session.mountain.rescoreInPlace(unread: session.roomList.unread)
        isRefining = false
    }
}
