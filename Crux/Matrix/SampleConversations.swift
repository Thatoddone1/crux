//
//  SampleConversations.swift
//  Crux
//
//
// Sample conversations for ranking

import Foundation

struct SampleConversation: Identifiable {
    var id: String { transcript }
    let transcript: String
}

extension SampleConversation {
    static func randomBatch(excluding rated: Set<String>, count: Int = 10) -> [SampleConversation] {
        all.filter { !rated.contains($0) }.shuffled().prefix(count).map(SampleConversation.init)
    }

    static let all: [String] = [
        // A few clear anchors, kept small — enough to calibrate the ends of
        // the scale without dominating the batch.
        "Call me right now, it's an emergency",
        "Server is completely down in production, customers are affected",
        "Thanks, got it sorted",
        "Verification code: 481203",

        // Work after-hours boundary — same ask, escalating framing
        "Sorry to bug you outside work — got a sec to look at something?",
        "Boss just texted asking if you can hop on a quick call tonight",
        "Can you send over that file when you get a chance, no rush",
        "Team's doing a postmortem on today's incident, wants your take",
        "Saw your message from earlier, just checking you got it",

        // Social plans — graduated commitment
        "Might be 10 minutes late, traffic's weird",
        "Actually not gonna be able to make it tonight, sorry",
        "Can we push dinner to next week instead?",
        "Kind of thinking of skipping the party, not really feeling it",
        "Everyone's already here, you coming or not?",

        // Check-ins with no stated reason
        "You've been quiet today, everything okay?",
        "Haven't heard from you since this morning",
        "Mom asked if you're still coming Sunday",
        "Did you end up calling the insurance company?",
        "Kids are asking when you'll be home",

        // Money and favors — graduated stakes
        "Hey, can you Venmo me for dinner whenever",
        "Rent's due tomorrow, did you send your half yet?",
        "Bank flagged a charge on the account, wanted to check with you",
        "Can I borrow your car this weekend?",
        "That check I wrote you — did it clear okay?",

        // Health-adjacent, ambiguous severity
        "Not feeling great today, might skip the gym",
        "Doctor wants to run one more test, probably nothing",
        "Head's been hurting since yesterday, weird",
        "Started the new medication, feeling a little off",
        "Vet said the results looked fine, follow-up in a month",

        // Relationship / emotional tone, deliberately vague
        "We should talk about something, whenever you're free",
        "That thing you said earlier is still on my mind",
        "Kind of surprised I didn't hear from you today",
        "No worries either way, just checking if we're still on",
        "You okay? You seemed off earlier",

        // Work deadlines, graduated pressure, none screaming "urgent"
        "Whenever you get a chance, take a look at the doc",
        "Would be great to get your notes before end of week",
        "Manager's asking about the status update",
        "Client emailed again about the delay",
        "Heads up, the deadline moved up",

        // Group chat — relevant vs. background noise, same register
        "Anyone free to grab lunch?",
        "Reminder: potluck signup closes tonight",
        "Does anyone have the link to the shared doc?",
        "Can someone cover my shift Thursday?",
        "New pinned message in the group, take a look when you can",

        // Small talk that might matter more than it reads
        "Saw something today that reminded me of you",
        "Been meaning to tell you something, not a big deal",
        "Random thought — are we still good for the trip?",
        "Just thinking about our conversation from last week",
        "Hope everything's going okay on your end",

        // Logistics that could be nothing or could cascade
        "Landlord wants to schedule an inspection sometime this week",
        "Flight's showing a gate change, nothing else yet",
        "School emailed about a schedule change next week",
        "Neighbor mentioned they saw someone near your car",
        "Package says delivered but I don't see it anywhere",
    ]
}
