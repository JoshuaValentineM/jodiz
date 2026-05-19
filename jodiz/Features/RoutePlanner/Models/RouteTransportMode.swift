//
//  RouteTransportMode.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 19/05/26.
//

import MapKit

enum RouteTransportMode: CaseIterable {
    case cycling
    case automobile
    case walking

    var mapKitType: MKDirectionsTransportType {
        switch self {
        case .cycling:
            .cycling
        case .automobile:
            .automobile
        case .walking:
            .walking
        }
    }

    var title: String {
        switch self {
        case .cycling:
            "Cycling route"
        case .automobile:
            "Car-road fallback"
        case .walking:
            "Walking-road fallback"
        }
    }

    var shortTitle: String {
        switch self {
        case .cycling:
            "Cycling"
        case .automobile:
            "Car road"
        case .walking:
            "Walking road"
        }
    }

    var systemImage: String {
        switch self {
        case .cycling:
            "figure.outdoor.cycle"
        case .automobile:
            "car.fill"
        case .walking:
            "figure.walk"
        }
    }

    var fallbackNotice: String? {
        switch self {
        case .cycling:
            nil
        case .automobile:
            "Cycling directions were not available in this region, so Jodiz used car roads for this route."
        case .walking:
            "Cycling and car-road directions were not available in this region, so Jodiz used walking roads for this route."
        }
    }
}
