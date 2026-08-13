//
//  Experiment.swift
//  Crux
//

import Foundation

/// features that may or may not be fully complete, but the user can toggle on
struct Experiment: Identifiable, Hashable, Sendable {
    /// Doubles as the `UserDefaults` key, so `@AppStorage` can bind straight to it.
    let id: String
    let title: String
    let detail: String

    static let liveLocation = Experiment(
        id: "experiments.liveLocation",
        title: "Live Location Sharing",
        detail: "Share where you are with a room for a set time, and watch everyone move on a map. Sending one-off location pins works without this.")

    /// Order shown in Settings.
    static let all: [Experiment] = [.liveLocation]

    var isEnabled: Bool { AppConfiguration.defaults.bool(forKey: id) }
}
