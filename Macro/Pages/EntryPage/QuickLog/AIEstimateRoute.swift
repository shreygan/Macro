//
//  AIEstimateRoute.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-11-08.
//

import SwiftData
import SwiftUI

enum DrinkSizeReason: String, Codable {
    case container
    case closest
}

struct DrinkSizeChoice: Equatable {
    var volumeML: Double
    var name: String
    var reason: DrinkSizeReason
}

enum DrinkSizePicker {
    static let closeEnough = 0.25
    static let fullEnough = 0.75

    static func choice(
        for food: FoodItem,
        estimatedML: Double,
        servingWord: String?,
        count: Double = 1,
        isStated: Bool
    ) -> DrinkSizeChoice? {
        guard food.type == .drink, !isStated, estimatedML > 0 else { return nil }
        let sizes = food.sortedDrinkSizes.filter { $0.volumeML > 0 }
        if let word = servingWord.map(forms), !word.isEmpty, count > 0,
            let size = sizes.first(where: { !forms($0.name ?? "").isDisjoint(with: word) })
        {
            return DrinkSizeChoice(volumeML: size.volumeML * count, name: size.name ?? "", reason: .container)
        }
        let closest = sizes.min { abs($0.volumeML - estimatedML) < abs($1.volumeML - estimatedML) }
        guard let closest, abs(closest.volumeML - estimatedML) / estimatedML <= closeEnough else { return nil }
        return DrinkSizeChoice(volumeML: closest.volumeML, name: closest.name ?? "", reason: .closest)
    }

    static func adjusted(_ match: LibraryMatch, to choice: DrinkSizeChoice, food: FoodItem) -> LibraryMatch {
        guard let serving = food.servingVolumeML, serving > 0 else { return match }
        let servings = choice.volumeML / serving
        var adjusted = match
        adjusted.quantity = choice.volumeML
        adjusted.unit = VolumeUnit.milliliters.rawValue
        adjusted.servings = servings
        adjusted.macros = MacroTotals(
            calories: food.calories,
            protein: food.protein,
            carbs: food.carbs,
            fat: food.fat,
            fiber: food.fiber,
            grams: serving
        ).scaled(by: servings)
        return adjusted
    }

    static func subtitle(name: String?, reason: DrinkSizeReason?) -> String? {
        switch reason {
        case .container: String(localized: "Your \(name ?? "") size")
        case .closest: String(localized: "Closest size to estimate")
        case nil: nil
        }
    }

    private static func forms(_ word: String) -> Set<String> {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return [] }
        return Set([trimmed] + FoodSearch.singulars(of: trimmed))
    }
}

struct AIEstimateRoute: Codable, Equatable {
    var foodID: UUID
    var seedKey: String?
    var quantity: Double
    var unit: String
    var servings: Double
    var sizeName: String? = nil
    var sizeReason: DrinkSizeReason? = nil

    init(food: FoodItem, match: LibraryMatch) {
        foodID = food.id
        seedKey = food.seedKey
        quantity = match.quantity
        unit = match.unit
        servings = match.servings
    }

    func subtitle(for food: FoodItem) -> String {
        if let size = DrinkSizePicker.subtitle(name: sizeName, reason: sizeReason) { return size }
        return food.type == .drink && !food.isInLibrary
            ? String(localized: "Matched in your Drinks")
            : String(localized: "Matched in your Library")
    }

    @MainActor
    func lookUpFood(in context: ModelContext?) -> FoodItem? {
        guard let context else { return nil }
        let id = foodID
        var descriptor = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let food = try? context.fetch(descriptor).first {
            return food.isDeleted ? nil : food
        }
        guard let seedKey else { return nil }
        return BuiltInCatalog.item(forKey: seedKey, in: context)
    }

    @MainActor
    func food(in context: ModelContext) -> FoodItem? {
        guard let food = lookUpFood(in: context) else { return nil }
        return try? BuiltInCatalog.stored(food, in: context)
    }

    func prefill(
        timestamp: Date,
        location: LocationSelection,
        note: String,
        photos: [LoggedPhoto]
    ) -> LogPortionPrefill {
        LogPortionPrefill(
            quantity: quantity,
            unit: unit,
            servings: servings,
            timestamp: timestamp,
            location: location,
            note: note,
            photos: photos
        )
    }
}

