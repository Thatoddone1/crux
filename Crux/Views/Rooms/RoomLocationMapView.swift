//
//  RoomLocationMapView.swift
//  Crux
//

import MapKit
import MatrixRustSDK
import SwiftUI


struct RoomLocationMapView: View {
    let room: RoomModel
    @Environment(UserSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var position: MapCameraPosition = .automatic
    @State private var focusedUserId: String?
    @State private var showSharerList = false

    private var pins: [LocationPin] {
        room.activeLocationShares.compactMap { share in
            guard let last = share.lastLocation, let coordinate = GeoURI.coordinate(from: last.location.geoUri) else { return nil }
            let member = room.members.first { $0.id == share.userId }
            return LocationPin(userId: share.userId, coordinate: coordinate,
                               name: member?.name ?? share.userId, avatarUrl: member?.avatarUrl,
                               updatedAt: Date(timeIntervalSince1970: Double(last.ts) / 1000))
        }
    }

    private var isSelfSharing: Bool { session.locationShareManager.isSharing(roomId: room.id) }

    var body: some View {
        GeometryReader { proxy in
            let topInset = proxy.safeAreaInsets.top
            let bottomInset = proxy.safeAreaInsets.bottom

            Map(position: $position) {
                UserAnnotation()
                ForEach(pins) { pin in
                    Annotation(pin.name, coordinate: pin.coordinate) {
                        Button {
                            focus(on: pin)
                        } label: {
                            AvatarView(avatarUrl: pin.avatarUrl, size: 40, name: pin.name, id: pin.userId)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .shadow(radius: 3)
                                .scaleEffect(focusedUserId == pin.userId ? 1.15 : 1)
                                .overlay(alignment: .topTrailing) {
                                    LocationFreshnessBadge(updatedAt: pin.updatedAt)
                                        .offset(x: 6, y: -6)
                                }
                        }
                    }
                }
            }
            // right now it just hides all the default controls, might want to change how this works later on (or put our own controls into this)
            .mapControls { }
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                header.padding(.top, topInset + 8)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: recenterOnMe) {
                    Image(systemName: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(10)
                        .background(.thinMaterial, in: .circle)
                }
                .padding(.trailing, 16)
                .padding(.bottom, bottomInset + (isSelfSharing ? 96 : 16))
            }
            .overlay(alignment: .bottom) {
                if isSelfSharing {
                    stopSharingButton.padding(.bottom, bottomInset)
                }
            }
        }
        .task { focusOnEveryone() }
        .sheet(isPresented: $showSharerList) { sharerList }
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .padding(10)
                    .background(.thinMaterial, in: .circle)
            }
            Spacer()
            Button {
                showSharerList = true
            } label: {
                Text("\(pins.count) sharing")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.thinMaterial, in: .capsule)
            }
            Spacer()
            Button {
                focusOnEveryone()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .padding(10)
                    .background(.thinMaterial, in: .circle)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal)
    }

    private var sharerList: some View {
        NavigationStack {
            List(pins) { pin in
                Button {
                    focus(on: pin)
                    showSharerList = false
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(avatarUrl: pin.avatarUrl, size: 36, name: pin.name, id: pin.userId)
                        Text(pin.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        (Text("Updated ") + Text(pin.updatedAt, style: .relative))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Sharing Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showSharerList = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var stopSharingButton: some View {
        Button(role: .destructive) {
            Task { await session.locationShareManager.stopSharing(roomId: room.id) }
        } label: {
            Label("Stop Sharing My Location", systemImage: "location.slash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .tint(.red)
        .padding()
    }

    // even if not sharing
    private func recenterOnMe() {
        focusedUserId = nil
        withAnimation {
            position = .userLocation(followsHeading: false, fallback: .automatic)
        }
        Task { _ = try? await session.locationShareManager.currentLocation() }
    }

    private func focus(on pin: LocationPin) {
        focusedUserId = pin.userId
        withAnimation {
            position = .camera(MapCamera(centerCoordinate: pin.coordinate, distance: 800))
        }
    }

    private func focusOnEveryone() {
        focusedUserId = nil
        guard !pins.isEmpty else { return }
        withAnimation {
            position = .region(MKCoordinateRegion(coordinates: pins.map(\.coordinate)))
        }
    }
}

private struct LocationPin: Identifiable {
    let userId: String
    let coordinate: CLLocationCoordinate2D
    let name: String
    let avatarUrl: String?
    let updatedAt: Date
    var id: String { userId }
}

private extension MKCoordinateRegion {
    /// smallest region containing every coordinate
    init(coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else {
            self.init()
            return
        }
        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2,
                                            longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.6, 0.01),
                                    longitudeDelta: max((lons.max()! - lons.min()!) * 1.6, 0.01))
        self.init(center: center, span: span)
    }
}
