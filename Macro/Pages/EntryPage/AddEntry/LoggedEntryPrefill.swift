//
//  LoggedEntryPrefill.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-09-30.
//

import Foundation
import SwiftData

extension LoggedEntry {
    var sortedComponents: [LoggedEntry] {
        (childEntries ?? []).sorted { $0.displayOrder < $1.displayOrder }
    }

    var libraryEntryType: EntryType {
        switch entryType {
        case .recipe: sortedComponents.isEmpty || isManualOverride ? .food : .recipe
        case .some(let type): type
        case .none: .food
        }
    }

    private var isLoggedByWeight: Bool {
        ["g", "ml"].contains(loggedUnit)
    }

    var portionCount: Double {
        isLoggedByWeight || loggedQuantity <= 0 ? 1 : loggedQuantity
    }

    private var prefillServing: (size: String, unit: String, weight: String, weightUnit: String) {
        if isLoggedByWeight {
            return ("1", "serving", EntryHelper.format(loggedQuantity), loggedUnit)
        }
        return (
            EntryHelper.format(loggedQuantity > 0 ? loggedQuantity : 1),
            loggedUnit.isEmpty ? "serving" : loggedUnit,
            "",
            "g"
        )
    }

    func link(toLibrary food: FoodItem, in context: ModelContext) {
        if food.type != .recipe, !sortedComponents.isEmpty {
            for child in sortedComponents {
                context.delete(child)
            }
            childEntries = []
            isManualOverride = false
            entryType = .food
        }
        originalFoodItem = food
    }

    func addEntryPrefill(unit: VolumeUnit) -> AddEntryDraftState {
        let serving = prefillServing
        var state = AddEntryDraftState(
            name: name,
            source: source?.source ?? "",
            category: category?.category ?? "",
            foodGroup: foodGroup?.foodGroup ?? "",
            servingSize: serving.size,
            servingSizeUnit: serving.unit,
            servingWeight: serving.weight,
            servingWeightUnit: serving.weightUnit,
            isAIEstimated: isAIEstimated,
            macros: DraftMacroValues(
                calories: EntryHelper.format(calories),
                protein: EntryHelper.format(protein),
                carbs: EntryHelper.format(carbs),
                fat: EntryHelper.format(fat),
                fiber: EntryHelper.format(fiber)
            ),
            isCustomDefaultServing: false,
            customServingSize: "1",
            stickyNote: ""
        )
        if isAIEstimated {
            state.aiDescription = aiDescription
            let assumptions = FoodItem.assumptionLines(aiAssumptions)
            state.aiAssumptions = assumptions.isEmpty ? nil : assumptions
        }
        if libraryEntryType == .drink, volumeML > 0 {
            state.drink = drinkFormPrefill(unit: unit)
        }
        return state
    }

    private func drinkFormPrefill(unit: VolumeUnit) -> DrinkFormState {
        var form = DrinkFormState(unit: unit)
        form.volume = DrinkFormState.text(forML: volumeML, unit: unit)
        form.exactVolumeML = volumeML
        if calories > 0 || protein > 0 || carbs > 0 || fat > 0 || fiber > 0 {
            form.details.append(.nutrition)
        }
        if caffeineMg > 0 {
            form.details.append(.caffeine)
            form.caffeine = EntryHelper.format(caffeineMg.rounded())
        }
        if let abv = drinkAmounts.abv {
            form.details.append(.alcohol)
            form.abv = EntryHelper.formatMacroField(abv)
            form.isCustomABV = AlcoholStrength.matching(abv) == nil
        }
        form.hydrationPercent = EntryHelper.format((hydrationML / volumeML * 100).rounded())
        return form
    }

    var addRecipePrefill: AddRecipePrefill {
        let serving = prefillServing
        let portion = portionCount
        let state = AddRecipeDraftState(
            name: name,
            source: source?.source ?? "",
            category: category?.category ?? "",
            servingSize: isLoggedByWeight ? serving.size : "1",
            servingSizeUnit: serving.unit,
            servingWeight: "",
            servingWeightUnit: serving.weightUnit,
            isCustomDefaultServing: false,
            customServingSize: "1",
            ingredients: [],
            stickyNote: ""
        )

        let ingredients = sortedComponents.map { child in
            guard let item = child.originalFoodItem else {
                return DraftRecipeIngredient(
                    logIngredient: LogRecipeIngredient(
                        loggedEntry: child,
                        recipeMultiplier: portion
                    )
                )
            }
            var ingredient = DraftRecipeIngredient(item: item)
            ingredient.quantity = EntryHelper.format(child.loggedQuantity / portion)
            ingredient.unit = child.loggedUnit
            return ingredient
        }

        return AddRecipePrefill(
            state: state,
            ingredients: ingredients,
            isAIEstimated: isAIEstimated,
            aiDescription: isAIEstimated ? aiDescription : nil,
            aiAssumptions: isAIEstimated ? FoodItem.assumptionLines(aiAssumptions) : []
        )
    }
}

struct AddRecipePrefill {
    var state: AddRecipeDraftState
    var ingredients: [DraftRecipeIngredient]
    var isAIEstimated = false
    var aiDescription: String? = nil
    var aiAssumptions: [String] = []

    static func named(_ name: String, source: String = "") -> AddRecipePrefill {
        var state = AddRecipeDraftState.empty
        state.name = name.titleCasedFoodName
        state.source = source
        return AddRecipePrefill(state: state, ingredients: [])
    }
}

extension AddEntryDraftState {
    static func named(_ name: String, source: String = "") -> AddEntryDraftState {
        var state = AddEntryDraftState.empty
        state.name = name.titleCasedFoodName
        state.source = source
        return state
    }
}

extension String {
    private static let lowercaseTitleWords: Set<String> = [
        "a", "an", "and", "at", "by", "for", "in", "of", "on", "or", "the",
        "to", "with",
    ]

    var titleCasedFoodName: String {
        let words = split(whereSeparator: \.isWhitespace)
        return words
            .enumerated()
            .map { index, word in
                let word = String(word)
                let isEdge = index == 0 || index == words.count - 1
                if word.contains(where: \.isUppercase)
                    || (!isEdge && Self.lowercaseTitleWords.contains(word))
                {
                    return word
                }
                return word.prefix(1).uppercased() + word.dropFirst()
            }
            .joined(separator: " ")
    }
}
