//
//  DraftFoodItem.swift
//  Macro
//
//  Created by Shrey Gangwar on 5/31/26.
//

import SwiftData
import SwiftUI

struct DraftFoodItem: Identifiable, Equatable {
    let id = UUID()
    var type: EntryType = .food
    var name: String
    var source: String
    var category: String
    var foodGroup: String
    var servingSize: Double
    var servingUnit: String
    var servingWeight: Double?
    var servingWeightUnit: String
    var isAIEstimated: Bool
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double
    var isCustomDefaultServing: Bool
    var customServingSize: Double?
    var stickyNote: String?
    var isFavorite: Bool = false
    var favoriteOrder: Int? = nil
    var importID: UUID? = nil
    var servingUnitPlural: String? = nil
    var noteUpdated: Date? = nil
    var dateAdded: Date? = nil
    var defaultLocation: EntryLocation? = nil
    var drink: MacroBackup.DrinkRecord? = nil
    var isInLibrary: Bool? = nil
    var aiDescription: String? = nil
    var aiAssumptions: String? = nil
    var ingredients: [DraftImportIngredient] = []
    var duplicateOf: UUID? = nil
    var macrosReviewed = false

    var hasMacroIssue: Bool {
        guard importID == nil, !macrosReviewed,
            type != .drink || drink?.hasNutrition != false
        else { return false }
        let values = MacroSanityCheck.Values(
            calories: calories,
            protein: protein,
            carbs: carbs,
            fat: fat,
            fiber: fiber,
            weight: servingWeight,
            weightUnit: servingWeightUnit
        )
        return MacroSanityCheck.issue(
            for: values,
            scope: type == .recipe ? .sizeOnly : .full
        ) != nil
    }
}

struct DraftImportIngredient: Equatable {
    var linkedItemID: UUID?
    var linkedItemType: EntryType?
    var linkedItemSource: String
    var name: String
    var quantity: Double
    var unit: String
    var baseServingSize: Double
    var baseServingUnitName: String?
    var baseServingWeight: Double?
    var baseServingWeightUnit: String
    var baseCalories: Double
    var baseProtein: Double
    var baseCarbs: Double
    var baseFat: Double
    var baseFiber: Double
    var baseDrink: DrinkAmounts? = nil

    var multiplier: Double {
        EntryHelper.ingredientMultiplier(
            quantity: quantity,
            unit: unit,
            baseServingSize: baseServingSize,
            baseServingWeight: baseServingWeight,
            baseServingWeightUnit: baseServingWeightUnit
        )
    }
}

extension DraftImportIngredient {
    @MainActor
    func applyFallbackDrink(to food: FoodItem, in context: ModelContext) {
        guard let drink = baseDrink else { return }
        food.type = .drink
        food.servingWeight = drink.volumeML
        food.servingWeightUnit = VolumeUnit.milliliters.rawValue
        let hasNutrition = [baseCalories, baseProtein, baseCarbs, baseFat, baseFiber].contains { $0 > 0 }
        MacroBackup.applyDrink(
            MacroBackup.DrinkRecord(
                hydrationPercent: drink.hydrationML / drink.volumeML * 100,
                caffeineMg: drink.caffeineMg > 0 ? drink.caffeineMg : nil,
                abv: drink.abv,
                hasNutrition: hasNutrition,
                sizes: []
            ),
            to: food,
            in: context
        )
    }
}
