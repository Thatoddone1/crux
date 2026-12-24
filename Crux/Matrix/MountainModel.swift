//
//  MountainModel.swift
//  Crux
//

import Foundation
import MatrixRustSDK
import FoundationModels


enum MountainSignal: String, CaseIterable, Identifiable {
    case mention, favorite, directMessages, groupChats, lowPriority, tone
    var id: String { rawValue }

    /// Every dial except `.tone`, which gets its own row under the AI toggle.
    static var rankingSignals: [MountainSignal] { allCases.filter { $0 != .tone } }

    var label: String {
        switch self {
        case .mention: "Mentions"
        case .favorite: "Favorites"
        case .directMessages: "Direct messages"
        case .groupChats: "Group chats"
        case .lowPriority: "Muted rooms"
        case .tone: "Message urgency"
        }
    }

    var caption: String {
        switch self {
        case .mention: "Someone said your name"
        case .favorite: "Rooms you've marked as \"Favorites\""
        case .directMessages: "One-on-one conversations"
        case .groupChats: "Conversations with many indiviuals"
        case .lowPriority: "Rooms you've muted"
        case .tone: "Read by the on-device AI model"
        }
    }

    var symbol: String {
        switch self {
        case .mention: "at"
        case .favorite: "star.fill"
        case .directMessages: "person.fill"
        case .groupChats: "person.2.fill"
        case .lowPriority: "moon.fill"
        case .tone: "sparkles"
        }
    }

    /// Plural
    var subject: String {
        switch self {
        case .mention: "Mentions"
        case .favorite: "Favorited rooms"
        case .directMessages: "Direct messages"
        case .groupChats: "Group chats"
        case .lowPriority: "Muted rooms"
        case .tone: "Urgent-sounding messages"
        }
    }

    /// Card-facing "for ___" phrasing — see `MountainCardHeader`'s influence lines.
    var reason: String {
        switch self {
        case .mention: "mentioning you"
        case .favorite: "being a favorite"
        case .directMessages: "being a direct message"
        case .groupChats: "being a group chat"
        case .lowPriority: "being muted"
        case .tone: "how urgent it sounds"
        }
    }

    var defaultWeight: Double {
        switch self {
        case .mention, .favorite, .directMessages, .tone: 1.0
        case .groupChats, .lowPriority: -1.0
        }
    }

    func sentence(forIntensity intensity: Double) -> String {
        guard abs(intensity) >= 0.15 else { return "\(subject) don't affect ranking." }
        let magnitude = abs(intensity) >= 1.3 ? " a lot" : ""
        return "\(subject) push rooms \(intensity > 0 ? "up" : "down")\(magnitude)."
    }

    private var key: String {
        switch self {
        case .mention: AppConfiguration.Mountain.mentionWeightKey
        case .favorite: AppConfiguration.Mountain.favoriteWeightKey
        case .directMessages: AppConfiguration.Mountain.directMessagesWeightKey
        case .groupChats: AppConfiguration.Mountain.groupChatsWeightKey
        case .lowPriority: AppConfiguration.Mountain.lowPriorityWeightKey
        case .tone: AppConfiguration.Mountain.toneWeightKey
        }
    }
    var weight: Double {
        get { AppConfiguration.defaults.object(forKey: key) as? Double ?? defaultWeight }
        nonmutating set { AppConfiguration.defaults.set(newValue, forKey: key) }
    }
}


struct MountainWeights: Sendable {
    var mention = MountainSignal.mention.defaultWeight
    var favorite = MountainSignal.favorite.defaultWeight
    var directMessages = MountainSignal.directMessages.defaultWeight
    var groupChats = MountainSignal.groupChats.defaultWeight
    var lowPriority = MountainSignal.lowPriority.defaultWeight
    var tone = MountainSignal.tone.defaultWeight
    var aiActive = true

    static var current: MountainWeights {
        MountainWeights(
            mention: MountainSignal.mention.weight,
            favorite: MountainSignal.favorite.weight,
            directMessages: MountainSignal.directMessages.weight,
            groupChats: MountainSignal.groupChats.weight,
            lowPriority: MountainSignal.lowPriority.weight,
            tone: MountainSignal.tone.weight,
            aiActive: MountainModel.aiAvailability.isActive
        )
    }

