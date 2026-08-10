import CallKit
import Foundation
import LiveKit
import MatrixRustSDK
import Security
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "CallViewModel")

@Observable
@MainActor
final class CallViewModel {
    let session: UserSession
    var liveKitRoom: LiveKit.Room?
    var isConnected: Bool = false
    ///true while the call window should be showing regardless of if the call is actually working
    var isPresenting: Bool = false
    var error: Error?
    var isMuted: Bool = false
    var isVideoOff: Bool = false
    var activeRoomId: String? { isPresenting ? matrixRoomId : nil }

    private var joinTask: Task<Void, Never>?
    private var matrixRoomId = ""

    // Per-participant frame encryption (for encyrpted rooms)
    private var keyExchange: CallEncryptionKeyExchange?
    private var keyProvider: BaseKeyProvider?
    private var ownKeyData: Data?
    private var roomDelegate: CallRoomDelegateBridge?

    init(session: UserSession) {
        self.session = session
    }

    func joinCall(roomId: String) {
        joinTask?.cancel()
        error = nil
        isPresenting = true
        matrixRoomId = roomId

        let start = Date()
        joinTask = Task {
            do {
                let matrixRoom = try session.room(id: roomId)
                let isEncrypted = (try? await matrixRoom.isEncrypted()) ?? false
                let deviceId = try session.client.deviceId()
                let userId = session.userId

                let isFirstToJoin = (try? await matrixRoom.roomInfo().hasRoomCall) != true

                logger.info("Joining \(roomId, privacy: .public): fetching LiveKit credentials (encrypted=\(isEncrypted, privacy: .public))")
                let fetcher = LiveKitCredentialFetcher(client: session.client, deviceId: deviceId)
                let creds = try await fetcher.fetchCredentials(roomId: roomId)
                logger.info("Got credentials after \(Date().timeIntervalSince(start), privacy: .public)s, connecting to \(creds.url, privacy: .public)")

               // announce ourselfs
                Task {
                    await CallMembershipState.join(room: matrixRoom, userId: userId, deviceId: deviceId,
                                                   alias: roomId, focusUrl: creds.focusUrl)
                }
                if isFirstToJoin {
                    Task {
                        let others = await Self.joinedMemberIds(of: matrixRoom, excluding: userId)
                        await CallNotifyEvent.send(room: matrixRoom, otherUserIds: others, hasVideo: true)
                    }
                }

                var roomOptions: RoomOptions?
                if isEncrypted {
                    roomOptions = try setUpEncryption(matrixRoom: matrixRoom, userId: userId, deviceId: deviceId)
                }

                let room = LiveKit.Room()
                let delegateBridge = CallRoomDelegateBridge { [weak self] participant in
                    Task { @MainActor in self?.sendKey(to: participant) }
                }
                room.add(delegate: delegateBridge)
                roomDelegate = delegateBridge

                // wait for callkit to activate audio engine
                try? AudioManager.shared.setEngineAvailability(.none)
                CallKitManager.shared.reportOutgoingCall(roomName: matrixRoom.displayName() ?? roomId,
                                                         hasVideo: true, viewModel: self)

                try await room.connect(url: creds.url, token: creds.jwt, roomOptions: roomOptions)
                logger.info("LiveKit connected after \(Date().timeIntervalSince(start), privacy: .public)s")
                CallKitManager.shared.reportConnected()

                // call kit **doesn't** start the audio session
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard let self, self.isConnected, !CallKitManager.shared.isAudioSessionActive else { return }
                    logger.error("CallKit never activated the audio session after 3s — forcing the audio engine on")
                    try? AudioManager.shared.setEngineAvailability(.default)
                }

                // unblcok ui
                self.liveKitRoom = room
                self.isConnected = true

                if isEncrypted {
                    for participant in room.remoteParticipants.values {
                        sendKey(to: participant)
                    }
                }

                do {
                    try await room.localParticipant.setMicrophone(enabled: true)
                    self.isMuted = false
                } catch {
                    logger.error("Couldn't enable microphone: \(error.localizedDescription, privacy: .public)")
                    self.isMuted = true
                }
                do {
                    try await room.localParticipant.setCamera(enabled: true)
                    self.isVideoOff = false
                } catch {
                    logger.error("Couldn't enable camera: \(error.localizedDescription, privacy: .public)")
                    self.isVideoOff = true
                }
            } catch is CancellationError {
                // Superseded by a newer join or the call was left before it connected.
                CallKitManager.shared.reportEnded()
            } catch {
                logger.error("Failed to join call: \(error.localizedDescription, privacy: .public)")
                self.error = error
                CallKitManager.shared.reportEnded(reason: .failed)
            }
        }
    }

    func leaveCall() async {
        joinTask?.cancel()
        joinTask = nil

        if CallActivityCenter.shared.alert?.roomId == matrixRoomId {
            CallActivityCenter.shared.dismiss()
        }

        if let room = liveKitRoom {
            await room.disconnect()
        }
        keyExchange?.stop()
        keyExchange = nil
        keyProvider = nil
        ownKeyData = nil
        roomDelegate = nil

        if let matrixRoom = try? session.room(id: matrixRoomId) {
            await CallMembershipState.leave(room: matrixRoom, userId: session.userId)
        }

        liveKitRoom = nil
        isConnected = false
        isPresenting = false
        isMuted = false
        isVideoOff = false
        error = nil
        CallKitManager.shared.reportEnded()
    }

    // MARK: - Controls

    // see the CallKitManager for where this is triggered from (if using callkit ui)
    func setMuted(_ muted: Bool) {
        isMuted = muted
        Task {
            do {
                try await liveKitRoom?.localParticipant.setMicrophone(enabled: !muted)
            } catch {
                logger.error("Couldn't set microphone state: \(error.localizedDescription, privacy: .public)")
                isMuted = !muted
            }
        }
    }

    // never triggered by callkit
    func toggleCamera() {
        let shouldEnable = isVideoOff
        isVideoOff.toggle()
        Task {
            do {
                try await liveKitRoom?.localParticipant.setCamera(enabled: shouldEnable)
            } catch {
                logger.error("Couldn't toggle camera: \(error.localizedDescription, privacy: .public)")
                isVideoOff = !shouldEnable
            }
        }
    }

    // MARK: - Encryption

    private func setUpEncryption(matrixRoom: MatrixRustSDK.Room, userId: String, deviceId: String) throws -> RoomOptions {
        let provider = BaseKeyProvider(options: KeyProviderOptions(
            sharedKey: false,
            ratchetWindowSize: 10,
            keyRingSize: 256,
            keyDerivationAlgorithm: .hkdf
        ))
        keyProvider = provider

        var keyData = Data(count: 32)
        let result = keyData.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard result == errSecSuccess else { throw CallError.keyGenerationFailed }
        ownKeyData = keyData
        provider.setKey(keyData: keyData, participantId: "\(userId):\(deviceId)", index: 0)

        let exchange = try CallEncryptionKeyExchange(room: matrixRoom, ownUserId: userId, ownDeviceId: deviceId)
        exchange.onKeyReceived = { [weak self] senderUserId, senderDeviceId, base64Key, index in
            Task { @MainActor in
                self?.applyReceivedKey(senderUserId: senderUserId, senderDeviceId: senderDeviceId,
                                       base64Key: base64Key, index: index)
            }
        }
        exchange.start()
        keyExchange = exchange

        return RoomOptions(encryptionOptions: EncryptionOptions(keyProvider: provider, encryptionType: .gcm))
    }

    private func sendKey(to participant: RemoteParticipant) {
        guard let keyData = ownKeyData, let exchange = keyExchange,
              let target = Self.parseIdentity(participant.identity?.stringValue)
        else { return }
        let base64Key = keyData.base64EncodedString()
        Task { await exchange.sendKey(base64Key, index: 0, to: [target]) }
    }

    private func applyReceivedKey(senderUserId: String, senderDeviceId: String, base64Key: String, index: Int) {
        guard let keyData = Data(base64Encoded: base64Key) else { return }
        keyProvider?.setKey(keyData: keyData, participantId: "\(senderUserId):\(senderDeviceId)", index: Int32(index))
    }

    private static func joinedMemberIds(of room: MatrixRustSDK.Room, excluding selfId: String) async -> [String] {
        guard let iterator = try? await room.membersNoSync(),
              let members = iterator.nextChunk(chunkSize: 500)
        else { return [] }
        return members.filter { $0.membership == .join && $0.userId != selfId }.map(\.userId)
    }

    // from livekit, userid is literally the mxid
    static func parseIdentity(_ identity: String?) -> (userId: String, deviceId: String)? {
        guard let identity, let lastColon = identity.lastIndex(of: ":") else { return nil }
        let userId = String(identity[..<lastColon])
        let deviceId = String(identity[identity.index(after: lastColon)...])
        guard !userId.isEmpty, !deviceId.isEmpty else { return nil }
        return (userId, deviceId)
    }
}

/// Forwards LiveKit's delegate callbacks (arbitrary internal queue) to the view model on the main actor.
private final class CallRoomDelegateBridge: RoomDelegate, @unchecked Sendable {
    private let onParticipantConnected: @Sendable (RemoteParticipant) -> Void

    init(onParticipantConnected: @escaping @Sendable (RemoteParticipant) -> Void) {
        self.onParticipantConnected = onParticipantConnected
    }

    func room(_ room: LiveKit.Room, participantDidConnect participant: RemoteParticipant) {
        onParticipantConnected(participant)
    }
}

enum CallError: LocalizedError {
    case keyGenerationFailed

    var errorDescription: String? {
        switch self {
        case .keyGenerationFailed: "Couldn't generate an encryption key."
        }
    }
}
