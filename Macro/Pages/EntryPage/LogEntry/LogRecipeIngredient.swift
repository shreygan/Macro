//
//  LogRecipeIngredient.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-05-23.
//

import SwiftUI

enum EstimateTag: String, Codable {
    case checkMacros
    case lowConfidence

    var title: LocalizedStringKey {
        switch self {
        case .checkMacros: "Check Macros"
        case .lowConfidence: "Low Confidence"
        }
    }
}

struct LogRecipeIngredient: Identifiable, Equatable, IngredientPortion {
    var id = UUID()
    var name: String

    var quantity: String
    var unit: String
    var fluidOuncesText: String?

    var baseServingSize: Double
    var baseServingUnitName: String?
    var baseServingWeight: Double?
    var baseServingWeightUnit: String

    var baseCalories: Double
    var baseProtein: Double
    var baseCarbs: Double
    var baseFat: Double
    var baseFiber: Double

    var icon: String?

    var ingredientItem: FoodItem?

    var estimateTag: EstimateTag?
    var replacedEstimate: DraftIngredientSnapshot?
    var isUserProvided = false
    var isFromEarlierLog = false
    var earlierLogID: UUID?
    var wasLibraryFood = false
    var baseDrink: DrinkAmounts?

    var aiOriginal: AIOriginal? {
        replacedEstimate.map {
            AIOriginal(
                estimate: $0,
                isFromEarlierLog: isFromEarlierLog ? true : nil,
                earlierLogID: earlierLogID,
                isFromLibrary: ingredientItem != nil || wasLibraryFood ? true : nil
            )
        }
    }

    init(estimatedItem item: EstimatedItem) {
        let weightUnit = item.weightUnit
        let parsed = EstimatedItem.parseServing(item.serving)
        let servingAmount = (parsed?.amount ?? 0) > 0 ? parsed?.amount ?? 1 : 1
        let servingUnit = parsed?.unit ?? "serving"
        let isWeightServing = servingUnit == weightUnit

        self.name = item.name
        self.baseServingSize = servingAmount
        self.baseServingUnitName = servingUnit
        self.baseServingWeight = !isWeightServing && item.servingGrams > 0 ? item.servingGrams : nil
        self.baseServingWeightUnit = weightUnit

        if let amount = item.amountEaten, item.servingGrams > 0 || isWeightServing {
            self.quantity = EntryHelper.formatMacroField(amount)
            self.unit = weightUnit
        } else {
            self.quantity = EntryHelper.formatMacroField(servingAmount * item.servings)
            self.unit = servingUnit
        }

        self.baseCalories = item.caloriesPerServing
        self.baseProtein = item.proteinPerServing
        self.baseCarbs = item.carbsPerServing
        self.baseFat = item.fatPerServing
        self.baseFiber = item.fiberPerServing

        self.icon = nil
        self.ingredientItem = nil
        self.estimateTag =
            item.sanityIssue != nil
            ? .checkMacros
            : item.confidence == .low ? .lowConfidence : nil
        if item.isDrink, item.servingGrams > 0 {
            let volume = item.servingGrams
            self.baseDrink = DrinkAmounts(
                volumeML: volume,
                hydrationML: volume,
                caffeineMg: item.caffeineMgPerServing,
                alcoholGrams: volume * item.abvPercent / 100 * DrinkAmounts.ethanolDensity
            )
        }
    }

    init(customName: String, quantity: Double, unit: String, macros: MacroTotals) {
        let isWeight = unit == "g" || unit == "ml"
        self.name = customName
        self.quantity = EntryHelper.formatMacroField(quantity)
        self.unit = unit
        self.baseServingSize = isWeight ? 1 : quantity
        self.baseServingUnitName = isWeight ? "serving" : unit
        self.baseServingWeight = isWeight ? quantity : nil
        self.baseServingWeightUnit = isWeight ? unit : "g"
        self.baseCalories = macros.calories
        self.baseProtein = macros.protein
        self.baseCarbs = macros.carbs
        self.baseFat = macros.fat
        self.baseFiber = macros.fiber
        self.icon = nil
        self.ingredientItem = nil
        self.isUserProvided = true
    }