    /// For previewing a drag mid-gesture without writing to storage every frame.
    func overriding(_ signal: MountainSignal, with value: Double) -> MountainWeights {
        var copy = self
        switch signal {
        case .mention: copy.mention = value
        case .favorite: copy.favorite = value
        case .directMessages: copy.directMessages = value
        case .groupChats: copy.groupChats = value
        case .lowPriority: copy.lowPriority = value
        case .tone: copy.tone = value
        }
        return copy
    }
}

@Observable
final class MountainModel {
    typealias Summary = RoomModel

    enum AIAvailability: Equatable {
        case active
        case disabledByUser
        case unavailable(reason: String)

        var isActive: Bool { self == .active }
    }

    static var aiAvailability: AIAvailability {
        guard AppConfiguration.Mountain.aiEnabled else { return .disabledByUser }
        switch SystemLanguageModel.default.availability {
        case .available:
            return .active
        case .unavailable(let reason):
            return .unavailable(reason: describe(reason))
        }
    }

    static var isAIDeviceCapable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: "This device doesn't support Apple Intelligence."
        case .appleIntelligenceNotEnabled: "Turn on Apple Intelligence in Settings to use this."
        case .modelNotReady: "The on-device model is still downloading."
        @unknown default: "On-device AI isn't available right now."
        }
    }

    /// nil when AI is simply toggled off; only describes device-level
    /// unavailability, shared by every screen with an AI toggle caption.
    static var deviceUnavailableReason: String? {
        guard !isAIDeviceCapable, case .unavailable(let reason) = SystemLanguageModel.default.availability else { return nil }
        return describe(reason)
    }

    /// Lifted off a room on the main actor so scoring can run off it.
    private struct ScoringInput {
        let id: String
        let room: Room
        let isMentioned: Bool
        let isFavorite: Bool
        let isDirect: Bool
        let isLowPriority: Bool

        @MainActor init(_ summary: Summary) {
            id = summary.id
            room = summary.room
            isMentioned = summary.unreadMentions > 0
            isFavorite = summary.isFavorite
            isDirect = summary.isDirect
            isLowPriority = summary.isLowPriority
        }
    }

    /// Cached raw and un-weighted
    private struct RawSignals {
        let isMentioned: Bool
        let isFavorite: Bool
        let isDirect: Bool
        let isLowPriority: Bool
        let tone: Int?

        /// Bases are always positive; only `weight`'s sign decides direction.
        func breakdown(using weights: MountainWeights) -> ScoreBreakdown {
            ScoreBreakdown(
                mention: isMentioned ? Self.scaled(40, weights.mention) : 0,
                favorite: isFavorite ? Self.scaled(30, weights.favorite) : 0,
                directness: isDirect ? Self.scaled(10, weights.directMessages) : Self.scaled(10, weights.groupChats),
                lowPriority: isLowPriority ? Self.scaled(60, weights.lowPriority) : 0,
                tone: weights.aiActive ? Self.scaled(tone ?? 0, weights.tone) : 0,
                rawTone: tone
            )
        }

        private static func scaled(_ base: Int, _ weight: Double) -> Int {
            Int((Double(base) * weight).rounded())
        }
    }

    struct ScoreBreakdown {
        let mention: Int
        let favorite: Int
        let directness: Int
        let lowPriority: Int
        let tone: Int
        /// The model's unweighted 0–40 read, if it ran.
        let rawTone: Int?
        var total: Int { min(max(mention + favorite + directness + lowPriority + tone, 0), 100) }
    }

    /// The word a card's total is shown as, e.g. in its priority chip. Bands
    /// straddle `peakThreshold` exactly, so "Peak = Important or Urgent" is
    /// literally true rather than an approximation.
    static func priorityLabel(forTotal total: Int) -> String {
        switch total {
        case ..<25: "Quiet"
        case ..<peakThreshold: "Everyday"
        case ..<75: "Important"
        default: "Urgent"
        }
    }

    enum Phase { case idle, loading, ready }
    private(set) var phase: Phase = .idle

    private(set) var peak: [Summary] = []
    private(set) var slope: [Summary] = []
    private(set) var breakdowns: [String: ScoreBreakdown] = [:]
    func score(for summaryID: String) -> Int { breakdowns[summaryID]?.total ?? 0 }

    private(set) var weights = MountainWeights.current
    private var rawSignals: [String: RawSignals] = [:]
    private var registry: [String: Summary] = [:]

    /// Rooms already placed, and ones swiped away this session.
    private var placed: Set<String> = []
    private var dismissed: Set<String> = []
    private var builtAt = Date.distantPast

    static let staleAfter: TimeInterval = 3 * 60 * 60
    /// Absolute, not relative to the batch: an empty peak (falls back to
    /// slope in `MountainView`) is the honest result of dialing everything
    /// down, not a bug to work around.
    static let peakThreshold = 50

    // MARK: - Building

    @MainActor
    func loadIfNeeded(unread: [Summary]) async {
        switch phase {
        case .idle:
            await load(unread)
        case .ready where Date().timeIntervalSince(builtAt) > Self.staleAfter:
            await load(unread)
        default:
            break
        }
    }

    ///full reload
    @MainActor
    func reload(unread: [Summary]) async {
        await load(unread)
    }

    ///just reapplies the weights without actually redoing AI or other calls
    @MainActor
    func reweight() {
        weights = .current
        rerank()
    }

    ///if weights have not been stored yet
    @MainActor
    func previewReweight(_ weights: MountainWeights) {
        self.weights = weights
        rerank()
    }

    /// Full re-score that never touches `phase`, so it can't blank whatever's
    /// currently on screen.
    @MainActor
    func rescoreInPlace(unread: [Summary]) async {
        weights = .current
        registry = Dictionary(uniqueKeysWithValues: unread.map { ($0.id, $0) })
        for item in await Self.scoreAll(unread.map(ScoringInput.init), aiActive: weights.aiActive) {
            rawSignals[item.id] = item.signals
        }
        placed = Set(unread.map(\.id))
        rerank()
    }

    @MainActor
    private func load(_ unread: [Summary]) async {
        phase = .loading
        dismissed.removeAll()
        weights = .current
        registry = Dictionary(uniqueKeysWithValues: unread.map { ($0.id, $0) })
        for item in await Self.scoreAll(unread.map(ScoringInput.init), aiActive: weights.aiActive) {
            rawSignals[item.id] = item.signals
        }
        placed = Set(unread.map(\.id))
        rerank()
        builtAt = Date()
        phase = .ready
    }

    @MainActor
    func syncNewCards(unread: [Summary]) {
        guard phase == .ready else { return }
        let fresh = unread.filter { !placed.contains($0.id) && !dismissed.contains($0.id) }
        guard !fresh.isEmpty else { return }
        fresh.forEach {
            placed.insert($0.id)
            registry[$0.id] = $0
        }
        let aiActive = weights.aiActive
        Task { @MainActor in
            for item in await Self.scoreAll(fresh.map(ScoringInput.init), aiActive: aiActive) {
                rawSignals[item.id] = item.signals
            }
            rerank()
        }
    }

    @MainActor
    func dismiss(_ summary: Summary) {
        peak.removeAll { $0.id == summary.id }
        slope.removeAll { $0.id == summary.id }
        placed.remove(summary.id)
        dismissed.insert(summary.id)
        registry.removeValue(forKey: summary.id)
        rawSignals.removeValue(forKey: summary.id)
    }

    @MainActor
    private func rerank() {
        for id in placed {
            guard let raw = rawSignals[id] else { continue }
            breakdowns[id] = raw.breakdown(using: weights)
        }
        let ranked = placed.sorted { score(for: $0) > score(for: $1) }
        peak = ranked.filter { score(for: $0) >= Self.peakThreshold }.compactMap { registry[$0] }
        slope = ranked.filter { score(for: $0) < Self.peakThreshold }.compactMap { registry[$0] }
    }

    // MARK: - Scoring

    private struct Scored { let id: String; let signals: RawSignals }

    private nonisolated static func scoreAll(_ inputs: [ScoringInput], aiActive: Bool) async -> [Scored] {
        await withTaskGroup(of: Scored.self) { group in
            for input in inputs {
                group.addTask { Scored(id: input.id, signals: await scoreSignals(input, aiActive: aiActive)) }
            }
            var out: [Scored] = []
            for await scored in group { out.append(scored) }
            return out
        }
    }

    @Generable
    struct UrgencyScore {
        @Guide(.range(0...40))
        var score: Int
    }

    // greedy will always take the most confident answer which makes it MUCH more reliable for this
    private static let deterministicOptions = GenerationOptions(sampling: .greedy)

    private nonisolated static func scoreSignals(_ input: ScoringInput, aiActive: Bool) async -> RawSignals {
        let tone: Int?
        if aiActive {
            let session = LanguageModelSession()
            let response = try? await session.respond(to: prompt(for: await latestLine(of: input.room), profile: learnedProfile),
                                                      generating: UrgencyScore.self, options: deterministicOptions)
            tone = response?.content.score
        } else {
            tone = nil
        }
        return RawSignals(
            isMentioned: input.isMentioned,
            isFavorite: input.isFavorite,
            isDirect: input.isDirect,
            isLowPriority: input.isLowPriority,
            tone: tone
        )
    }

    /// test the AI so you can see how it reacts
    static func testTone(for line: String) async -> Int? {
        guard aiAvailability.isActive else { return nil }
        let session = LanguageModelSession()
        let response = try? await session.respond(to: prompt(for: line, profile: learnedProfile),
                                                  generating: UrgencyScore.self, options: deterministicOptions)
        return response?.content.score
    }

    /// Turns a raw 0–40 read into the same plain-English band used in the
    /// prompt's own anchors
    static func urgencyLabel(forRawScore score: Int) -> String {
        switch score {
        case ..<5: "Resolved or noise"
        case ..<15: "Casual"
        case ..<25: "Everyday"
        case ..<35: "Important"
        default: "Urgent"
        }
    }

    // MARK: - Learning what the user cares about

    /// Input to `refineProfile()` only — never read by scoring directly.
    struct LabeledExample: Codable, Identifiable {
        let id: UUID
        let transcript: String
        /// Same 0–40 scale `UrgencyScore` generates.
        let importance: Int

        init(transcript: String, importance: Int) {
            id = UUID()
            self.transcript = String(transcript.prefix(200))
            self.importance = importance
        }
    }

    static let maxStoredExamples = 30

    static var labeledExamples: [LabeledExample] {
        guard let data = AppConfiguration.defaults.data(forKey: AppConfiguration.Mountain.labeledExamplesKey),
              let decoded = try? JSONDecoder().decode([LabeledExample].self, from: data) else { return [] }
        return decoded
    }

    static func addLabeledExample(_ example: LabeledExample) {
        var current = labeledExamples
        current.append(example)
        if current.count > maxStoredExamples { current.removeFirst(current.count - maxStoredExamples) }
        saveLabeledExamples(current)
    }

    static func removeLabeledExample(_ id: UUID) {
        saveLabeledExamples(labeledExamples.filter { $0.id != id })
    }

    private static func saveLabeledExamples(_ examples: [LabeledExample]) {
        guard let data = try? JSONEncoder().encode(examples) else { return }
        AppConfiguration.defaults.set(data, forKey: AppConfiguration.Mountain.labeledExamplesKey)
    }

    static var learnedProfile: String {
        get { AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.learnedProfileKey) ?? "" }
        set { AppConfiguration.defaults.set(newValue, forKey: AppConfiguration.Mountain.learnedProfileKey) }
    }

    // use self-ranked cards to refine user prefrences
    static func refineProfile() async -> String? {
        guard aiAvailability.isActive else { return nil }
        let examples = labeledExamples
        let notes = AppConfiguration.defaults.string(forKey: AppConfiguration.Mountain.personalNotesKey) ?? ""
        guard !examples.isEmpty || !notes.isEmpty else { return nil }

        let session = LanguageModelSession()
        let response = try? await session.respond(to: distillationPrompt(examples: examples, notes: notes),
                                                  generating: String.self, options: deterministicOptions)
        guard let profile = response?.content.trimmingCharacters(in: .whitespacesAndNewlines), !profile.isEmpty,
              !profile.contains("tool_call") else {
            return nil
        }
        learnedProfile = profile
        return profile
    }

    private nonisolated static func distillationPrompt(examples: [LabeledExample], notes: String) -> String {
        let rated = examples
            .map { "\"\($0.transcript)\" → \($0.importance)/40 importance to this user" }
            .joined(separator: "\n")
        return """
        You help a messaging app understand one person's priorities. Below are sample conversations this user rated for importance on a 0–40 scale (0 = doesn't matter at all, 40 = extremely urgent), plus anything they told you directly about themselves.

        Write a short bullet list — 10 bullets at most (but not needed), one short line each — describing what actually seems to matter to this user when deciding whether a message is urgent. Include things the ratings imply even if the user never said them outright, or those conversations did not mention them explicetly. Be concrete and specific to this person, not generic advice like "respond to urgent messages quickly". If you don't have enough to go on, do not guess, rather simply do not write about that fact. You never have to fill space, if you respond with just one that is fine, or nothing. 

        Output ONLY the bullet list as plain text — no preamble, no explanation, no tool calls, no code blocks, no XML or JSON tags of any kind.

        \(notes.isEmpty ? "" : "WHAT THEY TOLD YOU DIRECTLY:\n\(notes)\n")
        \(rated.isEmpty ? "" : "CONVERSATIONS THEY RATED:\n\(rated)")
        """
    }

    private nonisolated static func latestLine(of room: Room) async -> String {
        guard case .remote(let timestamp, let sender, _, let profile, let content) = await room.latestEvent(),
              let body = messageBody(of: content) else { return "" }
        let name = displayName(of: profile) ?? sender
        let date = Date(timeIntervalSince1970: Double(timestamp) / 1000)
        return "\(name) (\(date.formatted(date: .abbreviated, time: .shortened))): \(body)"
    }

    private static func messageBody(of content: TimelineItemContent) -> String? {
        guard case .msgLike(let msg) = content else { return nil }
        switch msg.kind {
        case .message(let content): return content.body
        case .sticker(let body, _, _): return body
        default: return nil
        }
    }

    private static func displayName(of profile: ProfileDetails) -> String? {
        if case .ready(let name, _, _, _, _) = profile { return name }
        return nil
    }

    // profile is the information we have about the user, genereated from the distilation prompt
    private nonisolated static func prompt(for transcript: String, profile: String) -> String {
        let about = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        let preamble = about.isEmpty ? "" : """
        WHAT MATTERS TO THIS USER — keep this in mind when judging urgency, but still follow the anchor scale below and still answer with a single integer:
        \(about)


        """
        return preamble + """
        You are an expert inbox triage assistant for a messaging client. Your job is to read a chat log (which includes timestamps) and assign a Priority Score from 0 to 40 based ONLY on the urgency of the MOST RECENT unread state.

        You will receive up to the last 10 messages. The older messages are strictly provided for context to help you understand the newest ones.

        STEP 1: TIME & CONTEXT ANALYSIS
        Before scoring, mentally evaluate:
        - Recency Bias: Focus your score on the last 1 to 3 messages. If there was a crisis three days ago but the latest message is "All good now," the current priority is low.
        - Contextual Meaning: A single word like "Okay" or "Done" is usually low priority. However, if the prior message was "I'm outside, come down now!", an "Okay" means an event is actively happening.
        - Actionability: Does the *most recent* message require the user to drop what they are doing and reply or act today?

        STEP 2: FIND THE CLOSEST ANCHOR SCORE
        Match the current state of the conversation to one of these strict anchor points. Adjust slightly up or down, but stay close to these baselines:

        Anchor 0: Resolved or Pure Noise
        - The conversation is resolved (e.g., "Thanks!", "Done", "See ya").
        - Emojis, reactions, or automated alerts.

        Anchor 10: Casual Banter / FYI
        - Greetings ("Hey", "Morning!").
        - Statements sharing info without needing a reply.
        - Memes or casual links.

        Anchor 20: Standard Conversation (Non-Urgent)
        - Normal chit-chat.
        - Long-term planning ("Let's get lunch next week").
        - Questions that are not time-sensitive.

        Anchor 30: Important & Actionable
        - Direct questions directed at the user that need a response today.
        - Work-related updates or project questions.
        - Short-term logistics ("Where are we meeting tonight?", "Are you on your way?").

        Anchor 40: Urgent / Emergency
        - Time-sensitive crises or emergencies happening right now.
        - Explicit demands for immediate attention ("Call me NOW", "Server is down").
        - Critical, last-minute cancellations or schedule changes.

        STEP 3: ASSIGN THE SCORE
        Based on the MOST RECENT context, provide the final integer score (0-40).

        CONVERSATION TRANSCRIPT:
        \(transcript)
        """
    }
}
