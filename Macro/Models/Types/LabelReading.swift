//
//  LabelReading.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

import Foundation
import FoundationModels

@Generable
enum LabelStyle: String, Codable, Sendable {
    case nutritionFacts
    case european
}

@Generable
enum LabelBasis: String, Codable, Sendable {
    case perServing
    case per100g
    case per100ml
}

@Generable(description: "Values copied from a nutrition label, exactly as printed")
struct LabelReading: Codable, Equatable, Sendable {
    @Guide(description: "true only when a nutrition facts or nutrition information panel is readable")
    var foundLabel: Bool

    @Guide(description: "nutritionFacts for US or Canadian 'Nutrition Facts' panels (total carbohydrate includes fiber); european for 'Nutrition Information' panels with per 100 g values, kJ, 'of which sugars' (carbohydrate excludes fibre)")
    var style: LabelStyle

    @Guide(description: "perServing when the values are for one serving, pack or portion; per100g or per100ml only when the label has no per serving, pack or portion column")
    var basis: LabelBasis

    @Guide(description: "The 'Serving size' line exactly as printed: an amount and unit, often with a weight in brackets. Never the 'servings per container' line.")
    var servingText: String?

    @Guide(description: "The number at the start of the serving size, as printed (a whole number, decimal or fraction)")
    var servingQuantity: String?

    @Guide(description: "The unit word of the serving size as printed (a container, piece or measure). Leave out when the serving size is only a weight.")
    var servingUnit: String?

    @Guide(description: "The weight or volume of one serving with its unit as printed. When the serving is the whole can, bottle or pack, its size from the front of the package.")
    var servingWeight: String?

    @Guide(description: "The Calories or kcal number in the chosen column, as printed. Leave out if not printed.")
    var calories: String?

    @Guide(description: "The kJ number in the chosen column, as printed. Leave out if not printed.")
    var kilojoules: String?

    @Guide(description: "The total fat amount in the chosen column, with its unit, as printed")
    var fat: String?

    @Guide(description: "The total carbohydrate amount in the chosen column, with its unit, as printed")
    var carbohydrate: String?

    @Guide(description: "The dietary fiber or fibre amount in the chosen column, with its unit, as printed")
    var fiber: String?

    @Guide(description: "The protein amount in the chosen column, with its unit, as printed")
    var protein: String?

    @Guide(description: "Only when the label prints the word caffeine with an amount: that amount with its unit")
    var caffeine: String?

    @Guide(description: "Only when the package prints an alcohol by volume percentage: that percentage")
    var alcohol: String?
}

extension LabelReading {
    private enum CodingKeys: String, CodingKey {
        case foundLabel, style, basis, servingText, servingQuantity, servingUnit, servingWeight
        case calories, kilojoules, fat, carbohydrate, fiber, protein, caffeine, alcohol
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        foundLabel = try container.decodeIfPresent(Bool.self, forKey: .foundLabel) ?? true
        style = try container.decodeIfPresent(LabelStyle.self, forKey: .style) ?? .nutritionFacts
        basis = try container.decodeIfPresent(LabelBasis.self, forKey: .basis) ?? .perServing
        servingText = try container.decodeIfPresent(String.self, forKey: .servingText)
        servingQuantity = try container.decodeIfPresent(String.self, forKey: .servingQuantity)
        servingUnit = try container.decodeIfPresent(String.self, forKey: .servingUnit)
        servingWeight = try container.decodeIfPresent(String.self, forKey: .servingWeight)
        calories = try container.decodeIfPresent(String.self, forKey: .calories)
        kilojoules = try container.decodeIfPresent(String.self, forKey: .kilojoules)
        fat = try container.decodeIfPresent(String.self, forKey: .fat)
        carbohydrate = try container.decodeIfPresent(String.self, forKey: .carbohydrate)
        fiber = try container.decodeIfPresent(String.self, forKey: .fiber)
        protein = try container.decodeIfPresent(String.self, forKey: .protein)
        caffeine = try container.decodeIfPresent(String.self, forKey: .caffeine)
        alcohol = try container.decodeIfPresent(String.self, forKey: .alcohol)
    }
}

enum LabelConversion: String, Codable, Sendable {
    case fiberAddedToCarbs
    case kjToKcal
    case per100g
    case sizeFromPackage
}

enum LabelTextCheck: String, Codable, Sendable {
    case none
    case words
    case numbers
}

struct LabelFill: Codable, Equatable, Sendable {
    var servingAmount: Double?
    var servingUnit: String?
    var servingPlural: String?
    var servingWeight: Double?
    var servingWeightUnit: String?
    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var fiber: Double?
    var caffeine: Double?
    var abv: Double?
    var conversions: [LabelConversion] = []
    var droppedFields: [String] = []

    var hasNutrition: Bool {
        [calories, protein, carbs, fat, fiber].contains { $0 != nil }
    }
}

