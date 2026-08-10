import Foundation
import MatrixRustSDK
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "CallEncryption")

/// Exchanges per-participant LiveKit frame-encryption keys over Matrix to-device
/// messages (`io.element.call.encryption_keys`)
/// the rust sdk doesn't actually allow sending to-device messages as far as I can tell, so we sort of have to impersonate the element call widget that would normally do this
final class CallEncryptionKeyExchange: @unchecked Sendable {
    private let widgetId = UUID().uuidString
    private let room: Room
    private let ownUserId: String
    private let ownDeviceId: String

    private var driver: WidgetDriver?
    private var handle: WidgetDriverHandle?
    private var recvTask: Task<Void, Never>?
    private var driverTask: Task<Void, Never>?

    ///lock the response FROM the widget requests, to show errors and stuff
    private let responseLock = NSLock()
    private var pendingResponses: [String: CheckedContinuation<[String: Any], Never>] = [:]

    /// (senderUserId, senderDeviceId, base64Key, keyIndex)
    var onKeyReceived: (@Sendable (String, String, String, Int) -> Void)?

    init(room: Room, ownUserId: String, ownDeviceId: String) throws {
        self.room = room
        self.ownUserId = ownUserId
        self.ownDeviceId = ownDeviceId

        let props = VirtualElementCallWidgetProperties(
            elementCallUrl: "https://call.element.io",
            widgetId: widgetId,
            parentUrl: nil,
            fontScale: nil,
            font: nil,
            encryption: .perParticipantKeys,
            posthogUserId: nil,
            posthogApiHost: nil,
            posthogApiKey: nil,
            rageshakeSubmitUrl: nil,
            sentryDsn: nil,
            sentryEnvironment: nil
        )
        let config = VirtualElementCallWidgetConfig(
            intent: .joinExisting,
            skipLobby: true,
            header: nil,
            hideHeader: true,
            preload: nil,
            appPrompt: false,
            confineToRoom: true,
            hideScreensharing: nil,
            controlledAudioDevices: true,
            sendNotificationType: nil
        )

        let settings = try newVirtualElementCallWidget(props: props, config: config)
        let driverAndHandle = try makeWidgetDriver(settings: settings)
        driver = driverAndHandle.driver
        handle = driverAndHandle.handle
    }

    func start() {
        guard let driver, let handle else { return }
        let roomRef = room

        driverTask = Task {
            await driver.run(room: roomRef, capabilitiesProvider: GrantAllCapabilities())
            logger.warning("Widget driver run() returned — encryption key exchange is now dead")
        }
        recvTask = Task { [weak self] in
            await self?.recvLoop(handle: handle)
        }
        Task {
            let response = await sendRequest(action: "content_loaded", data: [:])
            logger.info("content_loaded -> \(String(describing: response), privacy: .public)")
        }
    }

    func stop() {
        recvTask?.cancel()
        driverTask?.cancel()
        recvTask = nil
        driverTask = nil
        responseLock.withLock {
            for (_, continuation) in pendingResponses { continuation.resume(returning: [:]) }
            pendingResponses.removeAll()
        }
    }

    /// Sends our current key to a set of other participants
    func sendKey(_ base64Key: String, index: Int, to targets: [(userId: String, deviceId: String)]) async {
        guard !targets.isEmpty else { return }

        var messages: [String: [String: [String: Any]]] = [:]
        for target in targets {
            let content: [String: Any] = [
                "keys": ["index": index, "key": base64Key],
                "room_id": room.id(),
                "member": ["claimed_device_id": ownDeviceId, "id": "\(ownUserId):\(ownDeviceId)"],
                "session": ["call_id": "", "application": "m.call", "scope": "m.room"],
                "sent_ts": Int(Date().timeIntervalSince1970 * 1000)
            ]
            messages[target.userId, default: [:]][target.deviceId] = content
        }

        let response = await sendRequest(action: "send_to_device", data: [
            "type": "io.element.call.encryption_keys",
            "encrypted": true,
            "messages": messages
        ])
        if let error = response["error"] {
            logger.error("send_to_device rejected for \(targets.map(\.userId), privacy: .public): \(String(describing: error), privacy: .public)")
        } else if let failures = response["failures"] as? [String: Any], !failures.isEmpty {
            logger.error("send_to_device partial failure: \(String(describing: failures), privacy: .public)")
        } else {
            logger.info("Sent key to \(targets.map { "\($0.userId):\($0.deviceId)" }, privacy: .public)")
        }
    }

