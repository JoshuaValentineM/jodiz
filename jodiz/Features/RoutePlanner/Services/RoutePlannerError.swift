//
//  RoutePlannerError.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import Foundation

enum RoutePlannerError: Error {
    case startMissing
    case destinationMissing
    case targetShorterThanDirect(minimumMeters: Double, mode: RouteTransportMode)
    case noRouteFound
    case routeOutsideTolerance(bestVariance: Double)
    case loopNotFound(bestVariance: Double?, attemptedModes: [RouteTransportMode])
}
