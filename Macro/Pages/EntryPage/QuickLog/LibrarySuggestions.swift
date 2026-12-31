//
//  LibrarySuggestions.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-28.
//

import SwiftData
import SwiftUI

struct LibrarySuggestion: Identifiable {
    enum Target {
        case food(FoodItem)
        case log(LoggedEntry)
    }

    var itemID: UUID?
    var itemName: String
    var itemMacros: MacroTotals
    var target: Target
    var match: LibraryMatch
    var sourcesAgree = false

    var id: String { Self.key(foodID: match.foodID, itemName: itemName) }

    var appliesAutomatically: Bool {
        food != nil && !match.isAlias && sourcesAgree && LibrarylessLogMatcher.macrosAgree(match.macros, itemMacros)
    }

    var isDrink: Bool {
        food?.type == .drink
    }

    var tagTitle: LocalizedStringKey {
        log == nil ? "Check Library" : "Check Earlier Log"
    }

    var isEarlierEstimate: Bool {
        log?.countsAsAIEstimated == true
    }

    var name: String {
        switch target {
        case .food(let food): food.name
        case .log(let log): log.name
        }
    }

    var food: FoodItem? {
        guard case .food(let food) = target else { return nil }
        return food
    }

    var log: LoggedEntry? {
        guard case .log(let log) = target else { return nil }
        return log
    }

    static func key(foodID: UUID, itemName: String) -> String {
        "\(foodID.uuidString)|\(LibrarylessLogMatcher.nameKey(itemName))"
    }
}

struct LibrarySuggestionInput: Equatable {
    var itemID: UUID?
    var portion: EstimatedPortion
    var macros: MacroTotals
}

enum LibrarySuggester {
    static func suggestions(
        for inputs: [LibrarySuggestionInput],
        source: String?,
        candidates: [LibraryCandidate],
        foods: [UUID: FoodItem],
        logCandidates: [LibraryCandidate] = [],
        logs: [UUID: LoggedEntry] = [:],
        dismissed: Set<String>
    ) -> [LibrarySuggestion] {
        guard !candidates.isEmpty || !logCandidates.isEmpty else { return [] }
        return inputs.compactMap { input in
            guard !input.portion.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let target: LibrarySuggestion.Target
            let match: LibraryMatch
            let calories = input.macros.calories
            if let foodMatch = LibraryItemMatcher.match(input.portion, calories: calories, source: source, in: candidates),
                let food = foods[foodMatch.foodID]
            {
                target = .food(food)
                match = foodMatch
            } else if let logMatch = LibraryItemMatcher.match(
                input.portion, calories: calories, source: source, in: logCandidates
            ),
                let log = logs[logMatch.foodID]
            {
                target = .log(log)
                match = logMatch
            } else {
                return nil
            }
            guard !dismissed.contains(LibrarySuggestion.key(foodID: match.foodID, itemName: input.portion.name)) else {
                return nil
            }
            var suggestion = LibrarySuggestion(
                itemID: input.itemID,
                itemName: input.portion.name,
                itemMacros: input.macros,
                target: target,
                match: match
            )
            suggestion.sourcesAgree = sourcesAgree(source, suggestion.food?.source?.source)
            return suggestion
        }
    }

    static func sourcesAgree(_ itemSource: String?, _ foodSource: String?) -> Bool {
        let hasSource = { (text: String?) in !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return hasSource(itemSource) == hasSource(foodSource)
    }

    static func userLogs(in context: ModelContext) -> [LoggedEntry] {
        logs(aiEstimated: false, in: context)
    }

    static func earlierEstimates(in context: ModelContext) -> [LoggedEntry] {
        logs(aiEstimated: true, in: context).filter { $0.parentEntry == nil }
    }

    private static func logs(aiEstimated: Bool, in context: ModelContext) -> [LoggedEntry] {
        let predicate: Predicate<LoggedEntry> =
            aiEstimated
            ? #Predicate { $0.originalFoodItem == nil && !$0.isHydrationLog && $0.isAIEstimated }
            : #Predicate { $0.originalFoodItem == nil && !$0.isHydrationLog }
        let descriptor = FetchDescriptor<LoggedEntry>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        var seen = Set<String>()
        return ((try? context.fetch(descriptor)) ?? []).filter { log in
            log.countsAsAIEstimated == aiEstimated
                && (aiEstimated || !log.mayHideAIEstimate)
                && (log.childEntries ?? []).isEmpty
                && log.loggedQuantity > 0
                && !log.loggedUnit.isEmpty
                && log.calories + log.protein + log.carbs + log.fat > 0
                && seen.insert(LibrarylessLogMatcher.nameKey(log.name)).inserted
        }
    }
}

extension LoggedEntry {
    // Recipes don't record which items AI guessed, so a later log of one saves those items unmarked.
    var mayHideAIEstimate: Bool {
        guard let parentEntry, !parentEntry.isAIEstimated, let recipe = parentEntry.originalFoodItem else {
            return false
        }
        return isAIEstimated || recipe.isAIEstimated
    }

    var timelineEntry: LoggedEntry {
        parentEntry ?? self
    }

    var loggedDateText: String {
        let isThisYear = Calendar.current.isDate(timestamp, equalTo: .now, toGranularity: .year)
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        let date = timestamp.formatted(isThisYear ? format : format.year())
        return String(localized: "Logged \(date)")
    }
}

extension LibraryCandidate {
    init(log: LoggedEntry) {
        let isWeight = ["g", "ml"].contains(log.loggedUnit)
        self.init(
            id: log.id,
            name: log.name,
            source: log.source?.source,
            type: log.entryType ?? .food,
            servingSize: log.loggedQuantity,
            servingUnit: log.loggedUnit,
            servingUnitPlural: nil,
            servingWeight: nil,
            servingWeightUnit: isWeight ? log.loggedUnit : "g",
            perServing: MacroTotals(
                calories: log.calories,
                protein: log.protein,
                carbs: log.carbs,
                fat: log.fat,
                fiber: log.fiber,
                grams: isWeight ? log.loggedQuantity : 0
            )
        )
    }
}
