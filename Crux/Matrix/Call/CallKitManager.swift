import AVFoundation
import CallKit
import LiveKit
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "CallKit")

///report calls to callkit
@MainActor
final class CallKitManager: NSObject {
    static let shared = CallKitManager()

    private let provider: CXProvider
    private let callController = CXCallController()
    private(set) var activeCallUUID: UUID?
    
    
    private(set) var isAudioSessionActive = false
    private weak var viewModel: CallViewModel?

    override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    
    func reportOutgoingCall(roomName: String, hasVideo: Bool, viewModel: CallViewModel) {
        let uuid = UUID()
        activeCallUUID = uuid
        isAudioSessionActive = false
        self.viewModel = viewModel

        let handle = CXHandle(type: .generic, value: roomName)
        let startCallAction = CXStartCallAction(call: uuid, handle: handle)
        startCallAction.isVideo = hasVideo

        callController.request(CXTransaction(action: startCallAction)) { error in
            if let error {
                logger.error("CXStartCallAction failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

   ///from connecting to connected
    func reportConnected() {
        guard let uuid = activeCallUUID else { return }
        provider.reportOutgoingCall(with: uuid, connectedAt: nil)
    }

    ///report call is ended — can be called multiple times safely
    func reportEnded(reason: CXCallEndedReason = .remoteEnded) {
        guard let uuid = activeCallUUID else { return }
        activeCallUUID = nil
        viewModel = nil
        provider.reportCall(with: uuid, endedAt: nil, reason: reason)
    }

    ///callkit end call calls this (use report ended for forced hangup or something)
    func endCall() {
        guard let uuid = activeCallUUID else { return }
        callController.request(CXTransaction(action: CXEndCallAction(call: uuid))) { error in
            if let error {
                logger.error("CXEndCallAction failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func setMuted(_ muted: Bool) {
        guard let uuid = activeCallUUID else { return }
        callController.request(CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: muted))) { error in
            if let error {
                logger.error("CXSetMutedCallAction failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension CallKitManager: CXProviderDelegate {
    func providerDidReset(_ provider: CXProvider) {
        activeCallUUID = nil
        let viewModel = viewModel
        self.viewModel = nil
        Task { @MainActor in await viewModel?.leaveCall() }
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        let viewModel = viewModel
        Task { @MainActor in
            await viewModel?.leaveCall()
            action.fulfill()
        }
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        viewModel?.setMuted(action.isMuted)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        logger.info("CallKit activated the audio session")
        isAudioSessionActive = true
        do {
            try AudioManager.shared.setEngineAvailability(.default)
        } catch {
            logger.error("Couldn't re-enable the audio engine after CallKit activation: \(error.localizedDescription, privacy: .public)")
        }
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        logger.info("CallKit deactivated the audio session")
        isAudioSessionActive = false
        try? AudioManager.shared.setEngineAvailability(.none)
    }
}
