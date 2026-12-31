//
//  MealEstimate.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-26.
//

import Foundation
import FoundationModels

@Generable
enum EstimateConfidence: String, Codable, Sendable {
    case low
    case medium
    case high
}

enum EstimateWeightState: String, Codable, Sendable {
    case rawOrDry
    case cooked
}

@Generable(description: "One separate food or drink in the meal")
struct EstimatedItem: Codable, Equatable, Sendable {
    @Guide(description: "Short food name, e.g. 'White rice'")
    var name: String

    @Guide(description: "true for a drink (water, coffee, tea, soda, juice, milk, alcohol, shakes, smoothies); false for food, including soup")
    var isDrink: Bool

    @Guide(description: "For a drink: the full capacity in ml of its glass, cup, can or bottle, judged from its shape and nearby objects; 0 for food", .range(0...3000))
    var containerMl: Double

    @Guide(description: "For a drink: how full the container is with drink and ice, from 0 to 1, from the visible level; 1 when you can't see inside; 0 for food", .range(0...1))
    var fillFraction: Double

    @Guide(description: "For a drink: the share of the filled part that is visible ice, from 0 to 1; 0 when no ice is visible and for food", .range(0...1))
    var iceFraction: Double

    @Guide(description: "One real serving as a label or menu states it, e.g. '1 packet (70 g)', '1 oz (28 g)', '100 g', '1 cup', '1 slice'; never '1 g' or '1 ml'. For a stated weight of rice, grains, pasta, noodles, legumes or meat, end with raw or cooked, e.g. '100 g raw'")
    var serving: String

    @Guide(description: "Weight of one serving in grams; for a drink, the drink's own volume in ml without ice, never the glass's capacity; a real serving, never 1", .range(0...3000))
    var servingGrams: Double

    @Guide(description: "Only when the person states the weight they ate (e.g. '75 g of chips'): that weight in grams. Otherwise leave it out.", .range(0...5000))
    var eatenGrams: Double?

    @Guide(description: "How many servings were eaten, e.g. 3 for three packets or 0.5 for half", .range(0...50))
    var servings: Double

    @Guide(description: "kcal in ONE serving", .range(0...5000))
    var caloriesPerServing: Double

    @Guide(description: "Protein in grams in ONE serving", .range(0...500))
    var proteinPerServing: Double

    @Guide(description: "Carbohydrates in grams in ONE serving", .range(0...500))
    var carbsPerServing: Double

    @Guide(description: "Fat in grams in ONE serving", .range(0...500))
    var fatPerServing: Double

    @Guide(description: "Fiber in grams in ONE serving", .range(0...100))
    var fiberPerServing: Double

    @Guide(description: "For a caffeinated drink (coffee, tea, cola, energy drink): caffeine in mg in ONE serving; 0 otherwise", .range(0...1000))
    var caffeineMgPerServing: Double

    @Guide(description: "For an alcoholic drink: alcohol by volume in percent; 0 otherwise", .range(0...100))
    var abvPercent: Double

    @Guide(description: "low when guessing the portion or ingredients")
    var confidence: EstimateConfidence
}

@Generable(description: "Nutrition estimate for everything shown and described")
struct MealEstimate: Codable, Equatable, Sendable {
    @Guide(description: "true only when there is no food or drink at all")
    var notFood: Bool

    @Guide(description: "Short title for the whole meal, e.g. 'Chicken Burrito Bowl'")
    var name: String

    @Guide(.maximumCount(15))
    var items: [EstimatedItem]

    @Guide(description: "The guesses that most affect the numbers, one short sentence each; never facts the person stated, raw or cooked weights, or the source", .maximumCount(6))
    var assumptions: [String]

    @Guide(description: "Only when the description names it or the photos clearly show it: the restaurant, store or brand that made or sold the whole meal. Otherwise leave it out, including for homemade food made with branded ingredients.")
    var source: String?
}

@Generable(description: "One separate food or drink in the meal")
struct EstimatedItemOutput: Codable, Equatable, Sendable {
    @Guide(description: "Short food name, e.g. 'White rice'")
    var name: String