extension LabelReading {
    func fill(text: String? = nil, check: LabelTextCheck = .numbers) -> LabelFill {
        var fill = LabelFill()
        let checker = LabelTextChecker(text: check == .none ? nil : text, checksNumbers: check == .numbers)

        func value(_ raw: String?, _ name: String, requires word: String? = nil) -> Double? {
            guard let raw, !LabelParsing.numbers(in: raw).isEmpty else { return nil }
            guard checker.isPrinted(raw, requires: word) else {
                fill.droppedFields.append(name)
                return nil
            }
            return LabelParsing.number(raw)
        }

        switch basis {
        case .per100g, .per100ml:
            fill.servingAmount = 1
            fill.servingUnit = "serving"
            fill.servingPlural = "servings"
            fill.servingWeight = 100
            fill.servingWeightUnit = basis == .per100ml ? "ml" : "g"
            fill.conversions.append(.per100g)
        case .perServing:
            fillServing(into: &fill, checker: checker, text: text)
        }

        if let kcal = value(calories, "calories") {
            fill.calories = kcal
        } else if let kj = value(kilojoules, "kilojoules") {
            fill.calories = (kj / 4.184).rounded()
            fill.conversions.append(.kjToKcal)
        }
        fill.protein = value(protein, "protein")
        fill.fat = value(fat, "fat")
        fill.fiber = value(fiber, "fiber")
        fill.carbs = value(carbohydrate, "carbohydrate")
        if style == .european, let carbs = fill.carbs, let fiber = fill.fiber, fiber > 0 {
            fill.carbs = LabelParsing.rounded(carbs + fiber)
            fill.conversions.append(.fiberAddedToCarbs)
        }
        fill.caffeine = value(caffeine, "caffeine", requires: "caffeine")
        fill.abv = value(alcohol, "alcohol", requires: "alc")
        return fill
    }

    private func fillServing(into fill: inout LabelFill, checker: LabelTextChecker, text: String?) {
        let weightText = servingWeight.flatMap { checker.isPrinted($0) ? $0 : nil }
        if servingWeight != nil, weightText == nil, !LabelParsing.numbers(in: servingWeight ?? "").isEmpty {
            fill.droppedFields.append("servingWeight")
        }
        let weight = weightText.flatMap(LabelParsing.weight)
        fill.servingWeight = weight?.amount
        fill.servingWeightUnit = weight?.unit

        guard let word = servingUnit.flatMap(LabelParsing.unitWord) else {
            fill.servingAmount = 1
            fill.servingUnit = "serving"
            fill.servingPlural = "servings"
            return
        }
        let units = LabelParsing.singularAndPlural(word)
        fill.servingUnit = units.singular
        fill.servingPlural = units.plural

        let printed = servingText.flatMap {
            LabelParsing.quantity(before: [word, units.singular, units.plural].compactMap(\.self), in: $0)
        }
        let modelQuantity = servingQuantity.flatMap { checker.isPrinted($0) ? LabelParsing.quantity($0) : nil }
        if let printed {
            fill.servingAmount = printed
        } else if let modelQuantity, modelQuantity != weight?.amount {
            fill.servingAmount = modelQuantity
        } else {
            fill.servingAmount = 1
        }

        if fill.servingWeight == nil, fill.servingAmount == 1, LabelParsing.containerUnits.contains(units.singular),
            let text, let size = LabelParsing.packageSize(in: text)
        {
            fill.servingWeight = size.amount
            fill.servingWeightUnit = size.unit
            fill.conversions.append(.sizeFromPackage)
        }
    }
}

nonisolated struct LabelTextChecker {
    private let printed: Set<Double>
    private let lowered: String
    private let isActive: Bool
    private let checksNumbers: Bool

    init(text: String?, checksNumbers: Bool) {
        isActive = text != nil
        self.checksNumbers = checksNumbers
        lowered = text?.lowercased() ?? ""
        printed = Set(LabelParsing.numbers(in: text ?? ""))
    }

    func isPrinted(_ value: String, requires word: String? = nil) -> Bool {
        guard isActive else { return true }
        if let word, !lowered.contains(word) { return false }
        guard checksNumbers else { return true }
        let numbers = LabelParsing.numbers(in: value)
        return !numbers.isEmpty && numbers.allSatisfy(printed.contains)
    }
}

