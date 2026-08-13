//
//  GeoURI.swift
//  Crux
//

import CoreLocation
import Foundation

/// Encodes/decodes the `geo:` URIs Matrix uses for locations, e.g.
enum GeoURI {
    static func string(for coordinate: CLLocationCoordinate2D, accuracy: CLLocationAccuracy? = nil) -> String {
        var uri = "geo:\(coordinate.latitude),\(coordinate.longitude)"
        if let accuracy, accuracy >= 0 {
            uri += ";u=\(Int(accuracy))"
        }
        return uri
    }

    static func coordinate(from uri: String) -> CLLocationCoordinate2D? {
        guard let schemeRange = uri.range(of: "geo:", options: .caseInsensitive) else { return nil }
        let body = uri[schemeRange.upperBound...].split(separator: ";", maxSplits: 1).first ?? ""
        // RFC 5870 is `lat,lon` or `lat,lon,altitude` — altitude (and anything past
        // it) is ignored. Other clients (e.g. Element) commonly send all three.
        let parts = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, let lat = Double(parts[0]), let lon = Double(parts[1]) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}
