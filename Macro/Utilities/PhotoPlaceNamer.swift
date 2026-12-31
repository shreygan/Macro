//
//  PhotoPlaceNamer.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/12/26.
//

import CoreLocation

enum PhotoPlaceNamer {
    enum Accuracy {
        case unchecked
        case photo(CLLocationAccuracy?)

        var fixAccuracy: CLLocationAccuracy {
            switch self {
            case .unchecked: 0
            case .photo(let accuracy): accuracy ?? -1
            }
        }
    }

    private struct Key: Hashable {
        let pin: MapPin
        let allowsMealPlace: Bool

        init(_ coordinate: CLLocationCoordinate2D, accuracy: Accuracy) {
            pin = MapPin(coordinate)
            allowsMealPlace = PlaceNamer.allowsMealPlace(accuracy: accuracy.fixAccuracy)
        }
    }

    private static var named: [Key: EntryLocation] = [:]
    private static var inFlight: [Key: Task<EntryLocation, Never>] = [:]

    static func knownLocation(
        at coordinate: CLLocationCoordinate2D,
        accuracy: Accuracy = .unchecked,
        savedLocations: [SavedLocation]
    ) -> EntryLocation? {
        let point = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let saved = SavedLocation.nearest(to: point, in: savedLocations) {
            return saved.entryLocation
        }
        return named[Key(coordinate, accuracy: accuracy)]
    }

    static func location(
        at coordinate: CLLocationCoordinate2D,
        accuracy: Accuracy = .unchecked,
        savedLocations: [SavedLocation]
    ) async -> EntryLocation {
        if let known = knownLocation(at: coordinate, accuracy: accuracy, savedLocations: savedLocations) {
            return known
        }
        let key = Key(coordinate, accuracy: accuracy)
        if let pending = inFlight[key] {
            return await pending.value
        }
        let task = Task { await geocode(coordinate, accuracy: accuracy) }
        inFlight[key] = task
        let location = await task.value
        inFlight[key] = nil
        return location
    }

    private static func geocode(
        _ coordinate: CLLocationCoordinate2D,
        accuracy: Accuracy
    ) async -> EntryLocation {
        let fix = CLLocation(
            coordinate: coordinate,
            altitude: 0,
            horizontalAccuracy: accuracy.fixAccuracy,
            verticalAccuracy: -1,
            timestamp: .now
        )
        async let mealPlace = PlaceNamer.mealPlace(at: fix)
        let address = await PlaceNamer.name(for: coordinate, includeNearby: false)
        if let location = await mealPlace ?? address?.location {
            named[Key(coordinate, accuracy: accuracy)] = location
            return location
        }
        return EntryLocation(
            name: PlaceNamer.droppedPinName,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            needsName: true
        )
    }
}

extension EntryLocation {
    var isNamedPlace: Bool {
        savedLocationID != nil || mapItemID != nil
    }
}
