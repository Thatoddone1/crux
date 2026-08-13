//
//  NotificationService.swift
//  CruxNSE
//

import MatrixRustSDK
import UserNotifications
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "NotificationService")

/// Decrypts an incoming push and replaces the placeholder the gateway sent.
final class NotificationService: UNNotificationServiceExtension {
    private let lock = NSLock()
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var badge: NSNumber?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        lock.withLock {
            self.contentHandler = contentHandler
            self.badge = request.content.badge
        }

        let userInfo = request.content.userInfo
        guard let roomId = userInfo[AppConfiguration.Push.roomIdKey] as? String,
              let eventId = userInfo[AppConfiguration.Push.eventIdKey] as? String else {
            return deliver(request.content)
        }

        Task {
            deliver(await content(roomId: roomId, eventId: eventId, badge: request.content.badge))
        }
    }


    override func serviceExtensionTimeWillExpire() {
        deliver(nil)
    }

    private func content(roomId: String, eventId: String, badge: NSNumber?) async -> UNNotificationContent? {
        let result: (status: NotificationStatus, client: Client)
        do {
            result = try await NotificationSession.shared.notification(roomId: roomId, eventId: eventId)
        } catch {
            logger.error("Couldn't fetch notification for \(eventId, privacy: .public) in \(roomId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }

        switch result.status {
        case .event(let item):
            return await NotificationContentBuilder.content(for: item,
                                                            roomId: roomId,
                                                            eventId: eventId,
                                                            badge: badge,
                                                            client: result.client)
        // Muted by a push rule, sent by an ignored user, or since deleted.
        case .eventFilteredOut, .eventRedacted:
            return nil
        case .eventNotFound:
            logger.info("Event not found (likely superseded): \(eventId, privacy: .public) in \(roomId, privacy: .public)")
            return nil
        }
    }


    private func deliver(_ content: UNNotificationContent?) {
        let (handler, badge) = lock.withLock {
            defer { contentHandler = nil }
            return (contentHandler, self.badge)
        }
        handler?(content ?? NotificationContentBuilder.suppressed(badge: badge))
    }
}
