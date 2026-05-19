//
//  LocationSearchResult.swift
//  jodiz
//
//  Created by Joshua Valentine Manik on 18/05/26.
//

import Foundation

struct LocationSearchResult: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let completion: String
}
