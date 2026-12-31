//
//  FoodEstimate.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/10/26.
//

import Foundation
import FoundationModels

@Generable(description: "Nutrition estimate for one serving of a food or drink")
struct FoodEstimate: Codable, Equatable, Sendable {
    @Guide(description: "The serving you estimated, as a label or menu states it, e.g. '1 burger (219 g)', '100 g cooked', '1 can (355 ml)'")
    var serving: String

    @Guide(description: "Weight of the serving in grams; for a drink, its volume in ml. The person's weight when they gave one", .range(0...3000))
    var servingGrams: Double

    @Guide(description: "kcal in the serving", .range(0...5000))
    var calories: Double

    @Guide(description: "Protein in grams in the serving", .range(0...500))
    var protein: Double

    @Guide(description: "Total carbohydrates in grams in the serving, including fiber", .range(0...500))
    var carbs: Double

    @Guide(description: "Fat in grams in the serving", .range(0...500))
    var fat: Double

    @Guide(description: "Fiber in grams in the serving", .range(0...100))
    var fiber: Double

    @Guide(description: "For a caffeinated drink: caffeine in mg in the serving; 0 otherwise", .range(0...1000))
    var caffeineMg: Double

    @Guide(description: "For an alcoholic drink: alcohol by volume in percent; 0 otherwise", .range(0...100))
    var abvPercent: Double

    @Guide(description: "low when guessing the size or recipe")
    var confidence: EstimateConfidence

    @Guide(description: "The guesses that most affect the numbers, one short sentence each; never facts the person stated", .maximumCount(4))
    var assumptions: [String]
}

extension FoodEstimate {
    var macros: MacroTotals {
        MacroTotals(calories: calories, protein: protein, carbs: carbs, fat: fat, fiber: fiber, grams: servingGrams)
    }

    var sanityIssue: String? {
        MacroSanityCheck.issue(
            for: MacroSanityCheck.Values(
                calories: calories,
                protein: protein,
                carbs: carbs,
                fat: fat,
                fiber: fiber,
                weight: servingGrams > 0 ? servingGrams : nil
            ),
            wording: .estimate
        )
    }
}