    @Guide(description: "One real serving as a label or menu states it, e.g. '1 packet (70 g)', '1 oz (28 g)', '100 g', '1 cup', '1 slice'; never '1 g' or '1 ml'. For a stated weight of rice, grains, pasta, noodles, legumes or meat, end with raw or cooked, e.g. '100 g raw'")
    var serving: String

    @Guide(description: "Weight of one serving in grams (ml for drinks); a real serving, never 1", .range(0...3000))
    var servingGrams: Double

    @Guide(description: "Only when the person states the weight they ate (e.g. '75 g of chips'): that weight in grams. Otherwise leave it out.", .range(0...5000))
    var eatenGrams: Double?

    @Guide(description: "How many servings were eaten, e.g. 3 for three packets or 0.5 for half", .range(0...50))
    var servings: Double

    @Guide(description: "kcal in ONE serving", .range(0...5000))
    var caloriesPerServing: Double

    @Guide(description: "Protein in grams in ONE serving", .range(0...500))
    var proteinPerServing: Double

    @Guide(description: "Carbohydrates in grams in ONE serving", .range(0...500))
    var carbsPerServing: Double

    @Guide(description: "Fat in grams in ONE serving", .range(0...500))
    var fatPerServing: Double

    @Guide(description: "Fiber in grams in ONE serving", .range(0...100))
    var fiberPerServing: Double

    @Guide(description: "low when guessing the portion or ingredients")
    var confidence: EstimateConfidence
}

@Generable(description: "Nutrition estimate for everything shown and described")
struct MealEstimateOutput: Codable, Equatable, Sendable {
    @Guide(description: "true only when there is no food or drink at all")
    var notFood: Bool

    @Guide(description: "Short title for the whole meal, e.g. 'Chicken Burrito Bowl'")
    var name: String

    @Guide(.maximumCount(15))
    var items: [EstimatedItemOutput]

    @Guide(description: "The guesses that most affect the numbers, one short sentence each; never facts the person stated, raw or cooked weights, or the source", .maximumCount(6))
    var assumptions: [String]

    @Guide(description: "Only when the description names it or the photos clearly show it: the restaurant, store or brand that made or sold the whole meal. Otherwise leave it out, including for homemade food made with branded ingredients.")
    var source: String?
}

extension MealEstimateOutput {
    var mealEstimate: MealEstimate {
        MealEstimate(
            notFood: notFood,
            name: name,
            items: items.map {
                EstimatedItem(
                    name: $0.name,
                    isDrink: false,
                    containerMl: 0,
                    fillFraction: 0,
                    iceFraction: 0,
                    serving: $0.serving,
                    servingGrams: $0.servingGrams,
                    eatenGrams: $0.eatenGrams,
                    servings: $0.servings,
                    caloriesPerServing: $0.caloriesPerServing,
                    proteinPerServing: $0.proteinPerServing,
                    carbsPerServing: $0.carbsPerServing,
                    fatPerServing: $0.fatPerServing,
                    fiberPerServing: $0.fiberPerServing,
                    caffeineMgPerServing: 0,
                    abvPercent: 0,
                    confidence: $0.confidence
                )
            },
            assumptions: assumptions,
            source: source
        )
    }
}

struct MacroTotals: Equatable, Sendable {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0
    var grams: Double = 0

    static func + (lhs: MacroTotals, rhs: MacroTotals) -> MacroTotals {
        MacroTotals(
            calories: lhs.calories + rhs.calories,
            protein: lhs.protein + rhs.protein,
            carbs: lhs.carbs + rhs.carbs,
            fat: lhs.fat + rhs.fat,
            fiber: lhs.fiber + rhs.fiber,
            grams: lhs.grams + rhs.grams
        )
    }

    func scaled(by multiplier: Double) -> MacroTotals {
        MacroTotals(
            calories: calories * multiplier,
            protein: protein * multiplier,
            carbs: carbs * multiplier,
            fat: fat * multiplier,
            fiber: fiber * multiplier,
            grams: grams * multiplier
        )
    }
}

extension EstimatedItem {
    var perServing: MacroTotals {
        MacroTotals(
            calories: caloriesPerServing,
            protein: proteinPerServing,
            carbs: carbsPerServing,
            fat: fatPerServing,
            fiber: fiberPerServing,
            grams: servingGrams
        )
    }

