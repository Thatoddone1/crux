//
//  NotificationContentBuilder.swift
//  CruxNSE
//

import Intents
import MatrixRustSDK
import UIKit
import UserNotifications
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "NotificationContentBuilder")

/// Turns a decrypted `NotificationItem` into the notification iOS shows.
enum NotificationContentBuilder {
    static func suppressed(badge: NSNumber? = nil) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.badge = badge
        return content
    }

    
    private static func locationUpdate(roomId: String, badge: NSNumber?) async -> UNNotificationContent {
        let center = UNUserNotificationCenter.current()
        let stale = await center.deliveredNotifications().filter {
            $0.request.content.categoryIdentifier == AppConfiguration.Push.locationCategory
                && $0.request.content.userInfo[AppConfiguration.Push.roomIdKey] as? String == roomId
        }
        center.removeDeliveredNotifications(withIdentifiers: stale.map(\.request.identifier))

        let content = UNMutableNotificationContent()
        content.title = "Live location"
        content.body = "Position updated"
        content.badge = badge
        content.sound = nil
        content.interruptionLevel = .passive
        content.threadIdentifier = roomId
        content.categoryIdentifier = AppConfiguration.Push.locationCategory
        content.userInfo = [AppConfiguration.Push.roomIdKey: roomId]
        return content
    }

    static func content(for item: NotificationItem,
                        roomId: String,
                        eventId: String,
                        badge: NSNumber?,
                        client: Client) async -> UNNotificationContent {
        if isBeaconEvent(item) {
            return await locationUpdate(roomId: roomId, badge: badge)
        }

        if let call = incomingCall(in: item) {
            return await callContent(call, item: item, roomId: roomId, eventId: eventId, client: client)
        }

        let content = UNMutableNotificationContent()
        let senderName = item.senderInfo.displayName ?? senderId(of: item)

        content.title = senderName
        // In a DM the room name is just the sender again.
        if !item.roomInfo.isDm {
            content.subtitle = item.roomInfo.displayName
        }
        content.body = body(of: item)
        content.badge = badge
        content.sound = item.isNoisy == true ? .default : nil
        let breakThroughFocus = item.hasMention == true && AppConfiguration.Push.timeSensitiveMentions
        content.interruptionLevel = breakThroughFocus ? .timeSensitive : .active
        
        content.threadIdentifier = roomId
        content.categoryIdentifier = AppConfiguration.Push.messageCategory
        content.userInfo = [AppConfiguration.Push.roomIdKey: roomId,
                            AppConfiguration.Push.eventIdKey: eventId]

        let avatar = await avatar(for: item, client: client)
        return (try? await communicationContent(content,
                                                item: item,
                                                roomId: roomId,
                                                senderName: senderName,
                                                avatar: avatar)) ?? content
    }


    private static func communicationContent(_ content: UNMutableNotificationContent,
                                             item: NotificationItem,
                                             roomId: String,
                                             senderName: String,
                                             avatar: INImage?) async throws -> UNNotificationContent {
        let senderId = senderId(of: item)
        let sender = INPerson(personHandle: INPersonHandle(value: senderId, type: .unknown),
                              nameComponents: nil,
                              displayName: senderName,
                              image: avatar,
                              contactIdentifier: nil,
                              customIdentifier: senderId)

        let groupName = item.roomInfo.isDm ? nil : INSpeakableString(spokenPhrase: item.roomInfo.displayName)
        let intent = INSendMessageIntent(recipients: nil,
                                         outgoingMessageType: .outgoingMessageText,
                                         content: nil,
                                         speakableGroupName: groupName,
                                         conversationIdentifier: roomId,
                                         serviceName: nil,
                                         sender: sender,
                                         attachments: nil)
        if groupName != nil, let avatar {
            intent.setImage(avatar, forParameterNamed: \.speakableGroupName)
        }

        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        try await interaction.donate()

        return try content.updating(from: intent)
    }

    /// Built from data rather than a URL — URL-backed images fail inside an
    /// extension's sandbox.
    private static func avatar(for item: NotificationItem, client: Client) async -> INImage? {
        guard let url = item.senderInfo.avatarUrl ?? item.roomInfo.avatarUrl,
              let image = await MediaLoader.shared.avatar(for: url, client: client, pixelSize: 128),
              let data = image.pngData() else { return nil }
        return INImage(imageData: data)
    }

    // MARK: - Calls

    private struct IncomingCall {
        let notificationType: RtcNotificationType
        let intent: RtcCallIntent?
    }

    
    private static func incomingCall(in item: NotificationItem) -> IncomingCall? {
        guard case .timeline(let event) = item.event,
              case .messageLike(let messageContent)? = try? event.content(),
              case .rtcNotification(let notificationType, _, let callIntent) = messageContent
        else { return nil }
        return IncomingCall(notificationType: notificationType, intent: callIntent)
    }

    private static func callContent(_ call: IncomingCall,
                                    item: NotificationItem,
                                    roomId: String,
                                    eventId: String,
                                    client: Client) async -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        let callerName = item.senderInfo.displayName ?? senderId(of: item)
        let hasVideo = call.intent != .audio

        content.title = "\(callerName) is calling"
        if !item.roomInfo.isDm {
            content.subtitle = item.roomInfo.displayName
        }
        content.body = hasVideo ? "Video call" : "Audio call"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.threadIdentifier = roomId
        content.categoryIdentifier = AppConfiguration.Push.callCategory
        content.userInfo = [AppConfiguration.Push.roomIdKey: roomId,
                            AppConfiguration.Push.eventIdKey: eventId]

        if let attachment = await avatarAttachment(for: item, client: client) {
            content.attachments = [attachment]
        }

        logger.info("Built call notification for event \(eventId, privacy: .public) in room \(roomId, privacy: .public)")

        return content
    }

    private static func avatarAttachment(for item: NotificationItem, client: Client) async -> UNNotificationAttachment? {
        guard let url = item.senderInfo.avatarUrl,
              let image = await MediaLoader.shared.avatar(for: url, client: client, pixelSize: 128),
              let data = image.pngData()
        else { return nil }

        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        do {
            try data.write(to: fileURL)
            return try UNNotificationAttachment(identifier: "avatar", url: fileURL, options: nil)
        } catch {
            logger.error("Couldn't attach caller avatar: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }


    private static func isBeaconEvent(_ item: NotificationItem) -> Bool {
        guard let data = item.rawEvent.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return false }
        return ["org.matrix.msc3672.beacon_info", "org.matrix.msc3672.beacon",
                "m.beacon_info", "m.beacon"].contains(type)
    }

    private static func senderId(of item: NotificationItem) -> String {
        switch item.event {
        case .invite(let sender): sender
        case .timeline(let event): event.senderId()
        }
    }

    private static func body(of item: NotificationItem) -> String {
        switch item.event {
        case .invite:
            return "Invited you to \(item.roomInfo.displayName)"
        case .timeline(let event):
            guard case .messageLike(let content)? = try? event.content() else { return "Sent a message" }
            switch content {
            case .roomMessage(let messageType, _): return body(of: messageType)
            case .poll(let question): return question
            case .sticker: return "Sent a sticker"
            default: return "Sent a message"
            }
        }
    }

    private static func body(of messageType: MessageType) -> String {
        switch messageType {
        case .text(let content): content.body
        case .notice(let content): content.body
        case .emote(let content): content.body
        case .image: "Sent a photo"
        case .video: "Sent a video"
        case .audio: "Sent an audio message"
        case .file: "Sent a file"
        case .gallery: "Sent photos"
        case .location: "Shared a location"
        case .other(_, let body): body
        }
    }
}
