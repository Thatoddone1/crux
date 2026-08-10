//
//  SampleConversationDeck.swift
//  Crux
//


import SwiftUI

extension Animation {
    /// Shared by every place a rated card gets removed from its batch.
    static let cardRated = Animation.spring(response: 0.32, dampingFraction: 0.82)
}

struct SampleConversationDeck: View {
    let items: [SampleConversation]
    let onRate: (SampleConversation, Int) -> Void

    var body: some View {
        ZStack {
            if let current = items.first {
                RatingCard(transcript: current.transcript) { importance in
                    onRate(current, importance)
                }
                .id(current.id)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                         removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: items.first?.id)
        .sensoryFeedback(.impact(weight: .medium), trigger: items.first?.id)
    }
}

struct RatingCard: View {
    let transcript: String
    let onRate: (Int) -> Void

    private static let levels: [(label: String, icon: String, color: Color, value: Int)] = [
        ("Very", "flame.fill", .red, 40),
        ("Somewhat", "arrow.up.circle.fill", .orange, 25),
        ("Not very", "arrow.down.circle.fill", .blue, 10),
        ("Not at all", "moon.fill", .gray, 0)
    ]

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "quote.opening")
                .font(.title)
                .foregroundStyle(.secondary)
            Text(transcript)
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Spacer()
            Text("How important would this feel, landing in your inbox right now?")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            VStack(spacing: 10) {
                ForEach(Self.levels, id: \.value) { level in
                    Button {
                        onRate(level.value)
                    } label: {
                        Label(level.label, systemImage: level.icon)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(level.color)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
        .padding(.horizontal, 12)
    }
}

#if DEBUG
#Preview {
    SampleConversationDeck(items: SampleConversation.randomBatch(excluding: [])) { _, _ in }
}
#endif
