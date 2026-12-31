//
//  LoggedEntry.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-07-22.
//

import Foundation
import SwiftData

@Model
class LoggedEntry {
    var id: UUID = UUID()

    var name: String = ""
    var typeRawValue: String = ""

    var originalFoodItem: FoodItem?

    @Relationship(deleteRule: .cascade, inverse: \LoggedEntry.parentEntry)
    var childEntries: [LoggedEntry]? = []

    var parentEntry: LoggedEntry?

    var source: EntrySource?
    var category: CategorySource?
    var foodGroup: FoodGroupSource?

    var timestamp: Date = Date()
    // Nothing reads this yet: it's saved from the start because older logs could never get it. Nil when unknown.
    var timeZoneID: String?

    var storedLocation: EntryLocation?
    var needsLocationName: Bool = false
    var savedLocation: SavedLocation?

    var loggedQuantity: Double = 0
    var loggedUnit: String = ""

    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0

    var isManualOverride: Bool = false
    var isAIEstimated: Bool = false
    var aiDescription: String?
    var aiAssumptions: String?
    var aiOriginalData: Data?

    var isHydrationLog: Bool = false
    var volumeML: Double = 0
    var hydrationML: Double = 0
    var caffeineMg: Double = 0
    var alcoholGrams: Double = 0
    var sizeName: String?

    var logNote: String?

    var displayOrder: Int = 0
    var isHiddenFromRecents: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \EntryPhoto.parentEntry)
    var photos: [EntryPhoto]? = []

    init(
        id: UUID = UUID(),
        name: String,
        typeRawValue: String,
        originalFoodItem: FoodItem? = nil,
        parentEntry: LoggedEntry? = nil,
        source: EntrySource? = nil,
        category: CategorySource? = nil,
        foodGroup: FoodGroupSource? = nil,
        timestamp: Date = Date(),
        timeZoneID: String? = TimeZone.current.identifier,
        location: EntryLocation? = nil,
        savedLocation: SavedLocation? = nil,
        loggedQuantity: Double,
        loggedUnit: String,
        calories: Double,
        protein: Double,
        carbs: Double,
        fat: Double,
        fiber: Double,
        isManualOverride: Bool = false,
        logNote: String? = nil,
        displayOrder: Int = 0,
        photos: [EntryPhoto]? = nil
    ) {
        self.id = id
        self.name = name
        self.typeRawValue = typeRawValue
        self.originalFoodItem = originalFoodItem
        self.parentEntry = parentEntry
        self.source = source
        self.category = category
        self.foodGroup = foodGroup
        self.timestamp = timestamp
        self.timeZoneID = timeZoneID
        self.storedLocation = location
        self.needsLocationName = location?.needsName ?? false
        self.savedLocation = savedLocation
        self.loggedQuantity = loggedQuantity
        self.loggedUnit = loggedUnit
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
        self.isManualOverride = isManualOverride
        self.logNote = logNote
        self.displayOrder = displayOrder
        self.photos = photos
    }

    var aiOriginal: AIOriginal? {
        get { aiOriginalData.flatMap { try? JSONDecoder().decode(AIOriginal.self, from: $0) } }
        set { aiOriginalData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var countsAsAIEstimated: Bool {
        isAIEstimated && parentEntry?.isAIEstimated != false
    }

    var entryType: EntryType? {
        get { EntryType(rawValue: typeRawValue) }
        set { typeRawValue = newValue?.rawValue ?? "" }
    }

    var location: EntryLocation? {
        guard var location = storedLocation else { return nil }
        if let savedLocation {
            location.name = savedLocation.name
            location.savedLocationID = savedLocation.id
        } else {
            location.savedLocationID = nil
        }
        return location
    }

    var locationName: String? {
        guard !needsLocationName, let name = location?.name, !name.isEmpty else { return nil }
        return name
    }

    func setLocation(_ location: EntryLocation?, in context: ModelContext) {
        setLocation(
            location,
            savedLocation: SavedLocation.find(id: location?.savedLocationID, in: context)
        )
    }

    func setLocation(_ location: EntryLocation?, savedLocation: SavedLocation?) {
        storedLocation = location
        needsLocationName = location?.needsName ?? false
        self.savedLocation = savedLocation
    }
}
