import Foundation
import MatrixRustSDK
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "CallNotifyEvent")

/// send the call notification event into the timeline when a call starts
enum CallNotifyEvent {
    private static let eventType = "org.matrix.msc4075.rtc.notification"

    ///mentions every other user so it goes through correctly
    static func send(room: Room, otherUserIds: [String], hasVideo: Bool) async {
        guard !otherUserIds.isEmpty else { return }
        let content: [String: Any] = [
            "sender_ts": Int(Date().timeIntervalSince1970 * 1000),
            "lifetime": 30_000,
            "m.mentions": ["user_ids": otherUserIds],
            "notification_type": "ring",
            "m.call.intent": hasVideo ? "video" : "audio"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: content),
              let json = String(data: data, encoding: .utf8)
        else { return }

        do {
            try await room.sendRaw(eventType: eventType, content: json)
        } catch {
            logger.error("Failed to send call-notify event: \(error.localizedDescription, privacy: .public)")
        }
    }
}
