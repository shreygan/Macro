//
//  PromptAblation.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/5/26.
//

#if DEBUG
import Foundation
import FoundationModels

enum EvalPromptVariant: String, CaseIterable, Identifiable {
    case current
    case drinkPrompt

    var id: Self { self }

    var title: String {
        switch self {
        case .current: "Current"
        case .drinkPrompt: "Drink Prompt"
        }
    }

    var version: String {
        switch self {
        case .current: EstimatorPrompts.version
        case .drinkPrompt: EstimatorPrompts.drinkVersion
        }
    }

    var instructions: String {
        switch self {
        case .current: EstimatorPrompts.mealInstructions
        case .drinkPrompt: EstimatorPrompts.drinkPromptInstructions
        }
    }

    static let subsetMealIDs: Set<String> = [
        "khichri", "yellow-dal-rice", "maggi", "chicken-crust-pizza", "costco-frozen-pizza",
    ]

    static let reasoningSubset: [(meal: String, prompt: String)] = [
        ("khichri", "detailed-raw"),
        ("khichri", "photo-only"),
        ("yellow-dal-rice", "detailed"),
        ("maggi", "dry-weight"),
        ("chipotle-leftovers", "detailed"),
        ("chipotle-leftovers", "stated-amount"),
        ("costco-frozen-pizza", "short"),
        ("costco-frozen-pizza", "half"),
        ("mini-donuts", "detailed"),
        ("dq-blizzard", "photo-only"),
        ("chicken-crust-pizza", "detailed"),
        ("taco-bell", "detailed"),
        ("chipotle-bowl", "photo-only"),
        ("water", "just-water"),
        ("ice-cream", "label-reference"),
    ]
}

extension NutritionEstimator {
    func estimateMeal(
        _ request: MealEstimateRequest,
        variant: EvalPromptVariant,
        using model: EstimatorModel,
        reasoning: ContextOptions.ReasoningLevel?,
        greedy: Bool
    ) async throws(EstimatorError) -> MealEstimateResult {
        try await estimateMeal(
            request,
            prompt: variant == .drinkPrompt ? .drink : .meal,
            using: model,
            reasoning: reasoning,
            greedy: greedy
        )
    }
}
#endif
