//
//  RouteScenario.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import Foundation

enum RouteScenario: String, CaseIterable, Identifiable {
    case pointToPoint
    case loop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pointToPoint:
            "Point A to B"
        case .loop:
            "Loop ride"
        }
    }

    var helperText: String {
        switch self {
        case .pointToPoint:
            "Tap the map to choose the destination. The app will fetch a cycling route and its stats."
        case .loop:
            "Enter your ideal ride length, and the app will try several waypoint patterns until it finds a loop near that distance."
        }
    }
}
