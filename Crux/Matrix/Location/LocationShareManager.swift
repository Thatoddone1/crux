//
//  LocationShareManager.swift
//  Crux
//

import CoreLocation
import Foundation
import MatrixRustSDK
import os

private let logger = Logger(subsystem: "me.joshuarocks.crux", category: "LocationShareManager")

/// Owns this device's outgoing live-location shares.
@Observable
@MainActor
final class LocationShareManager {
    struct ActiveShare {
        let roomId: String
        let beaconId: String
        let expiresAt: Date
    }

    private(set) var activeShares: [String: ActiveShare] = [:]
    /// The most recent send/start failure, surfaced to the room screen. Cleared on
    /// the next successful send.
    private(set) var lastSendError: String?

    private let session: UserSession
    private let locationManager = CLLocationManager()
    private var bridge: LocationManagerBridge?
    private var expiryTasks: [String: Task<Void, Never>] = [:]
    private var lastSentAt: [String: Date] = [:]
    private var authContinuation: CheckedContinuation<Void, Never>?
    private var oneShotContinuation: CheckedContinuation<CLLocation, Error>?

    init(session: UserSession) {
        self.session = session
        let bridge = LocationManagerBridge(
            onLocation: { [weak self] location in
                Task { @MainActor in
                    self?.resolveOneShot(.success(location))
                    self?.broadcast(location)
                }
            },
            onAuthorizationChange: { [weak self] status in
                Task { @MainActor in self?.handleAuthorizationChange(status) }
            },
            onFailure: { [weak self] error in
                Task { @MainActor in
                    self?.resolveOneShot(.failure(error))
                    self?.handleLocationFailure(error)
                }
            }
        )
        self.bridge = bridge
        locationManager.delegate = bridge
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func isSharing(roomId: String) -> Bool { activeShares[roomId] != nil }

    /// A single current fix, for a one-time location pin rather than a live share.
    func currentLocation() async throws -> CLLocationCoordinate2D {
        try await requestAuthorizationIfNeeded()
        let location = try await withCheckedThrowingContinuation { continuation in
            oneShotContinuation = continuation
            locationManager.requestLocation()
        }
        return location.coordinate
    }

    private func resolveOneShot(_ result: Result<CLLocation, Error>) {
        guard let continuation = oneShotContinuation else { return }
        oneShotContinuation = nil
        continuation.resume(with: result)
    }

    /// Starts sharing this device's location into `roomId` for `duration`. Requests
    /// location permission the first time it's called.
    func startSharing(roomId: String, duration: TimeInterval) async throws {
        try await requestAuthorizationIfNeeded()
        logger.info("Authorization ok (\(String(describing: self.locationManager.authorizationStatus), privacy: .public)) — starting beacon in \(roomId, privacy: .public)")
        let room = try session.room(id: roomId)
        let beaconId = try await room.startLiveLocationShare(durationMillis: UInt64(duration * 1000))
        logger.info("beacon_info sent, id \(beaconId, privacy: .public)")
        let share = ActiveShare(roomId: roomId, beaconId: beaconId, expiresAt: Date().addingTimeInterval(duration))
        activeShares[roomId] = share
        lastSendError = nil
        scheduleExpiry(for: share)
        updateTrackingState()
        logger.info("CLLocationManager tracking state: updating=\(self.locationManager.location != nil, privacy: .public)")
    }

    /// Stops sharing into `roomId`, if a share is active there.
    func stopSharing(roomId: String) async {
        guard activeShares[roomId] != nil else { return }
        activeShares[roomId] = nil
        expiryTasks[roomId]?.cancel()
        expiryTasks[roomId] = nil
        lastSentAt[roomId] = nil
        updateTrackingState()

        guard let room = try? session.room(id: roomId) else { return }
        do {
            try await room.stopLiveLocationShare()
        } catch LiveLocationError.NotLive {
            // Already expired server-side.
        } catch {
            logger.error("Failed to stop live location share in \(roomId, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func scheduleExpiry(for share: ActiveShare) {
        expiryTasks[share.roomId]?.cancel()
        let delay = max(share.expiresAt.timeIntervalSinceNow, 0)
        expiryTasks[share.roomId] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.expire(roomId: share.roomId)
        }
    }

    private func expire(roomId: String) {
        guard activeShares[roomId] != nil else { return }
        activeShares[roomId] = nil
        expiryTasks[roomId] = nil
        lastSentAt[roomId] = nil
        updateTrackingState()
    }

    private func broadcast(_ location: CLLocation) {
        logger.info("CL update: \(location.coordinate.latitude, privacy: .public),\(location.coordinate.longitude, privacy: .public) ±\(location.horizontalAccuracy, privacy: .public)m, \(self.activeShares.count, privacy: .public) active share(s)")
        guard !activeShares.isEmpty else { return }
        let geoUri = GeoURI.string(for: location.coordinate, accuracy: location.horizontalAccuracy)
        let interval = AppConfiguration.Location.minimumInterval
        for roomId in activeShares.keys {
            if let last = lastSentAt[roomId], Date().timeIntervalSince(last) < interval { continue }
            lastSentAt[roomId] = Date()
            send(geoUri: geoUri, to: roomId)
        }
    }

    /// `retriesLeft` hedges against a real but narrow race: `startLiveLocationShare`
    /// can resolve slightly before the SDK's own local state has caught up with the
    /// beacon_info it just sent, so the very first send can see a stale "not live"
    /// view and fail even though the share is genuinely active.
    private func send(geoUri: String, to roomId: String, retriesLeft: Int = 2) {
        Task { [weak self] in
            guard let self, let room = try? self.session.room(id: roomId) else { return }
            do {
                try await room.sendLiveLocation(geoUri: geoUri)
                logger.info("Sent live location to \(roomId, privacy: .public)")
                await MainActor.run { self.lastSendError = nil }
            } catch LiveLocationError.NotLive {
                if retriesLeft > 0 {
                    logger.warning("sendLiveLocation saw NotLive in \(roomId, privacy: .public) — retrying (\(retriesLeft, privacy: .public) left)")
                    try? await Task.sleep(for: .seconds(2))
                    await MainActor.run { self.send(geoUri: geoUri, to: roomId, retriesLeft: retriesLeft - 1) }
                } else {
                    logger.error("sendLiveLocation gave up on \(roomId, privacy: .public): share is not live")
                    await MainActor.run {
                        self.lastSendError = "Location sharing stopped unexpectedly — the server no longer considers it live."
                        self.expire(roomId: roomId)
                    }
                }
            } catch {
                logger.error("Failed to send live location to \(roomId, privacy: .public): \(error.localizedDescription, privacy: .public)")
                await MainActor.run { self.lastSendError = "Couldn't send your location: \(error.localizedDescription)" }
            }
        }
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        logger.info("Authorization changed: \(String(describing: status), privacy: .public)")
        updateTrackingState()
        guard let continuation = authContinuation, status != .notDetermined else { return }
        authContinuation = nil
        continuation.resume()
    }

    private func handleLocationFailure(_ error: Error) {
        logger.error("CLLocationManager failed: \(error.localizedDescription, privacy: .public)")
    }

    /// Requests "when in use" location access if we haven't asked yet, then makes a
    /// non-blocking bid for "always" so sharing can keep going in the background —
    /// iOS shows that upgrade prompt on its own schedule, so we don't wait on it.
    private func requestAuthorizationIfNeeded() async throws {
        let status = locationManager.authorizationStatus
        if status == .denied || status == .restricted {
            throw LocationShareError.authorizationDenied
        }
        if status == .notDetermined {
            await withCheckedContinuation { continuation in
                authContinuation = continuation
                locationManager.requestWhenInUseAuthorization()
            }
        }

        switch locationManager.authorizationStatus {
        case .authorizedAlways:
            break
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            throw LocationShareError.authorizationDenied
        }
    }

    private func updateTrackingState() {
        guard !activeShares.isEmpty else {
            locationManager.stopUpdatingLocation()
            locationManager.allowsBackgroundLocationUpdates = false
            return
        }
        // Re-read on every (re)start, rather than caching it, so a change in
        // Settings takes effect the next time sharing starts without needing a
        // relaunch. Beyond this, `lastSentAt` throttles further so a GPS
        // reacquisition burst doesn't hammer the homeserver.
        locationManager.distanceFilter = AppConfiguration.Location.distanceFilter
        locationManager.allowsBackgroundLocationUpdates = locationManager.authorizationStatus == .authorizedAlways
        locationManager.startUpdatingLocation()
    }
}

enum LocationShareError: LocalizedError {
    case authorizationDenied

    var errorDescription: String? {
        switch self {
        case .authorizationDenied: "Crux needs permission to access your location to share it. Check Settings."
        }
    }
}

/// Forwards CLLocationManager's delegate callbacks (an arbitrary internal thread) to the manager.
private nonisolated final class LocationManagerBridge: NSObject, CLLocationManagerDelegate {
    private let onLocation: @Sendable (CLLocation) -> Void
    private let onAuthorizationChange: @Sendable (CLAuthorizationStatus) -> Void
    private let onFailure: @Sendable (Error) -> Void

    init(onLocation: @escaping @Sendable (CLLocation) -> Void,
         onAuthorizationChange: @escaping @Sendable (CLAuthorizationStatus) -> Void,
         onFailure: @escaping @Sendable (Error) -> Void) {
        self.onLocation = onLocation
        self.onAuthorizationChange = onAuthorizationChange
        self.onFailure = onFailure
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        onLocation(location)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onFailure(error)
    }
}
