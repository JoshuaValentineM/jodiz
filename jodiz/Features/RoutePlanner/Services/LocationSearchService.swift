//
//  LocationSearchService.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import Combine
import MapKit

@MainActor
final class LocationSearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query = ""
    @Published private(set) var results: [LocationSearchResult] = []
    @Published private(set) var selectedLocation: RoutePlace?

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func updateQuery(_ query: String) {
        guard query.count >= 2 else {
            results = []
            return
        }

        completer.queryFragment = query
    }

    func clear() {
        query = ""
        results = []
        selectedLocation = nil
    }

    func select(_ suggestion: LocationSearchResult) {
        Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = suggestion.completion

            let response = try? await MKLocalSearch(request: request).start()
            guard let item = response?.mapItems.first else { return }

            selectedLocation = RoutePlace(
                title: item.name ?? suggestion.title,
                subtitle: suggestion.subtitle,
                coordinate: item.placemark.coordinate,
                isCurrentLocation: false
            )
            query = selectedLocation?.title ?? suggestion.title
            results = []
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results.prefix(5).map { completion in
            LocationSearchResult(
                title: completion.title,
                subtitle: completion.subtitle,
                completion: [completion.title, completion.subtitle]
                    .filter { !$0.isEmpty }
                    .joined(separator: ", ")
            )
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        results = []
    }
}