    init(recipeIngredient: RecipeIngredient) {
        self.name = recipeIngredient.name
        self.quantity = EntryHelper.format(recipeIngredient.quantity)
        self.unit = recipeIngredient.unit

        self.baseServingSize = recipeIngredient.baseServingSize
        self.baseServingUnitName = recipeIngredient.baseServingUnitName
        self.baseServingWeight = recipeIngredient.baseServingWeight
        self.baseServingWeightUnit = recipeIngredient.baseServingWeightUnit

        self.baseCalories = recipeIngredient.baseCalories
        self.baseProtein = recipeIngredient.baseProtein
        self.baseCarbs = recipeIngredient.baseCarbs
        self.baseFat = recipeIngredient.baseFat
        self.baseFiber = recipeIngredient.baseFiber

        self.icon = recipeIngredient.ingredientItem?.type.appSymbol.rawValue
        self.ingredientItem = recipeIngredient.ingredientItem
        self.baseDrink = recipeIngredient.baseDrink
    }

    init(item: FoodItem) {
        self.name = item.name
        self.unit = item.servingUnit?.unit ?? "serving"

        let defaultQty =
            item.isCustomDefaultServing
            ? (item.customServingSize ?? item.servingSize) : item.servingSize
        self.quantity = EntryHelper.format(defaultQty)

        self.baseServingSize = item.servingSize
        self.baseServingUnitName = item.servingUnit?.unit
        self.baseServingWeight = item.servingWeight
        self.baseServingWeightUnit = item.servingWeightUnit

        self.baseCalories = item.calories
        self.baseProtein = item.protein
        self.baseCarbs = item.carbs
        self.baseFat = item.fat
        self.baseFiber = item.fiber

        self.icon = item.type.appSymbol.rawValue
        self.ingredientItem = item
    }

    init(loggedEntry: LoggedEntry, recipeMultiplier: Double) {
        let multiplier = recipeMultiplier > 0 ? recipeMultiplier : 1
        let item = loggedEntry.originalFoodItem
        let qty = loggedEntry.loggedQuantity / multiplier

        self.name = loggedEntry.name
        self.quantity = EntryHelper.format(qty)
        self.unit = loggedEntry.loggedUnit
        self.baseServingWeightUnit = item?.servingWeightUnit ?? "g"

        if qty <= 0 {
            // A zero quantity can't act as a base, so fall back to the item
            self.baseServingSize = item?.servingSize ?? 1
            self.baseServingUnitName =
                item?.servingUnit?.unit ?? loggedEntry.loggedUnit
            self.baseServingWeight = item?.servingWeight
        } else if let item, let itemWeight = item.servingWeight,
            itemWeight > 0, loggedEntry.loggedUnit == item.servingWeightUnit
        {
            // Logged by weight
            self.baseServingWeight = qty
            self.baseServingSize = qty / itemWeight * item.servingSize
            self.baseServingUnitName = item.servingUnit?.unit
        } else {
            // Logged by serving unit
            self.baseServingSize = qty
            self.baseServingUnitName = loggedEntry.loggedUnit
            if let item, let itemWeight = item.servingWeight,
                item.servingSize > 0
            {
                self.baseServingWeight = qty / item.servingSize * itemWeight
            } else {
                self.baseServingWeight = nil
            }
        }

        if qty <= 0, let item {
            self.baseCalories = item.calories
            self.baseProtein = item.protein
            self.baseCarbs = item.carbs
            self.baseFat = item.fat
            self.baseFiber = item.fiber
        } else {
            self.baseCalories = loggedEntry.calories / multiplier
            self.baseProtein = loggedEntry.protein / multiplier
            self.baseCarbs = loggedEntry.carbs / multiplier
            self.baseFat = loggedEntry.fat / multiplier
            self.baseFiber = loggedEntry.fiber / multiplier
        }

        self.icon = item?.type.appSymbol.rawValue
        self.ingredientItem = item
        if item == nil, loggedEntry.volumeML > 0, qty > 0 {
            self.baseDrink = loggedEntry.drinkAmounts.scaled(by: 1 / multiplier)
        }
        self.isUserProvided = item == nil && !loggedEntry.isAIEstimated
        if let original = loggedEntry.aiOriginal {
            self.replacedEstimate = original.estimate
            self.isFromEarlierLog = original.isFromEarlierLog ?? false
            self.earlierLogID = original.earlierLogID
            self.wasLibraryFood = item == nil && original.isFromLibrary == true
        }
    }

    static func makeDrafts(for entry: LoggedEntry) -> [LogRecipeIngredient] {
        let multiplier = EntryHelper.loggedRecipeMultiplier(for: entry)
        // AI versions are saved per portion, but without a recipe the rows hold the full amount.
        let estimateScale = entry.originalFoodItem == nil ? entry.portionCount : 1
        return (entry.childEntries ?? [])
            .sorted { $0.displayOrder < $1.displayOrder }
            .map {
                var ingredient = LogRecipeIngredient(
                    loggedEntry: $0,
                    recipeMultiplier: multiplier
                )
                ingredient.replacedEstimate = ingredient.replacedEstimate?.scaled(by: estimateScale)
                return ingredient
            }
    }