struct LibraryMealMatch {
    var recipe: FoodItem
    var match: LibraryMatch
    var agrees: Bool
}

enum AIEstimateRouter {
    @MainActor
    static func route(for estimate: MealEstimate, in context: ModelContext) -> AIEstimateRoute? {
        let foods = BuiltInCatalog.matchCandidates(in: context)
        if let meal = mealMatch(for: estimate, in: foods), meal.agrees {
            return AIEstimateRoute(food: meal.recipe, match: meal.match)
        }
        guard estimate.items.count == 1, let item = estimate.items.first else { return nil }
        let suggestion = LibrarySuggester.suggestions(
            for: [LibrarySuggestionInput(itemID: nil, portion: item.estimatedPortion, macros: item.totals)],
            source: estimate.source,
            candidates: foods.map(LibraryCandidate.init),
            foods: Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            dismissed: []
        ).first
        guard let suggestion, suggestion.appliesAutomatically, let food = suggestion.food else { return nil }
        guard let choice = sizeChoice(for: item, food: food, match: suggestion.match) else {
            return AIEstimateRoute(food: food, match: suggestion.match)
        }
        var route = AIEstimateRoute(food: food, match: DrinkSizePicker.adjusted(suggestion.match, to: choice, food: food))
        route.sizeName = choice.name
        route.sizeReason = choice.reason
        return route
    }

    static func sizeChoice(for item: EstimatedItem, food: FoodItem, match: LibraryMatch) -> DrinkSizeChoice? {
        // A saved size is a full one, so a part-full drink keeps the estimate's own amount.
        if item.drinkVolumeML != nil, item.fillFraction < DrinkSizePicker.fullEnough { return nil }
        let serving = EstimatedItem.parseServing(item.serving)
        return DrinkSizePicker.choice(
            for: food,
            estimatedML: match.servings * (food.servingVolumeML ?? 0),
            servingWord: serving?.unit,
            count: (serving?.amount ?? 1) * item.servings,
            isStated: (item.eatenGrams ?? 0) > 0
        )
    }

    @MainActor
    static func isDrinkOnly(_ estimate: MealEstimate, in context: ModelContext?) -> Bool {
        guard estimate.items.count == 1, let item = estimate.items.first else { return false }
        if item.isDrink || item.isVolume { return true }
        guard let context else { return false }
        let drinks = BuiltInCatalog.matchCandidates(in: context).filter { $0.type == .drink }
        return LibraryItemMatcher.match(
            item.estimatedPortion,
            calories: item.totals.calories,
            source: estimate.source,
            in: drinks.map(LibraryCandidate.init)
        ) != nil
    }

    static func mealMatch(for estimate: MealEstimate, in foods: [FoodItem]) -> LibraryMealMatch? {
        let recipes = foods.filter { $0.type == .recipe && $0.isInLibrary }
        guard !recipes.isEmpty else { return nil }
        let weights = estimate.items.map { $0.servingGrams * $0.servingsEaten }
        let totalWeight = weights.allSatisfy { $0 > 0 } ? weights.reduce(0, +) : nil
        let portion = EstimatedPortion(
            name: estimate.name,
            amount: 1,
            unit: "serving",
            weight: totalWeight,
            weightUnit: "g"
        )
        let candidates = recipes.map(LibraryCandidate.init)
        guard let candidate = LibraryItemMatcher.ranked(portion, source: estimate.source, in: candidates).first,
            let recipe = recipes.first(where: { $0.id == candidate.id })
        else { return nil }

        var servings = 1.0
        var quantity = candidate.servingSize
        var unit = candidate.servingUnit ?? "serving"
        if let totalWeight, let recipeWeight = candidate.servingWeight, recipeWeight > 0,
            candidate.servingWeightUnit == "g"
        {
            servings = totalWeight / recipeWeight
            quantity = totalWeight
            unit = "g"
        }
        let match = LibraryMatch(
            foodID: recipe.id,
            quantity: quantity,
            unit: unit,
            servings: servings,
            macros: candidate.perServing.scaled(by: servings)
        )
        let agrees =
            LibrarySuggester.sourcesAgree(estimate.source, recipe.source?.source)
            && LibrarylessLogMatcher.macrosAgree(match.macros, estimate.totals)
        return LibraryMealMatch(recipe: recipe, match: match, agrees: agrees)
    }
}
