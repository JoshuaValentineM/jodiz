//
//  RouteWaypoint.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import CoreLocation
import Foundation

enum RouteWaypointStyle {
    case primary
    case support
}

struct RouteWaypoint: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let coordinate: CLLocationCoordinate2D
    let systemImage: String
    let style: RouteWaypointStyle
}
