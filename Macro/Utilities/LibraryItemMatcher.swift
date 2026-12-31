//
//  LibraryItemMatcher.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/28/26.
//

import Foundation

struct LibraryCandidate: Equatable, Sendable {
    var id: UUID
    var name: String
    var source: String?
    var type: EntryType
    var servingSize: Double
    var servingUnit: String?
    var servingUnitPlural: String?
    var servingWeight: Double?
    var servingWeightUnit: String
    var perServing: MacroTotals
    var seedKey: String? = nil
}

extension LibraryCandidate {
    init(_ food: FoodItem) {
        self.init(
            id: food.id,
            name: food.name,
            source: food.source?.source,
            type: food.type,
            servingSize: food.servingSize,
            servingUnit: food.servingUnit?.unit,
            servingUnitPlural: food.servingUnit?.pluralVariant,
            servingWeight: food.servingWeight,
            servingWeightUnit: food.servingWeightUnit,
            perServing: MacroTotals(
                calories: food.calories,
                protein: food.protein,
                carbs: food.carbs,
                fat: food.fat,
                fiber: food.fiber,
                grams: food.servingWeight ?? 0
            ),
            seedKey: food.seedKey
        )
    }
}

struct EstimatedPortion: Codable, Equatable, Sendable {
    var name: String
    var amount: Double
    var unit: String
    var weight: Double?
    var weightUnit: String
}

extension EstimatedPortion {
    init(
        name: String,
        serving: String,
        servingGrams: Double,
        servings: Double,
        eatenGrams: Double?,
        weightUnit: String? = nil
    ) {
        let weightUnit = weightUnit ?? (EstimatedItem.isVolume(serving) ? "ml" : "g")
        self.name = name
        self.weightUnit = weightUnit
        if let eatenGrams, eatenGrams > 0 {
            amount = eatenGrams
            unit = weightUnit
            weight = eatenGrams
            return
        }
        if let parsed = EstimatedItem.parseServing(serving) {
            amount = parsed.amount * servings
            unit = parsed.unit
        } else {
            amount = servings
            unit = "serving"
        }
        weight = servingGrams > 0 ? servingGrams * servings : nil
    }
}

extension EstimatedItem {
    var estimatedPortion: EstimatedPortion {
        EstimatedPortion(
            name: name,
            serving: serving,
            servingGrams: servingGrams,
            servings: servings,
            eatenGrams: amountEaten,
            weightUnit: weightUnit
        )
    }
}

struct LibraryMatch: Equatable, Sendable {
    var foodID: UUID
    var quantity: Double
    var unit: String
    var servings: Double
    var macros: MacroTotals
    var isAlias = false
}

enum LibraryItemMatcher {
    static let minimumCoverage = 0.6
    static let sameSourceCoverage = 0.5

    private static let fillerWords: Set<String> = ["a", "an", "and", "the", "of", "with", "in", "on", "or"]
    private static let genericUnits: Set<String> = ["serving", "servings", "portion", "portions"]
    private static let measureWords: Set<String> = [
        "g", "gram", "grams", "kg", "mg", "ml", "l", "liter", "liters", "litre", "litres", "oz", "ounce", "ounces",
        "fl", "lb", "lbs", "pound", "pounds", "cup", "cups", "tbsp", "tablespoon", "tablespoons", "tsp", "teaspoon",
        "teaspoons",
    ]

    private struct Score: Comparable {
        var sameSource: Bool
        var coverage: Double

        static func < (lhs: Score, rhs: Score) -> Bool {
            if lhs.sameSource != rhs.sameSource { return !lhs.sameSource }
            return lhs.coverage < rhs.coverage
        }
    }

    static let maximumDensityRatio = 2.0
    static let minimumDensity = 0.3