    private func recvLoop(handle: WidgetDriverHandle) async {
        while !Task.isCancelled {
            guard let raw = await handle.recv(), let data = raw.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { break }

            guard let api = msg["api"] as? String else { continue }

            if api == "fromWidget" {
                // The driver's reply to one of our own `sendRequest` calls.
                guard let requestId = msg["requestId"] as? String else { continue }
                let continuation = responseLock.withLock { pendingResponses.removeValue(forKey: requestId) }
                continuation?.resume(returning: (msg["response"] as? [String: Any]) ?? [:])
                continue
            }

            guard api == "toWidget", let action = msg["action"] as? String else { continue }

            var responseBody: [String: Any] = [:]
            switch action {
            case "capabilities":
                responseBody = ["capabilities": [
                    "org.matrix.msc3819.send.to_device:io.element.call.encryption_keys",
                    "org.matrix.msc3819.receive.to_device:io.element.call.encryption_keys"
                ]]
            case "supported_api_versions":
                responseBody = ["supported_versions": ["0.0.1", "0.0.2"]]
            case "notify_capabilities":
                logger.info("Capabilities granted: \(String(describing: msg["data"]), privacy: .public)")
            case "send_to_device":
                handleIncomingToDevice(msg["data"] as? [String: Any])
            default:
                break
            }

            var reply = msg
            reply["response"] = responseBody
            if let outData = try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys]),
               let outString = String(data: outData, encoding: .utf8) {
                _ = await handle.send(msg: outString)
            }
        }
    }

    private func handleIncomingToDevice(_ data: [String: Any]?) {
        guard let data else {
            logger.error("Incoming send_to_device toWidget message had no data")
            return
        }
        guard data["type"] as? String == "io.element.call.encryption_keys" else { return }
        guard let sender = data["sender"] as? String,
              let content = data["content"] as? [String: Any],
              let keys = content["keys"] as? [String: Any],
              let key = keys["key"] as? String,
              let index = keys["index"] as? Int,
              let member = content["member"] as? [String: Any],
              let claimedDeviceId = member["claimed_device_id"] as? String
        else {
            logger.error("Malformed encryption_keys to-device event: \(String(describing: data), privacy: .public)")
            return
        }

        logger.info("Received key from \(sender, privacy: .public):\(claimedDeviceId, privacy: .public) index \(index)")
        onKeyReceived?(sender, claimedDeviceId, key, index)
    }

    @discardableResult
    private func sendRequest(action: String, data: [String: Any]) async -> [String: Any] {
        guard let handle else { return [:] }
        let requestId = UUID().uuidString
        let msg: [String: Any] = [
            "api": "fromWidget",
            "widgetId": widgetId,
            "requestId": requestId,
            "action": action,
            "data": data
        ]
        guard let outData = try? JSONSerialization.data(withJSONObject: msg, options: [.sortedKeys]),
              let outString = String(data: outData, encoding: .utf8)
        else { return [:] }

        return await withCheckedContinuation { continuation in
            responseLock.withLock { pendingResponses[requestId] = continuation }
            Task {
                _ = await handle.send(msg: outString)
            }
        }
    }
}

/// We *are* the client, so there's no user to prompt — grant whatever the driver asks to confirm.
private final class GrantAllCapabilities: WidgetCapabilitiesProvider, @unchecked Sendable {
    func acquireCapabilities(capabilities: WidgetCapabilities) -> WidgetCapabilities {
        capabilities
    }
}
