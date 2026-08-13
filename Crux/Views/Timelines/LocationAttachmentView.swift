//
//  LocationAttachmentView.swift
//  Crux
//

import MapKit
import MatrixRustSDK
import SwiftUI

/// map shown inline in timeline
struct LocationAttachmentView: View {
    let location: TimelineModel.LocationAttachment
    var liveShare: LiveLocationShare?
    var senderName: String
    var senderAvatarUrl: String?
    var maxHeight: CGFloat = 160
    var onTap: (() -> Void)? = nil

    @State private var position: MapCameraPosition = .automatic
    @AppStorage(Experiment.liveLocation.id, store: AppConfiguration.defaults)
    private var liveLocationEnabled = false
    // useful for when they stop so we can see the last place it was
    @State private var cachedCoordinate: CLLocationCoordinate2D?
    @State private var cachedUpdatedAt: Date?

    private var isLive: Bool { liveShare != nil }

    private var liveCoordinate: CLLocationCoordinate2D? {
        liveShare?.lastLocation.flatMap { GeoURI.coordinate(from: $0.location.geoUri) }
    }

    private var liveUpdatedAt: Date? {
        liveShare?.lastLocation.map { Date(timeIntervalSince1970: Double($0.ts) / 1000) }
    }

    private var coordinate: CLLocationCoordinate2D? {
        liveCoordinate ?? cachedCoordinate ?? location.lastKnownCoordinate
    }

    private var lastUpdated: Date? {
        liveUpdatedAt ?? cachedUpdatedAt ?? location.lastUpdated
    }

    /// Changes whenever the live position moves
    private var liveFixKey: String {
        guard let c = liveCoordinate, let t = liveUpdatedAt else { return "" }
        return "\(c.latitude),\(c.longitude),\(t.timeIntervalSince1970)"
    }

    var body: some View {
        Group {
            // A one-off pin is a plain message and always renders; only the live
            // share is experimental, so that's all the notice replaces.
            if !location.isStatic && !liveLocationEnabled {
                disabledRow
            } else if let coordinate {
                map(at: coordinate)
            } else if isLive {
                pendingRow
            } else {
                endedWithoutFixRow
            }
        }
        .padding(.horizontal, 12)
        .task(id: location.userId) {
            cachedCoordinate = nil
            cachedUpdatedAt = nil
        }
        .onChange(of: liveFixKey, initial: true) { _, _ in
            guard let liveCoordinate, let liveUpdatedAt else { return }
            cachedCoordinate = liveCoordinate
            cachedUpdatedAt = liveUpdatedAt
        }
    }

    private func map(at coordinate: CLLocationCoordinate2D) -> some View {
        Map(position: $position, interactionModes: []) {
            Annotation(senderName, coordinate: coordinate) {
                AvatarView(avatarUrl: senderAvatarUrl, size: 32, name: senderName, id: location.userId)
                    .saturation(isLive ? 1 : 0.3)
                    .overlay(Circle().stroke(.background, lineWidth: 2))
                    .shadow(radius: 2)
                    .overlay(alignment: .topTrailing) {
                        if isLive, let lastUpdated {
                            LocationFreshnessBadge(updatedAt: lastUpdated)
                                .offset(x: 6, y: -6)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: maxHeight)
        .clipShape(.rect(cornerRadius: 12))
        .overlay(alignment: .topLeading) { badge.padding(8) }
        .contentShape(.rect)
        .onTapGesture { handleTap(at: coordinate) }
        .onAppear { center(on: coordinate) }
        .onChange(of: coordinateKey(coordinate)) { _, _ in center(on: coordinate) }
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        if location.isStatic { return "\(senderName) shared a location" }
        return isLive ? "\(senderName) is sharing their live location"
                       : "\(senderName)'s live location, which has ended"
    }

    /// of one time location pin
    private func handleTap(at coordinate: CLLocationCoordinate2D) {
        guard location.isStatic else {
            onTap?()
            return
        }
        let placemark = MKPlacemark(coordinate: coordinate) // yes this is deprecated, yes I will change it soon!
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = senderName
        mapItem.openInMaps()
    }


    private var badge: some View {
        Group {
            if location.isStatic {
                Chip(icon: "mappin", label: "Location", color: .blue, size: .large)
            } else if isLive {
                Chip(icon: "location.fill", label: "Live", color: .red, size: .large)
            } else {
                Chip(icon: "location.slash", label: endedLabel, color: .gray, size: .large)
            }
        }
    }

    private var endedLabel: String {
        guard let lastUpdated else { return "Ended" }
        return "Ended \(lastUpdated.formatted(.relative(presentation: .numeric)))"
    }

    private var pendingRow: some View {
        HStack(spacing: 10) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text("Sharing Live Location")
                    .font(.subheadline.weight(.medium))
                Text("Waiting for the first location update…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }

    /// Shown in place of the map when the experiment is off, so the message still
    /// reads as something rather than vanishing from the timeline.
    private var disabledRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "location.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(senderName) shared their live location")
                    .font(.subheadline.weight(.medium))
                Text("Turn on Live Location Sharing in Settings → Experimental to see it on a map.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }

    private var endedWithoutFixRow: some View {
        Label("Live location — ended without ever sharing a position", systemImage: "location.slash")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: .rect(cornerRadius: 12))
    }

    private func center(on coordinate: CLLocationCoordinate2D) {
        position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 600, longitudinalMeters: 600))
    }

    /// `CLLocationCoordinate2D` isn't `Equatable` on this SDK, so `onChange` needs a comparable stand-in.
    private func coordinateKey(_ coordinate: CLLocationCoordinate2D) -> String {
        "\(coordinate.latitude),\(coordinate.longitude)"
    }
}

#if DEBUG
#Preview(traits: .sizeThatFitsLayout) {
    VStack(spacing: 12) {
        LocationAttachmentView(
            location: .init(userId: "@a:example.org",
                            lastKnownCoordinate: .init(latitude: 37.8199, longitude: -122.4783),
                            lastUpdated: Date(), isLive: true),
            liveShare: nil,
            senderName: "PersonA"
        )
        LocationAttachmentView(
            location: .init(userId: "@a:example.org", lastKnownCoordinate: nil, lastUpdated: nil, isLive: true),
            liveShare: LiveLocationShare(lastLocation: nil, userId: "@a:example.org",
                                         startTs: 0, timeout: 900_000, beaconId: "$1"),
            senderName: "PersonA"
        )
        LocationAttachmentView(
            location: .init(userId: "@a:example.org",
                            lastKnownCoordinate: .init(latitude: 37.8199, longitude: -122.4783),
                            lastUpdated: Date().addingTimeInterval(-720), isLive: false),
            liveShare: nil,
            senderName: "PersonA"
        )
    }
    .padding(.vertical)
}
#endif
