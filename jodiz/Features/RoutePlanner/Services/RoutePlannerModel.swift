//
//  RoutePlannerModel.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import Combine
import CoreLocation
import MapKit

@MainActor
final class RoutePlannerModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var scenario: RouteScenario = .loop {
        didSet {
            errorMessage = nil
            generatedRoute = nil

            if scenario == .loop {
                endPoint = nil
            }
        }
    }

    @Published var desiredDistanceKilometers = 20.0
    @Published private(set) var generatedRoute: GeneratedRoute?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published var focusCoordinate: CLLocationCoordinate2D?
    @Published private(set) var startPoint: RoutePlace?
    @Published private(set) var endPoint: RoutePlace?

    private let locationManager = CLLocationManager()
    private let toleranceMeters: CLLocationDistance = 100

    var canGenerateRoute: Bool {
        guard startPoint != nil else { return false }
        guard desiredDistanceKilometers >= 1 else { return false }

        switch scenario {
        case .pointToPoint:
            return endPoint != nil
        case .loop:
            return true
        }
    }

    var routePolylines: [MKPolyline] {
        generatedRoute?.legs.map(\.polyline) ?? []
    }

    var activeTransportMode: RouteTransportMode? {
        generatedRoute?.transportMode
    }

    var routeAnnotations: [RouteWaypoint] {
        var points = [RouteWaypoint]()

        if let startPoint {
            points.append(
                RouteWaypoint(
                    title: scenario == .loop ? "Start / Finish" : "Point A",
                    subtitle: startPoint.title,
                    coordinate: startPoint.coordinate,
                    systemImage: "location.fill"
                    ,
                    style: .primary
                )
            )
        }

        if let generatedRoute {
            points.append(contentsOf: generatedRoute.waypoints)
        }

        if let endPoint, scenario == .pointToPoint {
            points.append(
                RouteWaypoint(
                    title: "Point B",
                    subtitle: endPoint.title,
                    coordinate: endPoint.coordinate,
                    systemImage: "flag.fill",
                    style: .primary
                )
            )
        }

        return points
    }

    var mapHint: String {
        switch scenario {
        case .pointToPoint:
            if let generatedRoute {
                return "The map is showing a \(generatedRoute.transportMode.shortTitle.lowercased()) from Point A to Point B."
            }
            return "The planner prefers cycling first, then falls back to car roads or walking roads if cycling is unavailable."
        case .loop:
            if let generatedRoute {
                return "Loop means you leave Point A, follow the \(generatedRoute.transportMode.shortTitle.lowercased()), then return to the exact same Point A."
            }
            return "Loop means you leave Point A, ride around, and return to the exact same Point A. The planner prefers cycling first."
        }
    }

    var distanceGuidance: String {
        switch scenario {
        case .pointToPoint:
            "The planner will search for cycling detours so the ride from Point A to Point B lands within about ±100 meters of the requested total."
        case .loop:
            "The planner searches loop variations around Point A and tries to finish back at the same point within about ±100 meters of the target."
        }
    }

    override init() {
        authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestLocationPermission() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            locationManager.requestLocation()
            locationManager.startUpdatingLocation()
        case .denied, .restricted:
            errorMessage = "Location access is needed so Point A can default to your current position."
        @unknown default:
            errorMessage = "Location permission is in an unknown state."
        }
    }

    func useCurrentLocationAsStart() {
        guard let currentLocation else { return }
        let current = makeCurrentLocationPlace(from: currentLocation)
        startPoint = current
        focusCoordinate = current.coordinate
    }

    func setStart(_ place: RoutePlace) {
        startPoint = place
        generatedRoute = nil
        errorMessage = nil
        focusCoordinate = place.coordinate
    }

    func setEnd(_ place: RoutePlace) {
        endPoint = place
        generatedRoute = nil
        errorMessage = nil
        focusCoordinate = place.coordinate
    }

    func generateRoute() async {
        guard let startPoint else {
            errorMessage = "Choose Point A before generating the route."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            switch scenario {
            case .pointToPoint:
                generatedRoute = try await generatePointToPointRoute(from: startPoint)
            case .loop:
                generatedRoute = try await generateLoopRoute(from: startPoint)
            }

            if generatedRoute?.metrics.isWithinTolerance == false {
                errorMessage = "The closest route is outside the ±100m goal. You can still inspect it on the map."
            }
        } catch RoutePlannerError.destinationMissing {
            errorMessage = "Choose Point B before generating the route."
        } catch RoutePlannerError.targetShorterThanDirect(let minimumMeters, let mode) {
            errorMessage = "The direct \(mode.shortTitle.lowercased()) is already \(Int(minimumMeters))m, so the requested distance is too short."
        } catch RoutePlannerError.routeOutsideTolerance(let bestVariance) {
            errorMessage = "Could not find a Point A to Point B route within ±100m. Closest result was off by \(Int(bestVariance))m."
        } catch RoutePlannerError.loopNotFound(let bestVariance, let attemptedModes) {
            if let bestVariance {
                errorMessage = "Could not find a loop within ±100m. Closest loop was off by \(Int(bestVariance))m."
            } else {
                let modesText = attemptedModes.map(\.shortTitle).joined(separator: ", ")
                errorMessage = "MapKit could not find a loop from Point A using: \(modesText)."
            }
        } catch {
            errorMessage = "Route generation failed: \(error.localizedDescription)"
        }

        isLoading = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        requestLocationPermission()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        currentLocation = location

        if startPoint == nil || startPoint?.isCurrentLocation == true {
            startPoint = makeCurrentLocationPlace(from: location)
        }

        if focusCoordinate == nil {
            focusCoordinate = location.coordinate
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        errorMessage = "Could not read the current location: \(error.localizedDescription)"
    }

    private func generatePointToPointRoute(from start: RoutePlace) async throws -> GeneratedRoute {
        guard let endPoint else {
            throw RoutePlannerError.destinationMissing
        }

        let targetDistanceMeters = desiredDistanceKilometers * 1_000
        let directResult = try await fetchPreferredRoute(from: start.coordinate, to: endPoint.coordinate)
        let directRoute = directResult.route
        let transportMode = directResult.mode

        if directRoute.distance - toleranceMeters > targetDistanceMeters {
            throw RoutePlannerError.targetShorterThanDirect(minimumMeters: directRoute.distance.rounded(), mode: transportMode)
        }

        var bestLegs = [directRoute]
        var bestVariance = abs(directRoute.distance - targetDistanceMeters)

        if bestVariance <= toleranceMeters {
            return buildGeneratedRoute(
                legs: bestLegs,
                targetDistanceMeters: targetDistanceMeters,
                start: start,
                end: endPoint,
                waypointNames: [],
                transportMode: transportMode
            )
        }

        for candidate in pointToPointCandidateRoutes(
            start: start.coordinate,
            end: endPoint.coordinate,
            targetDistanceMeters: targetDistanceMeters
        ) {
            do {
                let legs = try await fetchLegs(for: candidate, mode: transportMode)
                let distance = legs.reduce(0) { $0 + $1.distance }
                let variance = abs(distance - targetDistanceMeters)

                if variance < bestVariance {
                    bestVariance = variance
                    bestLegs = legs
                }

                if variance <= toleranceMeters {
                    return buildGeneratedRoute(
                        legs: legs,
                        targetDistanceMeters: targetDistanceMeters,
                        start: start,
                        end: endPoint,
                        waypointNames: candidate.dropFirst().dropLast().enumerated().map { index, _ in
                            "Detour \(index + 1)"
                        },
                        transportMode: transportMode
                    )
                }
            } catch {
                continue
            }
        }

        let fallback = buildGeneratedRoute(
            legs: bestLegs,
            targetDistanceMeters: targetDistanceMeters,
            start: start,
            end: endPoint,
            waypointNames: bestLegs.count > 1 ? Array(repeating: "Detour", count: bestLegs.count - 1) : [],
            transportMode: transportMode
        )
        generatedRoute = fallback
        throw RoutePlannerError.routeOutsideTolerance(bestVariance: bestVariance.rounded())
    }

    private func generateLoopRoute(from start: RoutePlace) async throws -> GeneratedRoute {
        let targetDistanceMeters = desiredDistanceKilometers * 1_000
        let loopCandidates = candidateWaypointPairs(
            from: start.coordinate,
            targetDistanceMeters: targetDistanceMeters
        )

        var bestRoute: GeneratedRoute?
        var smallestDistanceGap: CLLocationDistance?
        var attemptedModes = [RouteTransportMode]()

        for mode in RouteTransportMode.allCases {
            attemptedModes.append(mode)

            for pair in loopCandidates {
                do {
                    let legs = try await fetchLegs(for: [start.coordinate, pair.first, pair.second, start.coordinate], mode: mode)
                    let route = buildLoopRoute(
                        legs: legs,
                        start: start,
                        pair: pair,
                        targetDistanceMeters: targetDistanceMeters,
                        transportMode: mode
                    )
                    let distanceGap = abs(route.metrics.actualDistanceMeters - targetDistanceMeters)

                    if smallestDistanceGap == nil || distanceGap < smallestDistanceGap ?? .greatestFiniteMagnitude {
                        bestRoute = route
                        smallestDistanceGap = distanceGap
                    }

                    if distanceGap <= toleranceMeters {
                        return route
                    }
                } catch {
                    continue
                }
            }
        }

        if let bestRoute {
            generatedRoute = bestRoute
        }

        throw RoutePlannerError.loopNotFound(bestVariance: smallestDistanceGap?.rounded(), attemptedModes: attemptedModes)
    }

    private func buildGeneratedRoute(
        legs: [MKRoute],
        targetDistanceMeters: CLLocationDistance,
        start: RoutePlace,
        end: RoutePlace,
        waypointNames: [String],
        transportMode: RouteTransportMode
    ) -> GeneratedRoute {
        let metrics = metrics(
            for: legs,
            targetDistanceMeters: targetDistanceMeters,
            startAltitudeMeters: altitudeIfAvailable(for: start)
        )

        var waypoints = [RouteWaypoint]()
        let intermediates = intermediateCoordinates(from: legs, start: start.coordinate, end: end.coordinate)

        for (index, coordinate) in intermediates.enumerated() {
            let title = index < waypointNames.count ? waypointNames[index] : "Detour \(index + 1)"
            waypoints.append(
                RouteWaypoint(
                    title: title,
                    subtitle: "Detour point",
                    coordinate: coordinate,
                    systemImage: "arrow.triangle.branch",
                    style: .support
                )
            )
        }

        return GeneratedRoute(
            legs: legs,
            waypoints: waypoints,
            metrics: metrics,
            note: metrics.isWithinTolerance
                ? "Requested distance matched within the ±100m tolerance."
                : "This is the closest \(transportMode.shortTitle.lowercased()) MapKit found for the requested distance.",
            isLoop: false,
            transportMode: transportMode,
            fallbackNotice: transportMode.fallbackNotice
        )
    }

    private func buildLoopRoute(
        legs: [MKRoute],
        start: RoutePlace,
        pair: (first: CLLocationCoordinate2D, second: CLLocationCoordinate2D),
        targetDistanceMeters: CLLocationDistance,
        transportMode: RouteTransportMode
    ) -> GeneratedRoute {
        let metrics = metrics(
            for: legs,
            targetDistanceMeters: targetDistanceMeters,
            startAltitudeMeters: altitudeIfAvailable(for: start)
        )

        return GeneratedRoute(
            legs: legs,
            waypoints: [
                RouteWaypoint(title: "Via 1", subtitle: "Loop guide", coordinate: pair.first, systemImage: "flag.pattern.checkered", style: .support),
                RouteWaypoint(title: "Via 2", subtitle: "Loop guide", coordinate: pair.second, systemImage: "flag.pattern.checkered", style: .support)
            ],
            metrics: metrics,
            note: metrics.isWithinTolerance
                ? "This loop starts at Point A, passes the via points, and returns to the same Point A inside the ±100m tolerance."
                : "This is the closest \(transportMode.shortTitle.lowercased()) loop MapKit found that starts and ends at Point A.",
            isLoop: true,
            transportMode: transportMode,
            fallbackNotice: transportMode.fallbackNotice
        )
    }

    private func fetchLegs(for coordinates: [CLLocationCoordinate2D], mode: RouteTransportMode) async throws -> [MKRoute] {
        var legs: [MKRoute] = []

        for index in 0..<(coordinates.count - 1) {
            let route = try await fetchRoute(from: coordinates[index], to: coordinates[index + 1], mode: mode)
            legs.append(route)
        }

        return legs
    }

    private func fetchPreferredRoute(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) async throws -> (route: MKRoute, mode: RouteTransportMode) {
        for mode in RouteTransportMode.allCases {
            if let route = try? await fetchRoute(from: start, to: end, mode: mode) {
                return (route, mode)
            }
        }

        throw RoutePlannerError.noRouteFound
    }

    private func fetchRoute(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        mode: RouteTransportMode
    ) async throws -> MKRoute {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = mode.mapKitType
        request.requestsAlternateRoutes = false

        let directions = MKDirections(request: request)
        let response = try await directions.calculate()

        guard let route = response.routes.first else {
            throw RoutePlannerError.noRouteFound
        }

        return route
    }

    private func metrics(
        for legs: [MKRoute],
        targetDistanceMeters: CLLocationDistance,
        startAltitudeMeters: CLLocationDistance?
    ) -> RouteMetrics {
        let actualDistance = legs.reduce(0) { partialResult, leg in
            partialResult + leg.distance
        }
        let travelTime = legs.reduce(0) { partialResult, leg in
            partialResult + leg.expectedTravelTime
        }
        let intersections = legs.reduce(0) { partialResult, leg in
            partialResult + estimatedIntersectionCount(for: leg)
        }

        return RouteMetrics(
            actualDistanceMeters: actualDistance,
            targetDistanceMeters: targetDistanceMeters,
            toleranceMeters: toleranceMeters,
            travelTime: travelTime,
            estimatedIntersections: intersections,
            legCount: legs.count,
            startAltitudeMeters: startAltitudeMeters
        )
    }

    private func estimatedIntersectionCount(for route: MKRoute) -> Int {
        route.steps.filter { step in
            guard !step.instructions.isEmpty else { return false }
            guard step.distance > 25 else { return false }

            let instruction = step.instructions.lowercased()
            return !instruction.contains("arrive") && !instruction.contains("destination")
        }.count
    }

    private func altitudeIfAvailable(for place: RoutePlace) -> CLLocationDistance? {
        guard place.isCurrentLocation else {
            return nil
        }
        guard let currentLocation, currentLocation.verticalAccuracy >= 0 else {
            return nil
        }

        return currentLocation.altitude
    }

    private func candidateWaypointPairs(
        from origin: CLLocationCoordinate2D,
        targetDistanceMeters: CLLocationDistance
    ) -> [(first: CLLocationCoordinate2D, second: CLLocationCoordinate2D)] {
        let baseRadius = max(targetDistanceMeters / (2 * .pi) * 0.9, 700)
        let templates: [(firstBearing: CLLocationDegrees, secondBearing: CLLocationDegrees, firstFactor: Double, secondFactor: Double)] = [
            (40, 300, 1.05, 1.0),
            (60, 250, 0.98, 0.95),
            (90, 210, 0.9, 0.9),
            (20, 180, 0.8, 0.8),
            (135, 315, 1.05, 1.05),
            (160, 20, 0.95, 0.95)
        ]

        return templates.map { template in
            let first = coordinate(
                from: origin,
                distanceMeters: baseRadius * template.firstFactor,
                bearingDegrees: template.firstBearing
            )
            let second = coordinate(
                from: origin,
                distanceMeters: baseRadius * template.secondFactor,
                bearingDegrees: template.secondBearing
            )
            return (first: first, second: second)
        }
    }

    private func pointToPointCandidateRoutes(
        start: CLLocationCoordinate2D,
        end: CLLocationCoordinate2D,
        targetDistanceMeters: CLLocationDistance
    ) -> [[CLLocationCoordinate2D]] {
        let straightLineDistance = CLLocation(latitude: start.latitude, longitude: start.longitude)
            .distance(from: CLLocation(latitude: end.latitude, longitude: end.longitude))
        let midpoint = coordinateBetween(start, end, fraction: 0.5)
        let bearing = bearing(from: start, to: end)
        let offset = max(estimatedOffsetDistance(targetDistanceMeters: targetDistanceMeters, baselineMeters: straightLineDistance), 300)
        let offsetFactors = [0.55, 0.8, 1.0, 1.2, 1.45]
        let fractions = [0.35, 0.5, 0.65]
        var candidates: [[CLLocationCoordinate2D]] = []

        for factor in offsetFactors {
            let distance = offset * factor
            let leftMid = coordinate(from: midpoint, distanceMeters: distance, bearingDegrees: bearing + 90)
            let rightMid = coordinate(from: midpoint, distanceMeters: distance, bearingDegrees: bearing - 90)
            candidates.append([start, leftMid, end])
            candidates.append([start, rightMid, end])

            for fraction in fractions {
                let anchor = coordinateBetween(start, end, fraction: fraction)
                let left = coordinate(from: anchor, distanceMeters: distance, bearingDegrees: bearing + 90)
                let right = coordinate(from: anchor, distanceMeters: distance, bearingDegrees: bearing - 90)
                candidates.append([start, left, end])
                candidates.append([start, right, end])
            }
        }

        for factor in [0.7, 1.0, 1.25] {
            let distance = offset * factor
            let first = coordinate(from: coordinateBetween(start, end, fraction: 0.3), distanceMeters: distance, bearingDegrees: bearing + 90)
            let second = coordinate(from: coordinateBetween(start, end, fraction: 0.7), distanceMeters: distance, bearingDegrees: bearing + 90)
            let mirrorFirst = coordinate(from: coordinateBetween(start, end, fraction: 0.3), distanceMeters: distance, bearingDegrees: bearing - 90)
            let mirrorSecond = coordinate(from: coordinateBetween(start, end, fraction: 0.7), distanceMeters: distance, bearingDegrees: bearing - 90)
            candidates.append([start, first, second, end])
            candidates.append([start, mirrorFirst, mirrorSecond, end])
        }

        return candidates
    }

    private func estimatedOffsetDistance(
        targetDistanceMeters: CLLocationDistance,
        baselineMeters: CLLocationDistance
    ) -> CLLocationDistance {
        let halfTarget = targetDistanceMeters / 2
        let halfBaseline = baselineMeters / 2
        let squared = max((halfTarget * halfTarget) - (halfBaseline * halfBaseline), 0)
        return sqrt(squared)
    }

    private func intermediateCoordinates(
        from legs: [MKRoute],
        start: CLLocationCoordinate2D,
        end: CLLocationCoordinate2D
    ) -> [CLLocationCoordinate2D] {
        guard legs.count > 1 else { return [] }
        return legs.dropLast().compactMap { leg in
            guard leg.polyline.pointCount > 0 else { return nil }
            return leg.polyline.coordinate
        }.filter {
            $0.latitude != start.latitude || $0.longitude != start.longitude
        }.filter {
            $0.latitude != end.latitude || $0.longitude != end.longitude
        }
    }

    private func makeCurrentLocationPlace(from location: CLLocation) -> RoutePlace {
        RoutePlace(
            title: "Current location",
            subtitle: "Live GPS default",
            coordinate: location.coordinate,
            isCurrentLocation: true
        )
    }

    private func coordinateBetween(
        _ start: CLLocationCoordinate2D,
        _ end: CLLocationCoordinate2D,
        fraction: Double
    ) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: start.latitude + ((end.latitude - start.latitude) * fraction),
            longitude: start.longitude + ((end.longitude - start.longitude) * fraction)
        )
    }

    private func bearing(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> CLLocationDegrees {
        let startLatitude = start.latitude.radians
        let startLongitude = start.longitude.radians
        let endLatitude = end.latitude.radians
        let endLongitude = end.longitude.radians
        let deltaLongitude = endLongitude - startLongitude

        let y = sin(deltaLongitude) * cos(endLatitude)
        let x = cos(startLatitude) * sin(endLatitude) - sin(startLatitude) * cos(endLatitude) * cos(deltaLongitude)
        return atan2(y, x).degrees
    }

    private func coordinate(
        from origin: CLLocationCoordinate2D,
        distanceMeters: CLLocationDistance,
        bearingDegrees: CLLocationDegrees
    ) -> CLLocationCoordinate2D {
        let earthRadius = 6_371_000.0
        let bearing = bearingDegrees.radians
        let latitude = origin.latitude.radians
        let longitude = origin.longitude.radians
        let angularDistance = distanceMeters / earthRadius

        let resultingLatitude = asin(
            sin(latitude) * cos(angularDistance) +
            cos(latitude) * sin(angularDistance) * cos(bearing)
        )

        let resultingLongitude = longitude + atan2(
            sin(bearing) * sin(angularDistance) * cos(latitude),
            cos(angularDistance) - sin(latitude) * sin(resultingLatitude)
        )

        return CLLocationCoordinate2D(
            latitude: resultingLatitude.degrees,
            longitude: resultingLongitude.degrees
        )
    }
}

private extension CLLocationDegrees {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