    var activeMultiplier: Double {
        guard let qty = Double(quantity) else { return 0 }

        if unit == baseServingWeightUnit, let baseWeight = baseServingWeight {
            return qty / baseWeight
        }
        return qty / baseServingSize
    }

    var activeCalories: Double { baseCalories * activeMultiplier }
    var activeProtein: Double { baseProtein * activeMultiplier }
    var activeCarbs: Double { baseCarbs * activeMultiplier }
    var activeFat: Double { baseFat * activeMultiplier }
    var activeFiber: Double { baseFiber * activeMultiplier }

    var activeWeight: Double? {
        if unit == baseServingWeightUnit {
            return Double(quantity)
        } else if let baseWeight = baseServingWeight {
            return baseWeight * activeMultiplier
        }
        return nil
    }

    var servingUnitName: String { baseServingUnitName ?? "serving" }

    var activeDrink: DrinkAmounts? {
        baseDrink?.scaled(by: activeMultiplier)
    }

    var isDrink: Bool {
        ingredientItem.map { $0.type == .drink } ?? (baseDrink != nil)
    }

    func drinkAmounts(multiplier: Double) -> DrinkAmounts? {
        guard ingredientItem == nil else { return nil }
        return activeDrink?.scaled(by: multiplier)
    }

    var estimateIssue: String? {
        guard estimateTag == .checkMacros else { return nil }
        let current = MacroSanityCheck.Values(
            calories: activeCalories,
            protein: activeProtein,
            carbs: activeCarbs,
            fat: activeFat,
            fiber: activeFiber,
            weight: activeWeight,
            weightUnit: baseServingWeightUnit
        )
        let perServing = MacroSanityCheck.Values(
            calories: baseCalories,
            protein: baseProtein,
            carbs: baseCarbs,
            fat: baseFat,
            fiber: baseFiber,
            weight: baseServingWeight ?? (baseServingUnitName == baseServingWeightUnit ? baseServingSize : nil),
            weightUnit: baseServingWeightUnit
        )
        return MacroSanityCheck.issue(for: current, wording: .estimate)
            ?? MacroSanityCheck.issue(for: perServing, wording: .estimate)
    }

    mutating func updateUnit(to newUnit: String) {
        guard unit != newUnit else { return }
        let currentMultiplier = activeMultiplier
        if newUnit == baseServingWeightUnit, let baseWeight = baseServingWeight {
            quantity = EntryHelper.format(currentMultiplier * baseWeight)
        } else {
            quantity = EntryHelper.format(currentMultiplier * baseServingSize)
        }
        unit = newUnit
    }

    func edited(
        name: String,
        quantity: String,
        unit: String,
        macros: MacroTotals,
        fluidOuncesText: String? = nil
    ) -> LogRecipeIngredient {
        let keepsServing =
            (unit == servingUnitName && fluidOuncesText == nil)
            || (unit == baseServingWeightUnit && baseServingWeight != nil)
        var item: LogRecipeIngredient
        if keepsServing {
            item = self
            item.quantity = quantity
            item.unit = unit
            item.fluidOuncesText = fluidOuncesText
            let multiplier = item.activeMultiplier
            if multiplier > 0 {
                item.baseCalories = macros.calories / multiplier
                item.baseProtein = macros.protein / multiplier
                item.baseCarbs = macros.carbs / multiplier
                item.baseFat = macros.fat / multiplier
                item.baseFiber = macros.fiber / multiplier
            }
        } else {
            item = LogRecipeIngredient(customName: name, quantity: Double(quantity) ?? 0, unit: unit, macros: macros)
            item.id = id
            item.quantity = quantity
            item.fluidOuncesText = fluidOuncesText
            if let drink = activeDrink {
                let newVolume = Double(quantity) ?? 0
                let isVolume = unit == "ml" && drink.volumeML > 0 && newVolume > 0
                item.baseDrink = isVolume ? drink.scaled(by: newVolume / drink.volumeML) : drink
                if item.activeMultiplier > 0, item.activeMultiplier != 1 {
                    item.baseDrink = item.baseDrink?.scaled(by: 1 / item.activeMultiplier)
                }
            }
        }
        item.name = name
        item.estimateTag = nil
        item.isUserProvided = true
        item.isFromEarlierLog = false
        item.earlierLogID = nil
        item.wasLibraryFood = false
        item.replacedEstimate = replacedEstimate ?? (isUserProvided ? nil : DraftIngredientSnapshot(self))
        return item
    }
}