    static func match(
        _ portion: EstimatedPortion,
        calories: Double? = nil,
        source: String?,
        in candidates: [LibraryCandidate]
    ) -> LibraryMatch? {
        for candidate in ranked(portion, source: source, in: candidates) {
            guard !densitiesDiffer(portion, calories: calories, candidate) else { continue }
            if let match = convert(portion, to: candidate) { return match }
        }
        guard let alias = DrinkAliases.match(in: portion.name) else { return nil }
        for candidate in candidates where candidate.type == .drink && candidate.seedKey == alias.key {
            guard !densitiesDiffer(portion, calories: calories, candidate) else { continue }
            if var match = convert(portion, to: candidate) {
                match.isAlias = true
                return match
            }
        }
        return nil
    }

    static func weightUnit(of portion: EstimatedPortion, for food: LibraryCandidate) -> String {
        food.type == .drink && portion.weightUnit == "g" ? "ml" : portion.weightUnit
    }

    static func densitiesDiffer(_ portion: EstimatedPortion, calories: Double?, _ food: LibraryCandidate) -> Bool {
        guard let calories, let weight = portion.weight, weight > 0 else { return false }
        let unit = (food.servingUnit ?? "").lowercased()
        let foodGrams = ["g", "ml"].contains(unit) ? food.servingSize : food.servingWeight ?? 0
        guard foodGrams > 0 else { return false }
        let estimate = calories / weight
        let library = food.perServing.calories / foodGrams
        guard max(estimate, library) >= minimumDensity else { return false }
        return max(estimate, library) / max(min(estimate, library), 0.01) > maximumDensityRatio
    }

