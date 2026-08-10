import Foundation
import MatrixRustSDK
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "CallMembershipState")

///publishes crux's state in the room
enum CallMembershipState {
    static let eventType = "org.matrix.msc3401.call.member"

    /// alias is the room name, focusUrl is the url of the focus (in this case, the SFU url)
    static func join(room: Room, userId: String, deviceId: String, alias: String, focusUrl: String) async {
        let content: [String: Any] = [
            "application": "m.call",
            "call_id": "",
            "scope": "m.room",
            "device_id": deviceId,
            "expires": 14_400_000, // 4 hours; no periodic refresh yet, see native-livekit-call memory
            "focus_active": ["type": "livekit", "focus_selection": "oldest_membership"],
            "foci_preferred": [["type": "livekit", "livekit_alias": alias, "livekit_service_url": focusUrl]]
        ]
        await send(room: room, userId: userId, content: content)
    }

    static func leave(room: Room, userId: String) async {
        await send(room: room, userId: userId, content: [:])
    }

    private static func send(room: Room, userId: String, content: [String: Any]) async {
        guard let data = try? JSONSerialization.data(withJSONObject: content, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else {
            logger.error("Failed to encode call.member content")
            return
        }
        do {
            _ = try await room.sendStateEventRaw(eventType: eventType, stateKey: userId, content: json)
        } catch {
            logger.error("Failed to send call.member state: \(error.localizedDescription, privacy: .public)")
        }
    }
}
