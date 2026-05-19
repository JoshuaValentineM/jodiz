//
//  ContentView.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import MapKit
import SwiftUI

struct ContentView: View {
    @StateObject private var planner = RoutePlannerModel()
    @StateObject private var startSearch = LocationSearchService()
    @StateObject private var endSearch = LocationSearchService()
    @State private var cameraPosition: MapCameraPosition = .automatic
    @FocusState private var focusedField: PlannerField?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerSection
                    mapSection
                    controlSection

                    if let route = planner.generatedRoute {
                        metricsSection(route.metrics, note: route.note)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(backgroundGradient.ignoresSafeArea())
            .navigationTitle("Jodiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Locate") {
                        planner.useCurrentLocationAsStart()
                    }
                    .disabled(planner.currentLocation == nil)
                }
            }
        }
        .task {
            planner.requestLocationPermission()
        }
        .onChange(of: planner.generatedRoute?.id) { _, _ in
            guard let boundingRect = planner.generatedRoute?.boundingRect else { return }
            cameraPosition = .rect(boundingRect.insetBy(dx: -1_000, dy: -1_000))
        }
        .onChange(of: planner.focusCoordinate?.latitude) { _, newValue in
            guard let newValue else { return }
            let longitude = planner.focusCoordinate?.longitude ?? 0
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: newValue, longitude: longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
                )
            )
        }
        .onChange(of: startSearch.selectedLocation?.id) { _, _ in
            guard let location = startSearch.selectedLocation else { return }
            planner.setStart(location)
            focusedField = nil
        }
        .onChange(of: endSearch.selectedLocation?.id) { _, _ in
            guard let location = endSearch.selectedLocation else { return }
            planner.setEnd(location)
            focusedField = nil
        }
        .onChange(of: planner.startPoint?.id) { _, _ in
            guard focusedField != .start else { return }

            if startSearch.query.isEmpty || planner.startPoint?.isCurrentLocation == true {
                startSearch.query = planner.startPoint?.title ?? ""
            }
        }
        .onChange(of: planner.endPoint?.id) { _, _ in
            guard focusedField != .end else { return }

            if endSearch.query.isEmpty {
                endSearch.query = planner.endPoint?.title ?? ""
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ride farther, still finish exactly where you planned.")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(Color(red: 0.11, green: 0.17, blue: 0.16))

            Text("Proof of concept using Apple MapKit cycling directions and CoreLocation as the live default start point.")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color(red: 0.29, green: 0.38, blue: 0.36))
                .frame(maxWidth: 560, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(Color(red: 0.93, green: 0.97, blue: 0.94))
        )
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Route canvas")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()

                if let transportMode = planner.activeTransportMode {
                    transportChip(for: transportMode)
                }

                if let accuracy = planner.currentLocation?.horizontalAccuracy, accuracy > 0 {
                    Text("GPS \(Int(accuracy))m")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color(red: 0.84, green: 0.94, blue: 0.89))
                }
            }

            Map(position: $cameraPosition) {
                UserAnnotation()

                ForEach(planner.routeAnnotations) { waypoint in
                    Annotation(waypoint.title, coordinate: waypoint.coordinate) {
                        waypointAnnotation(waypoint)
                    }
                }

                ForEach(Array(planner.routePolylines.enumerated()), id: \.offset) { index, polyline in
                    MapPolyline(polyline)
                        .stroke(polylineColor(for: index), lineWidth: index == 0 ? 6 : 5)
                }
            }
            .frame(height: 340)
            .clipShape(.rect(cornerRadius: 28))
            .mapStyle(.standard(elevation: .realistic))

            if planner.generatedRoute?.isLoop == true {
                loopLegend
            }

            if let fallbackNotice = planner.generatedRoute?.fallbackNotice {
                fallbackNoticeView(fallbackNotice)
            }

            Text(planner.mapHint)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color(red: 0.77, green: 0.87, blue: 0.83))
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(Color(red: 0.11, green: 0.18, blue: 0.18))
        )
    }

    private var controlSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Scenario", selection: $planner.scenario) {
                ForEach(RouteScenario.allCases) { scenario in
                    Text(scenario.title).tag(scenario)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 16) {
                locationInputCard(
                    title: "Point A",
                    caption: "Start point",
                    query: $startSearch.query,
                    suggestions: startSearch.results,
                    selected: planner.startPoint,
                    field: .start
                )

                if planner.scenario == .pointToPoint {
                    locationInputCard(
                        title: "Point B",
                        caption: "Destination",
                        query: $endSearch.query,
                        suggestions: endSearch.results,
                        selected: planner.endPoint,
                        field: .end
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Wanted distance")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Color(red: 0.13, green: 0.2, blue: 0.2))

                    HStack(spacing: 12) {
                        TextField(
                            "Distance in km",
                            value: $planner.desiredDistanceKilometers,
                            format: .number.precision(.fractionLength(1))
                        )
                        .textFieldStyle(.plain)
                        .keyboardType(.decimalPad)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color(red: 0.11, green: 0.17, blue: 0.16))
                        .tint(Color(red: 0.17, green: 0.48, blue: 0.39))

                        Text("km")
                            .font(.system(.headline, design: .rounded, weight: .semibold))
                            .foregroundStyle(Color(red: 0.33, green: 0.43, blue: 0.42))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    Text(planner.distanceGuidance)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Color(red: 0.35, green: 0.45, blue: 0.43))
                }
            }

            if let message = planner.errorMessage {
                Text(message)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(Color(red: 0.73, green: 0.18, blue: 0.2))
            }

            Button {
                Task {
                    await planner.generateRoute()
                }
            } label: {
                HStack {
                    Text(planner.isLoading ? "Calculating your route…" : "Generate route")
                        .font(.system(.headline, design: .rounded, weight: .bold))

                    Spacer()

                    if planner.isLoading {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.up.right")
                            .font(.headline.weight(.bold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(Color(red: 0.17, green: 0.48, blue: 0.39), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .disabled(planner.isLoading || !planner.canGenerateRoute)
            .opacity(planner.isLoading || !planner.canGenerateRoute ? 0.6 : 1)
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(Color(red: 0.98, green: 0.96, blue: 0.92))
        )
    }

    private func locationInputCard(
        title: String,
        caption: String,
        query: Binding<String>,
        suggestions: [LocationSearchResult],
        selected: RoutePlace?,
        field: PlannerField
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Color(red: 0.13, green: 0.2, blue: 0.2))

                    Text(caption)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(Color(red: 0.43, green: 0.51, blue: 0.49))
                }

                Spacer()

                if field == .start, planner.currentLocation != nil {
                    Button("Use current") {
                        planner.useCurrentLocationAsStart()
                        startSearch.clear()
                    }
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(Color(red: 0.17, green: 0.48, blue: 0.39))
                }
            }

            TextField(field == .start ? "Search start point" : "Search destination", text: query)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color(red: 0.11, green: 0.17, blue: 0.16))
                .tint(Color(red: 0.17, green: 0.48, blue: 0.39))
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .focused($focusedField, equals: field)
                .onChange(of: query.wrappedValue) { _, newValue in
                    switch field {
                    case .start:
                        startSearch.updateQuery(newValue)
                    case .end:
                        endSearch.updateQuery(newValue)
                    }
                }

            if let selected {
                Text(selected.summary)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color(red: 0.35, green: 0.45, blue: 0.43))
            }

            if focusedField == field, !suggestions.isEmpty {
                VStack(spacing: 8) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            switch field {
                            case .start:
                                startSearch.select(suggestion)
                            case .end:
                                endSearch.select(suggestion)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(suggestion.title)
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.14, green: 0.21, blue: 0.2))

                                if !suggestion.subtitle.isEmpty {
                                    Text(suggestion.subtitle)
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(Color(red: 0.41, green: 0.49, blue: 0.47))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color(red: 0.95, green: 0.97, blue: 0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    private var loopLegend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to read this loop")
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                legendChip(color: Color(red: 0.96, green: 0.49, blue: 0.19), text: "Ride out")
                legendChip(color: Color(red: 0.22, green: 0.65, blue: 0.76), text: "Middle section")
                legendChip(color: Color(red: 0.19, green: 0.53, blue: 0.45), text: "Return to Point A")
            }

            Text("`Start / Finish` is the same exact place. `Via 1` and `Via 2` are only guide points used to shape the round trip.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color(red: 0.77, green: 0.87, blue: 0.83))
        }
    }

    private func fallbackNoticeView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color(red: 0.96, green: 0.75, blue: 0.31))

            Text(text)
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(Color(red: 0.94, green: 0.96, blue: 0.95))
        }
        .padding(12)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func metricsSection(_ metrics: RouteMetrics, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Generated route")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.17, blue: 0.16))

                    Text(metrics.toleranceText)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(metrics.isWithinTolerance ? Color(red: 0.13, green: 0.48, blue: 0.34) : Color(red: 0.73, green: 0.34, blue: 0.12))
                }

                Spacer()

                Text(metrics.actualDistanceText)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.13, green: 0.2, blue: 0.2))
            }

            if let transportMode = planner.generatedRoute?.transportMode {
                HStack(spacing: 8) {
                    Image(systemName: transportMode.systemImage)
                    Text("Using \(transportMode.title)")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.17, green: 0.36, blue: 0.32))
            }

            Text(metrics.requestedVsActualSummary)
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(Color(red: 0.25, green: 0.35, blue: 0.34))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metricCell(title: "Requested distance", value: metrics.targetDistanceText, help: "Your target ride length.")
                metricCell(title: "Off target by", value: metrics.targetVarianceText, help: "How much shorter or longer the result is.")
                metricCell(title: "Estimated ride time", value: metrics.travelTimeText, help: "Apple Maps' estimated duration for the selected road type.")
                metricCell(title: "Estimated intersections", value: "\(metrics.estimatedIntersections)", help: "Approximation based on route steps.")
                metricCell(title: "Route sections", value: "\(metrics.legCount)", help: "How many routed segments make up the trip.")
                metricCell(title: "Elevation", value: metrics.elevationStatusText, help: "Total elevation gain/loss is not available in this POC.")
            }

            if let note {
                Text(note)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color(red: 0.34, green: 0.44, blue: 0.42))
            }

            Text(metrics.elevationFootnote)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color(red: 0.34, green: 0.44, blue: 0.42))
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(Color(red: 0.93, green: 0.97, blue: 0.94))
        )
    }

    private func metricCell(title: String, value: String, help: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Color(red: 0.39, green: 0.48, blue: 0.46))

            Text(value)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(Color(red: 0.14, green: 0.21, blue: 0.2))

            Text(help)
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(Color(red: 0.42, green: 0.5, blue: 0.48))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func waypointAnnotation(_ waypoint: RouteWaypoint) -> some View {
        Group {
            switch waypoint.style {
            case .primary:
                VStack(alignment: .leading, spacing: 2) {
                    Label(waypoint.title, systemImage: waypoint.systemImage)
                        .font(.system(.caption, design: .rounded, weight: .bold))

                    if let subtitle = waypoint.subtitle {
                        Text(subtitle)
                            .font(.system(.caption2, design: .rounded))
                    }
                }
                .foregroundStyle(Color(red: 0.09, green: 0.16, blue: 0.15))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(red: 0.95, green: 0.98, blue: 0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            case .support:
                Label(waypoint.title, systemImage: waypoint.systemImage)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(Color(red: 0.95, green: 0.98, blue: 0.96))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.14, green: 0.24, blue: 0.23).opacity(0.92), in: Capsule())
            }
        }
    }

    private func polylineColor(for index: Int) -> Color {
        if planner.generatedRoute?.isLoop == true {
            let colors = [
                Color(red: 0.96, green: 0.49, blue: 0.19),
                Color(red: 0.22, green: 0.65, blue: 0.76),
                Color(red: 0.19, green: 0.53, blue: 0.45)
            ]
            return colors[min(index, colors.count - 1)]
        }

        return index == 0 ? Color(red: 0.96, green: 0.49, blue: 0.19) : Color(red: 0.19, green: 0.53, blue: 0.45)
    }

    private func legendChip(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)

            Text(text)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    private func transportChip(for mode: RouteTransportMode) -> some View {
        Label(mode.shortTitle, systemImage: mode.systemImage)
            .font(.system(.caption, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.1), in: Capsule())
    }

    private var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.85, green: 0.92, blue: 0.88),
                Color(red: 0.98, green: 0.95, blue: 0.9)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private enum PlannerField: Hashable {
    case start
    case end
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
