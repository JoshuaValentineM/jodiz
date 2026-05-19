//
//  RoutePlace.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import CoreLocation
import Foundation

struct RoutePlace: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let isCurrentLocation: Bool

    var summary: String {
        let subtitlePrefix = subtitle.isEmpty ? "" : "\(subtitle) · "
        return "\(subtitlePrefix)\(coordinate.latitude.formatted(.number.precision(.fractionLength(4)))), \(coordinate.longitude.formatted(.number.precision(.fractionLength(4))))"
    }

    static func == (lhs: RoutePlace, rhs: RoutePlace) -> Bool {
        lhs.title == rhs.title &&
        lhs.subtitle == rhs.subtitle &&
        lhs.coordinate.latitude == rhs.coordinate.latitude &&
        lhs.coordinate.longitude == rhs.coordinate.longitude &&
        lhs.isCurrentLocation == rhs.isCurrentLocation
    }
}