    static func ranked(
        _ portion: EstimatedPortion,
        source: String?,
        in candidates: [LibraryCandidate]
    ) -> [LibraryCandidate] {
        let itemSource = words(in: source ?? "")
        let brandCandidates = itemSource.isEmpty ? [] : candidates.filter { candidate in
            let foodSource = words(in: candidate.source ?? "")
            return (!foodSource.isEmpty && sourcesMatch(itemSource, foodSource))
                || contains(words(in: candidate.name), all: itemSource)
        }
        return candidates
            .compactMap { candidate in
                score(portion.name, itemSource: itemSource, candidate, brandCandidates: brandCandidates)
                    .map { (candidate, $0) }
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    static func convert(_ portion: EstimatedPortion, to food: LibraryCandidate) -> LibraryMatch? {
        let foodUnit = food.servingUnit ?? "serving"
        let portionWeightUnit = weightUnit(of: portion, for: food)
        var servings: Double?
        var quantity = 0.0
        var unit = foodUnit

        if !genericUnits.contains(portion.unit.lowercased()), food.servingSize > 0,
            unitsMatch(portion.unit, foodUnit) || food.servingUnitPlural.map({ unitsMatch(portion.unit, $0) }) == true
        {
            servings = portion.amount / food.servingSize
            quantity = portion.amount
        } else if let weight = portion.weight, weight > 0 {
            if unitsMatch(foodUnit, portionWeightUnit), food.servingSize > 0 {
                servings = weight / food.servingSize
                quantity = weight
            } else if let foodWeight = food.servingWeight, foodWeight > 0,
                unitsMatch(food.servingWeightUnit, portionWeightUnit)
            {
                let multiplier = weight / foodWeight
                servings = multiplier
                if unitsMatch(portion.unit, portion.weightUnit) || food.type == .drink {
                    quantity = weight
                    unit = food.servingWeightUnit
                } else {
                    quantity = multiplier * food.servingSize
                }
            }
        }

        if servings == nil, genericUnits.contains(foodUnit.lowercased()), (food.servingWeight ?? 0) <= 0,
            food.servingSize > 0, isCount(portion.unit), isSinglePiece(food.name, unit: portion.unit)
        {
            servings = portion.amount / food.servingSize
            quantity = portion.amount
        }

        guard let servings, servings > 0, servings.isFinite else { return nil }
        return LibraryMatch(
            foodID: food.id,
            quantity: quantity,
            unit: unit,
            servings: servings,
            macros: food.perServing.scaled(by: servings)
        )
    }

    private static func score(
        _ itemName: String,
        itemSource: [String],
        _ candidate: LibraryCandidate,
        brandCandidates: [LibraryCandidate]
    ) -> Score? {
        let foodSource = words(in: candidate.source ?? "")
        let bothSourced = !itemSource.isEmpty && !foodSource.isEmpty
        let sameSource = bothSourced && sourcesMatch(itemSource, foodSource)
        if bothSourced && !sameSource { return nil }

        let brand = Set(itemSource + foodSource)
        var itemWords = nameWords(itemName, removing: brand)
        var foodWords = nameWords(candidate.name, removing: brand)

        if itemWords.isEmpty {
            guard brandCandidates.count == 1, brandCandidates.first?.id == candidate.id else { return nil }
            return Score(sameSource: true, coverage: sameSourceCoverage)
        }
        if foodWords.isEmpty {
            itemWords = nameWords(itemName, removing: [])
            foodWords = nameWords(candidate.name, removing: [])
        }

        let isSameBrand = sameSource || brandCandidates.contains { $0.id == candidate.id }
        guard let coverage = coverage(itemWords, foodWords, relaxed: isSameBrand) else { return nil }
        return Score(sameSource: isSameBrand, coverage: coverage)
    }

    private static func coverage(_ lhs: [String], _ rhs: [String], relaxed: Bool) -> Double? {
        let (shorter, longer) = lhs.count <= rhs.count ? (lhs, rhs) : (rhs, lhs)
        guard !shorter.isEmpty, contains(longer, all: shorter) else { return nil }
        if shorter.count == 1, longer.count > 1, !relaxed { return nil }
        let value = Double(shorter.count) / Double(longer.count)
        return value >= (relaxed ? sameSourceCoverage : minimumCoverage) ? value : nil
    }

    private static func isCount(_ unit: String) -> Bool {
        let words = FoodSearch.words(in: unit)
        return !words.isEmpty && !words.contains { measureWords.contains($0) }
    }

    private static func isSinglePiece(_ foodName: String, unit: String) -> Bool {
        guard !foodName.contains(where: \.isNumber) else { return false }
        let unitWords = Set(FoodSearch.words(in: unit).flatMap { [$0] + FoodSearch.singulars(of: $0) })
        return !FoodSearch.words(in: foodName).contains { word in
            !unitWords.contains(word) && FoodSearch.singulars(of: word).contains { unitWords.contains($0) }
        }
    }

    private static func sourcesMatch(_ lhs: [String], _ rhs: [String]) -> Bool {
        if lhs == rhs { return true }
        if lhs.starts(with: rhs) || rhs.starts(with: lhs) { return true }
        func initials(_ words: [String]) -> String { String(words.compactMap(\.first)) }
        if lhs.count == 1, rhs.count > 1, lhs[0] == initials(rhs) { return true }
        if rhs.count == 1, lhs.count > 1, rhs[0] == initials(lhs) { return true }
        return false
    }

    private static func contains(_ words: [String], all required: [String]) -> Bool {
        required.allSatisfy { word in words.contains { sameWord($0, word) } }
    }

    private static func sameWord(_ lhs: String, _ rhs: String) -> Bool {
        lhs == rhs || FoodSearch.singulars(of: lhs).contains(rhs) || FoodSearch.singulars(of: rhs).contains(lhs)
    }

    private static func unitsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let lhs = words(in: lhs)
        let rhs = words(in: rhs)
        guard !lhs.isEmpty, lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { sameWord($0, $1) }
    }

    private static func words(in text: String) -> [String] {
        FoodSearch.words(in: text).filter { !fillerWords.contains($0) }
    }

    private static func nameWords(_ name: String, removing brand: Set<String>) -> [String] {
        var seen = Set<String>()
        return words(in: name).filter { word in
            !brand.contains { sameWord($0, word) } && seen.insert(word).inserted
        }
    }
}
