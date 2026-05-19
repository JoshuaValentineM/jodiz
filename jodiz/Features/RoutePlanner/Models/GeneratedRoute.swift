//
//  GeneratedRoute.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import MapKit

struct GeneratedRoute: Identifiable {
    let id = UUID()
    let legs: [MKRoute]
    let waypoints: [RouteWaypoint]
    let metrics: RouteMetrics
    let note: String?
    let isLoop: Bool
    let transportMode: RouteTransportMode
    let fallbackNotice: String?

    var boundingRect: MKMapRect {
        legs.reduce(.null) { partialResult, leg in
            partialResult.union(leg.polyline.boundingMapRect)
        }
    }
}