    var drinkVolumeML: Double? {
        guard isDrink, containerMl > 0, fillFraction > 0 else { return nil }
        return containerMl * min(fillFraction, 1) * (1 - min(iceFraction, 1))
    }

    // A powder's serving weighs only the powder ("1 scoop (32 g)"), so dividing the drink's volume by it
    // counts a dozen scoops. Spreading the volume over the servings keeps the count right.
    var sizedToDrink: EstimatedItem {
        guard let drinkVolumeML else { return self }
        let volume = max(drinkVolumeML, eatenGrams ?? 0)
        let statesGrams = serving.contains(/\d\s*g\b/) && !isVolume
        guard statesGrams, servingGrams > 0, servingGrams != 100, servingGrams < volume * 0.25 else { return self }
        if let eatenGrams, eatenGrams > 0, eatenGrams < drinkVolumeML * 0.5 { return self }
        var item = self
        item.servingGrams = (amountEaten ?? volume) / (servings > 0 ? servings : 1)
        return item
    }

    var amountEaten: Double? {
        if let eatenGrams, eatenGrams > 0 { return eatenGrams }
        return drinkVolumeML
    }

    var weightUnit: String {
        isDrink || isVolume ? "ml" : "g"
    }

    var servingsEaten: Double {
        guard let amountEaten, servingGrams > 0 else { return servings }
        return amountEaten / servingGrams
    }

    var caffeineMg: Double {
        caffeineMgPerServing * servingsEaten
    }

    var totals: MacroTotals {
        perServing.scaled(by: servingsEaten)
    }

    var portionDescription: String {
        if let amountEaten, servingGrams > 0 {
            return "\(amountEaten.formatted(.number.precision(.fractionLength(0...1)))) \(weightUnit) of \(serving)"
        }
        let count = servings.formatted(.number.precision(.fractionLength(0...2)))
        return servings == 1 ? serving : "\(count) × \(serving)"
    }

    var sanityIssue: String? {
        MacroSanityCheck.issue(
            for: MacroSanityCheck.Values(
                calories: caloriesPerServing,
                protein: proteinPerServing,
                carbs: carbsPerServing,
                fat: fatPerServing,
                fiber: fiberPerServing,
                weight: servingGrams > 0 ? servingGrams : nil
            ),
            wording: .estimate
        )
    }
}

extension EstimatedItem {
    struct ParsedServing: Equatable {
        var amount: Double
        var unit: String
    }

    static func parseServing(_ serving: String) -> ParsedServing? {
        let withoutDetails = serving.replacing(/\s*\([^)]*\)/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let match = withoutDetails.wholeMatch(of: /(?:(\d+(?:[.,]\d+)?)(?:\/(\d+))?\s*)?([a-z][a-z ]*)/) else {
            return nil
        }
        var amount = match.1.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } ?? 1
        if let denominator = match.2.flatMap({ Double($0) }), denominator > 0 {
            amount /= denominator
        }
        var unit = String(match.3).trimmingCharacters(in: .whitespaces)
        let words = unit.split(separator: " ").map(String.init)
        guard amount > 0, !unit.isEmpty, words.count <= 2 else { return nil }
        if words.count == 2, weightUnits.contains(words[0]), weightStateWords.contains(words[1]) {
            unit = words[0]
        }
        return ParsedServing(amount: amount, unit: unit)
    }

    private static let weightUnits: Set<String> = ["g", "ml", "oz", "kg", "lb"]
    private static let weightStateWords: Set<String> = ["raw", "dry", "uncooked", "cooked"]

    var weightState: EstimateWeightState? {
        let words = Set(serving.lowercased().split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with: ["raw", "dry", "uncooked"]) { return .rawOrDry }
        if words.contains("cooked") { return .cooked }
        return nil
    }

    func hasStatedWeight(in description: String) -> Bool {
        if let eatenGrams, eatenGrams > 0 { return true }
        let stated = Set(Self.numbers(in: description))
        return Self.numbers(in: serving).contains { stated.contains($0) }
    }

    private static func numbers(in text: String) -> [Double] {
        text.matches(of: /\d+(?:[.,]\d+)?/).compactMap {
            Double($0.output.replacingOccurrences(of: ",", with: "."))
        }
    }

    var isVolume: Bool { Self.isVolume(serving) }

    static func isVolume(_ serving: String) -> Bool {
        parseServing(serving)?.unit == "ml" || serving.contains(/(?i)\d\s*(?:ml|l|fl\.?\s*oz)\b/)
    }
}

