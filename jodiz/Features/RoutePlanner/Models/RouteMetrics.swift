//
//  RouteMetrics.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import CoreLocation
import Foundation

struct RouteMetrics {
    let actualDistanceMeters: CLLocationDistance
    let targetDistanceMeters: CLLocationDistance
    let toleranceMeters: CLLocationDistance
    let travelTime: TimeInterval
    let estimatedIntersections: Int
    let legCount: Int
    let startAltitudeMeters: CLLocationDistance?

    var requestedVsActualSummary: String {
        let difference = abs(actualDistanceMeters - targetDistanceMeters)
        let direction = actualDistanceMeters < targetDistanceMeters ? "shorter" : "longer"
        return "Requested \(targetDistanceText), generated \(actualDistanceText), which is \(difference.formatted(.number.precision(.fractionLength(0))))m \(direction)."
    }

    var actualDistanceText: String {
        distanceText(for: actualDistanceMeters)
    }

    var targetDistanceText: String {
        distanceText(for: targetDistanceMeters)
    }

    var targetVarianceText: String {
        let delta = actualDistanceMeters - targetDistanceMeters
        let difference = abs(delta).formatted(.number.precision(.fractionLength(0)))
        return delta >= 0 ? "\(difference)m longer" : "\(difference)m shorter"
    }

    var travelTimeText: String {
        let hours = Int(travelTime) / 3600
        let minutes = (Int(travelTime) % 3600) / 60

        if hours > 0 {
            return "\(hours) hr \(minutes) min"
        }

        return "\(minutes) min"
    }

    var elevationStatusText: String {
        guard let startAltitudeMeters else {
            return "Not available yet"
        }

        let formattedAltitude = Measurement(value: startAltitudeMeters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0))))
        return "Start is about \(formattedAltitude)"
    }

    var elevationFootnote: String {
        "Apple's cycling route response in this proof of concept does not include total elevation gain/loss yet, so the app cannot show total climbing for the whole ride."
    }

    var isWithinTolerance: Bool {
        abs(actualDistanceMeters - targetDistanceMeters) <= toleranceMeters
    }

    var toleranceText: String {
        isWithinTolerance ? "Within ±100m target" : "Closest route outside ±100m"
    }

    private func distanceText(for meters: CLLocationDistance) -> String {
        Measurement(value: meters / 1_000, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}
