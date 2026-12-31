//
//  LibrarylessLogMatcher.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/27/26.
//

import Foundation
import SwiftData

enum LibrarylessLogMatcher {
    struct Target {
        var name: String
        var quantity: Double
        var unit: String
        var calories: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var fiber: Double

        init(
            name: String,
            quantity: Double,
            unit: String,
            calories: Double,
            protein: Double,
            carbs: Double,
            fat: Double,
            fiber: Double
        ) {
            self.name = name
            self.quantity = quantity
            self.unit = unit
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.fiber = fiber
        }

        init(_ entry: LoggedEntry) {
            self.init(
                name: entry.name,
                quantity: entry.loggedQuantity,
                unit: entry.loggedUnit,
                calories: entry.calories,
                protein: entry.protein,
                carbs: entry.carbs,
                fat: entry.fat,
                fiber: entry.fiber
            )
        }
    }

    private static let relativeTolerance = 0.1
    private static let calorieTolerance = 10.0
    private static let gramTolerance = 2.0

    static func matches(
        for target: Target,
        excluding excludedIDs: Set<UUID> = [],
        in context: ModelContext
    ) -> [LoggedEntry] {
        guard target.quantity > 0 else { return [] }
        let descriptor = FetchDescriptor<LoggedEntry>(
            predicate: #Predicate { $0.originalFoodItem == nil && $0.parentEntry == nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        let candidates = (try? context.fetch(descriptor)) ?? []
        let name = nameKey(target.name)
        let unit = unitKey(target.unit)
        return candidates.filter { entry in
            !excludedIDs.contains(entry.id)
                && nameKey(entry.name) == name
                && unitKey(entry.loggedUnit) == unit
                && EntryActions.canQuickLogAgain(entry)
                && (entry.childEntries ?? []).isEmpty
                && isSameFood(Target(entry), as: target)
        }
    }

    static func earlierLogs(like entry: LoggedEntry, in context: ModelContext) -> [LoggedEntry] {
        guard EntryActions.canQuickLogAgain(entry) else { return [] }
        return matches(for: Target(entry), excluding: [entry.id], in: context)
    }

    private static func isSameFood(_ entry: Target, as target: Target) -> Bool {
        guard entry.quantity > 0 else { return false }
        let ratio = entry.quantity / target.quantity
        return isClose(entry.calories, target.calories * ratio, absolute: calorieTolerance * ratio)
            && isClose(entry.protein, target.protein * ratio, absolute: gramTolerance * ratio)
            && isClose(entry.carbs, target.carbs * ratio, absolute: gramTolerance * ratio)
            && isClose(entry.fat, target.fat * ratio, absolute: gramTolerance * ratio)
            && isClose(entry.fiber, target.fiber * ratio, absolute: gramTolerance * ratio)
    }

    static func macrosAgree(_ lhs: MacroTotals, _ rhs: MacroTotals) -> Bool {
        isClose(lhs.calories, rhs.calories, absolute: calorieTolerance)
            && isClose(lhs.protein, rhs.protein, absolute: gramTolerance)
            && isClose(lhs.carbs, rhs.carbs, absolute: gramTolerance)
            && isClose(lhs.fat, rhs.fat, absolute: gramTolerance)
            && isClose(lhs.fiber, rhs.fiber, absolute: gramTolerance)
    }

    private static func isClose(_ value: Double, _ expected: Double, absolute: Double) -> Bool {
        abs(value - expected) <= max(absolute, relativeTolerance * max(abs(value), abs(expected)))
    }

    static func nameKey(_ name: String) -> String {
        name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func unitKey(_ unit: String) -> String {
        let trimmed = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "serving" : trimmed
    }

    static func matchCountText(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 matching log found")
            : String(localized: "\(count) matching logs found")
    }

    static func link(_ entries: [LoggedEntry], to food: FoodItem) {
        for entry in entries where entry.originalFoodItem == nil && (entry.childEntries ?? []).isEmpty {
            entry.originalFoodItem = food
        }
    }
}