extension EstimatedItem {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        isDrink = try container.decodeIfPresent(Bool.self, forKey: .isDrink) ?? false
        containerMl = try container.decodeIfPresent(Double.self, forKey: .containerMl) ?? 0
        fillFraction = try container.decodeIfPresent(Double.self, forKey: .fillFraction) ?? 0
        iceFraction = try container.decodeIfPresent(Double.self, forKey: .iceFraction) ?? 0
        serving = try container.decode(String.self, forKey: .serving)
        servingGrams = try container.decode(Double.self, forKey: .servingGrams)
        eatenGrams = try container.decodeIfPresent(Double.self, forKey: .eatenGrams)
        servings = try container.decode(Double.self, forKey: .servings)
        caloriesPerServing = try container.decode(Double.self, forKey: .caloriesPerServing)
        proteinPerServing = try container.decode(Double.self, forKey: .proteinPerServing)
        carbsPerServing = try container.decode(Double.self, forKey: .carbsPerServing)
        fatPerServing = try container.decode(Double.self, forKey: .fatPerServing)
        fiberPerServing = try container.decode(Double.self, forKey: .fiberPerServing)
        caffeineMgPerServing = try container.decodeIfPresent(Double.self, forKey: .caffeineMgPerServing) ?? 0
        abvPercent = try container.decodeIfPresent(Double.self, forKey: .abvPercent) ?? 0
        confidence = try container.decode(EstimateConfidence.self, forKey: .confidence)
    }
}

struct EstimateSummary: Codable, Equatable {
    var userDescription: String? = nil
    var photoCount = 0
    var isLowConfidence: Bool
    var singlePortion: EstimatedPortion? = nil
    var source: String? = nil
    var assumptions: [String]
}

extension MealEstimate {
    var totals: MacroTotals {
        items.reduce(MacroTotals()) { $0 + $1.totals }
    }

    func summary(description: String) -> EstimateSummary {
        let iceLines = iceAssumptions
        let modelLines =
            iceLines.isEmpty
            ? assumptions : assumptions.filter { !$0.lowercased().hasPrefix("ice fraction") }
        return EstimateSummary(
            isLowConfidence: items.contains { $0.confidence == .low },
            singlePortion: items.count == 1 ? items.first?.estimatedPortion : nil,
            assumptions: modelLines + iceLines + weightStateAssumptions(description: description)
        )
    }

    private var iceAssumptions: [String] {
        items
            .filter { $0.drinkVolumeML != nil && $0.iceFraction >= 0.05 && ($0.eatenGrams ?? 0) <= 0 }
            .map { item in
                let share = (min(item.iceFraction, 1) * 20).rounded() / 20
                let percent = share.formatted(.percent.precision(.fractionLength(0)))
                return items.count == 1
                    ? String(localized: "Ice not counted: about \(percent)")
                    : String(localized: "Ice not counted: about \(percent) (\(item.name))")
            }
    }

    func weightStateAssumptions(description: String) -> [String] {
        [EstimateWeightState.rawOrDry, .cooked].compactMap { state in
            let names = items
                .filter { $0.weightState == state && $0.hasStatedWeight(in: description) }
                .map(\.name)
            guard !names.isEmpty else { return nil }
            let list = names.formatted(.list(type: .and))
            return switch state {
            case .rawOrDry: String(localized: "Raw or dry weight: \(list)")
            case .cooked: String(localized: "Cooked weight: \(list)")
            }
        }
    }

    var quickLogPortion: EstimatedItem.ParsedServing {
        let fallback = EstimatedItem.ParsedServing(amount: 1, unit: "serving")
        guard items.count == 1, let item = items.first else { return fallback }
        if let amount = item.amountEaten {
            return EstimatedItem.ParsedServing(amount: amount, unit: item.weightUnit)
        }
        guard item.servings > 0 else { return fallback }
        guard let serving = EstimatedItem.parseServing(item.serving) else {
            return EstimatedItem.ParsedServing(amount: item.servings, unit: "serving")
        }
        return EstimatedItem.ParsedServing(amount: serving.amount * item.servings, unit: serving.unit)
    }
}