nonisolated enum LabelParsing {
    static let containerUnits: Set<String> = [
        "can", "bottle", "pack", "packet", "bag", "pouch", "box", "carton", "jar", "tub",
    ]

    private static let unicodeFractions: [Character: Double] = [
        "½": 0.5, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 0.25, "¾": 0.75, "⅛": 0.125,
    ]

    static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    // "1,080 kcal" / "1,046 kJ" are thousands; "0,5 g" / "12,30 g" are decimal commas.
    static func normalizedDecimals(_ text: String) -> String {
        text.replacing(/(\d+)((?:,\d{3})+)(?!\d|,\d)/) { match in
            match.output.1 == "0" ? match.output.0 : Substring(match.output.1 + match.output.2.filter { $0 != "," })
        }
        .replacingOccurrences(of: ",", with: ".")
    }

    static func numbers(in text: String) -> [Double] {
        normalizedDecimals(text)
            .matches(of: /\d+(?:\.\d+)?/)
            .compactMap { Double($0.output) }
    }

    static func number(_ text: String) -> Double? {
        let cleaned = normalizedDecimals(text)
        guard let match = cleaned.firstMatch(of: /(<|less than)?\s*(\d+(?:\.\d+)?)/.ignoresCase()) else {
            return nil
        }
        guard let value = Double(match.output.2) else { return nil }
        return rounded(match.output.1 == nil ? value : value / 2)
    }

    static func quantity(_ text: String) -> Double? {
        var total = 0.0
        var found = false
        var remaining = text.trimmingCharacters(in: .whitespaces)
        for (character, value) in unicodeFractions where remaining.contains(character) {
            total += value
            found = true
            remaining = remaining.replacingOccurrences(of: String(character), with: " ")
        }
        if let match = remaining.firstMatch(of: /(\d+)\s*\/\s*(\d+)/),
            let numerator = Double(match.output.1), let denominator = Double(match.output.2), denominator > 0
        {
            total += numerator / denominator
            found = true
            remaining.removeSubrange(match.range)
        }
        if let match = normalizedDecimals(remaining).firstMatch(of: /\d+(?:\.\d+)?/),
            let value = Double(match.output)
        {
            total += value
            found = true
        }
        return found ? rounded(total) : nil
    }

    static func quantity(before units: [String], in text: String) -> Double? {
        let lowered = text.lowercased()
        for unit in units.sorted(by: { $0.count > $1.count }) {
            guard let range = lowered.range(of: unit) else { continue }
            let prefix = lowered[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            guard let match = prefix.firstMatch(of: /(?:^|[^\w.\/])([\d½⅓⅔¼¾⅛][\d½⅓⅔¼¾⅛\/.,\s]*)$/) else {
                return nil
            }
            return quantity(String(match.output.1))
        }
        return nil
    }

    static func packageSize(in text: String) -> (amount: Double, unit: String)? {
        for line in text.lowercased().components(separatedBy: "\n") {
            let isSizeLine = line.contains("fl oz") || line.contains("net wt") || line.contains("net weight")
                || line.contains("net contents")
            guard isSizeLine, !line.contains("serving"), !line.contains("%") else { continue }
            if let size = weight(line) { return size }
        }
        return nil
    }

    static func weight(_ text: String) -> (amount: Double, unit: String)? {
        let lowered = normalizedDecimals(text.lowercased())
        let pattern = /(\d+(?:\.\d+)?)\s*(fl\.?\s*oz|ml|l\b|g\b|kg|oz)/
        let matches = lowered.matches(of: pattern)
        let metric = matches.first { ["ml", "l", "g", "kg"].contains(String($0.output.2)) }
        guard let match = metric ?? matches.first, let value = Double(match.output.1) else { return nil }
        let unit = match.output.2.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
        switch unit {
        case "ml": return (rounded(value), "ml")
        case "l": return (rounded(value * 1000), "ml")
        case "g": return (rounded(value), "g")
        case "kg": return (rounded(value * 1000), "g")
        case "floz": return ((value * 29.5735).rounded(), "ml")
        case "oz": return (rounded(value * 28.349523125), "g")
        default: return nil
        }
    }

    static func unitWord(_ text: String) -> String? {
        let word = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !word.isEmpty, !["g", "gram", "grams", "ml", "serving", "servings"].contains(word),
            word.rangeOfCharacter(from: .letters) != nil
        else { return nil }
        return word
    }

    static func singularAndPlural(_ word: String) -> (singular: String, plural: String?) {
        let invariable = ["oz", "fl oz", "tbsp", "tsp", "lb", "lbs", "g", "ml"]
        if invariable.contains(word) { return (word, nil) }
        let ieWords = ["cookie", "brownie", "pie", "smoothie", "veggie"]
        let singular: String
        if ieWords.contains(String(word.dropLast())) {
            singular = String(word.dropLast())
        } else if word.hasSuffix("ies"), word.count > 4 {
            singular = String(word.dropLast(3)) + "y"
        } else if ["ches", "shes", "xes", "sses"].contains(where: word.hasSuffix) {
            singular = String(word.dropLast(2))
        } else if word.hasSuffix("s"), !word.hasSuffix("ss") {
            singular = String(word.dropLast())
        } else {
            singular = word
        }
        let plural: String
        if ["ch", "sh", "x", "s"].contains(where: singular.hasSuffix) {
            plural = singular + "es"
        } else if singular.hasSuffix("y"), let before = singular.dropLast().last, !"aeiou".contains(before) {
            plural = String(singular.dropLast()) + "ies"
        } else {
            plural = singular + "s"
        }
        return (singular, plural)
    }
}
