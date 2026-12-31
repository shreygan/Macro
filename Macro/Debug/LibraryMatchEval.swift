//
//  LibraryMatchEval.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/28/26.
//

#if DEBUG
import SwiftUI

struct EvalLibraryFood: Codable {
    var name: String
    var source: String?
    var type: EntryType?
    var servingSize: Double?
    var servingUnit: String?
    var servingUnitPlural: String?
    var servingWeight: Double?
    var servingWeightUnit: String?
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?
    var expected: [String]?

    func candidate(id: UUID) -> LibraryCandidate {
        LibraryCandidate(
            id: id,
            name: name,
            source: source,
            type: type ?? .food,
            servingSize: servingSize ?? 1,
            servingUnit: servingUnit,
            servingUnitPlural: servingUnitPlural,
            servingWeight: servingWeight,
            servingWeightUnit: servingWeightUnit ?? "g",
            perServing: MacroTotals(
                calories: calories,
                protein: protein,
                carbs: carbs,
                fat: fat,
                fiber: fiber ?? 0,
                grams: servingWeight ?? 0
            )
        )
    }

    func isExpected(for result: EvalCaseResult) -> Bool {
        (expected ?? []).contains { $0 == result.mealID || $0 == result.id }
    }
}

struct EvalLibrary: Codable {
    var foods: [EvalLibraryFood]

    static func load() -> EvalLibrary? {
        guard let url = Bundle.main.url(forResource: "Evals", withExtension: "bundle")?.appending(path: "library.json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(EvalLibrary.self, from: data)
    }
}

extension EvalItemSummary {
    var estimatedPortion: EstimatedPortion {
        let serving = serving ?? Self.serving(fromPortion: portion, hasEatenGrams: eatenGrams != nil)
        let servings = servings ?? 1
        let servingGrams = servingGrams ?? (servings > 0 && eatenGrams == nil ? grams / servings : 0)
        return EstimatedPortion(
            name: name,
            serving: serving,
            servingGrams: servingGrams,
            servings: servings,
            eatenGrams: eatenGrams
        )
    }

    private static func serving(fromPortion portion: String, hasEatenGrams: Bool) -> String {
        if hasEatenGrams, let range = portion.range(of: " g of ") {
            return String(portion[range.upperBound...])
        }
        if let range = portion.range(of: " × ") {
            return String(portion[range.upperBound...])
        }
        return portion
    }
}

struct LibraryMatchReport {
    struct Match: Identifiable {
        var id: String
        var caseID: String
        var itemName: String
        var itemPortion: String
        var itemCalories: Double
        var foodName: String
        var quantity: Double
        var unit: String
        var calories: Double
        var isExpected: Bool
        var appliesAutomatically: Bool

        var line: String {
            let quantity = quantity.formatted(.number.precision(.fractionLength(0...2)))
            return "[Match] \(isExpected ? "✓" : "?")\(appliesAutomatically ? " AUTO" : "") \(caseID) | \(itemName) (\(itemPortion), \(Int(itemCalories)) kcal) → \(foodName) \(quantity) \(unit), \(Int(calories)) kcal"
        }
    }

    struct Miss: Identifiable {
        var id: String { "\(caseID)/\(foodName)" }
        var caseID: String
        var foodName: String
        var items: [String]

        var line: String { "[Match] ✗ \(caseID) | expected \(foodName) | items: \(items.joined(separator: ", "))" }
    }

    var matches: [Match] = []
    var misses: [Miss] = []
    var itemCount = 0

    var expectedCount: Int { matches.filter(\.isExpected).count + misses.count }
    var hitCount: Int { matches.filter(\.isExpected).count }
    var unexpectedCount: Int { matches.filter { !$0.isExpected }.count }
    var automaticCount: Int { matches.filter(\.appliesAutomatically).count }
    var unexpectedAutomaticCount: Int { matches.filter { $0.appliesAutomatically && !$0.isExpected }.count }

    var summaryLine: String {
        "[Match] SUMMARY hits \(hitCount)/\(expectedCount) | unexpected \(unexpectedCount) | auto \(automaticCount) (unexpected \(unexpectedAutomaticCount)) | items \(itemCount)"
    }

    init(results: [EvalCaseResult], library: EvalLibrary) {
        let foods = library.foods.map { (food: $0, candidate: $0.candidate(id: UUID())) }
        let candidates = foods.map(\.candidate)

        for result in results where result.error == nil {
            var matchedNames = Set<String>()
            for (index, item) in result.items.enumerated() {
                itemCount += 1
                guard let match = LibraryItemMatcher.match(
                    item.estimatedPortion, calories: item.calories, source: result.source, in: candidates
                ),
                    let food = foods.first(where: { $0.candidate.id == match.foodID })?.food
                else { continue }
                matchedNames.insert(food.name)
                let itemMacros = MacroTotals(
                    calories: item.calories,
                    protein: item.protein,
                    carbs: item.carbs,
                    fat: item.fat,
                    fiber: item.fiber
                )
                matches.append(
                    Match(
                        id: "\(result.id)/\(index)",
                        caseID: result.id,
                        itemName: item.name,
                        itemPortion: item.portion,
                        itemCalories: item.calories,
                        foodName: food.name,
                        quantity: match.quantity,
                        unit: match.unit,
                        calories: match.macros.calories,
                        isExpected: food.isExpected(for: result),
                        appliesAutomatically: LibrarySuggester.sourcesAgree(result.source, food.source)
                            && LibrarylessLogMatcher.macrosAgree(match.macros, itemMacros)
                    )
                )
            }
            for food in library.foods where food.isExpected(for: result) && !matchedNames.contains(food.name) {
                misses.append(Miss(caseID: result.id, foodName: food.name, items: result.items.map(\.name)))
            }
        }
    }

    func printLines() {
        matches.forEach { print($0.line) }
        misses.forEach { print($0.line) }
        print(summaryLine)
    }
}

struct LibraryMatchCard: View {
    let results: [EvalCaseResult]

    var body: some View {
        if let library = EvalLibrary.load() {
            let report = LibraryMatchReport(results: results, library: library)
            Card("Library Matching (\(library.foods.count) Foods)") {
                RowGroup(.divider) {
                    row("Expected Matches Found", "\(report.hitCount) / \(report.expectedCount)")
                    row("Other Matches", "\(report.unexpectedCount)")
                    row("Applied Automatically", "\(report.automaticCount)")
                    row("Applied Automatically, Not Expected", "\(report.unexpectedAutomaticCount)")
                    row("Items Checked", "\(report.itemCount)")
                    ForEach(report.misses) { miss in
                        BaseRowLayout(title: "Missed \(miss.foodName)", subtitle: "\(miss.caseID) · \(miss.items.joined(separator: ", "))") {
                            Spacer()
                        }
                    }
                    ForEach(report.matches) { match in
                        BaseRowLayout(
                            title: "\(match.itemName) → \(match.foodName)",
                            subtitle: "\(match.caseID) · \(match.quantity.formatted(.number.precision(.fractionLength(0...2)))) \(match.unit) · \(Int(match.calories)) vs \(Int(match.itemCalories)) kcal\(match.appliesAutomatically ? " · auto" : "")"
                        ) {
                            Spacer()
                            Image(systemName: match.isExpected ? "checkmark" : "questionmark")
                                .font(.rowValue)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ButtonRow(title: "Print to Console") {
                        report.printLines()
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        BaseRowLayout(title: title, fitsRightContent: true) {
            Text(value)
                .font(.rowValue)
                .foregroundStyle(.secondary)
        }
    }
}
#endif
