//
//  DraftLogEntry.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-09-30.
//

import Foundation

struct DraftLogEntry: Identifiable, Equatable {
    let id = UUID()
    var importID: UUID?
    var foodID: UUID?
    var typeRawValue: String
    var hasStatedType = false
    var name: String
    var source: String
    var category: String
    var foodGroup: String
    var timestamp: Date
    var location: EntryLocation?
    var quantity: Double
    var unit: String
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double
    var isManualOverride: Bool
    var note: String?
    var displayOrder: Int
    var components: [DraftLogEntry] = []
    var duplicateOf: UUID?
    var hydration: MacroBackup.HydrationRecord? = nil
    var isAIEstimated: Bool = false
    var aiDescription: String? = nil
    var aiAssumptions: String? = nil
    var aiOriginal: AIOriginal? = nil
    var isHiddenFromRecents = false
    var timeZoneID: String? = nil

    var entryType: EntryType? { EntryType(rawValue: typeRawValue) }

    var hasMacroIssue: Bool {
        guard importID == nil else { return false }
        let values = MacroSanityCheck.Values(
            calories: calories,
            protein: protein,
            carbs: carbs,
            fat: fat,
            fiber: fiber
        )
        return MacroSanityCheck.issue(
            for: values,
            scope: entryType == .recipe ? .sizeOnly : .full
        ) != nil
    }
}
