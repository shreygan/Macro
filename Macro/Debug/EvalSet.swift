//
//  EvalSet.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/26/26.
//

#if DEBUG
import Foundation
import FoundationModels

struct EvalMacros: Codable, Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?

    var totals: MacroTotals {
        MacroTotals(calories: calories, protein: protein, carbs: carbs, fat: fat, fiber: fiber ?? 0)
    }
}

struct EvalTruthItem: Codable, Equatable {
    var name: String
    var grams: Double?
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?
    var drink: Bool?
    var caffeineMg: Double?
    var abv: Double?
}

struct EvalTruth: Codable, Equatable {
    var basis: String
    var notes: String?
    var items: [EvalTruthItem]?
    var total: EvalMacros?

    var totals: MacroTotals {
        guard let items, !items.isEmpty else { return total?.totals ?? MacroTotals() }
        return items.reduce(MacroTotals()) {
            $0 + MacroTotals(
                calories: $1.calories,
                protein: $1.protein,
                carbs: $1.carbs,
                fat: $1.fat,
                fiber: $1.fiber ?? 0,
                grams: $1.grams ?? 0
            )
        }
    }
}

extension EvalTruth {
    var grams: Double? {
        guard let items, !items.isEmpty else { return nil }
        let weights = items.compactMap(\.grams)
        guard weights.count == items.count else { return nil }
        let total = weights.reduce(0, +)
        return total > 0 ? total : nil
    }
}

struct EvalPrompt: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var useContext: Bool?
    var portion: Double?
    var addedItems: [EvalTruthItem]?
    var photos: [String]?
    var routeTruth: EntryKind?
}

struct EvalContext: Codable, Equatable {
    var locationName: String?
    var capturedAt: String?
}

struct EvalMeal: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var kind: String
    var tags: [String]?
    var photos: [String]
    var context: EvalContext?
    var truth: EvalTruth?
    var prompts: [EvalPrompt]
    var notes: String?

    var folder: URL?

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, tags, photos, context, truth, prompts, notes
    }

    var isNotFood: Bool { kind == "notFood" }

    func isDrink(_ item: EvalTruthItem) -> Bool {
        item.drink ?? (kind == "drink")
    }

    var hasDrinkTruth: Bool {
        kind == "drink" || (truth?.items ?? []).contains { $0.drink != nil }
    }

    func routeTruth(for prompt: EvalPrompt) -> EntryKind? {
        if let routeTruth = prompt.routeTruth { return routeTruth }
        guard !isNotFood else { return nil }
        guard let items = truth(for: prompt)?.items, !items.isEmpty else {
            return kind == "drink" ? .drinksOnly : .hasFood
        }
        return items.allSatisfy(isDrink) ? .drinksOnly : .hasFood
    }

    func truthCaffeineMg(for prompt: EvalPrompt) -> Double? {
        let drinks = (truth(for: prompt)?.items ?? []).filter(isDrink)
        guard !drinks.isEmpty else { return nil }
        return drinks.reduce(0) { $0 + ($1.caffeineMg ?? 0) } * (prompt.portion ?? 1)
    }

    func truthABV(for prompt: EvalPrompt) -> Double? {
        let drinks = (truth(for: prompt)?.items ?? []).filter(isDrink)
        guard !drinks.isEmpty else { return nil }
        return drinks.compactMap(\.abv).max() ?? 0
    }

    func truthDrinkML(for prompt: EvalPrompt) -> Double? {
        let drinks = (truth(for: prompt)?.items ?? []).filter(isDrink)
        guard !drinks.isEmpty else { return nil }
        let volumes = drinks.compactMap(\.grams)
        guard volumes.count == drinks.count else { return nil }
        return volumes.reduce(0, +) * (prompt.portion ?? 1)
    }

    func truth(for prompt: EvalPrompt) -> EvalTruth? {
        guard var truth else { return nil }
        guard let added = prompt.addedItems, !added.isEmpty else { return truth }
        if let items = truth.items, !items.isEmpty {
            truth.items = items + added
        } else if let total = truth.total {
            let base = EvalTruthItem(
                name: name,
                calories: total.calories,
                protein: total.protein,
                carbs: total.carbs,
                fat: total.fat,
                fiber: total.fiber
            )
            truth.items = [base] + added
            truth.total = nil
        } else {
            truth.items = added
        }
        return truth
    }

    func prompt(id: String) -> EvalPrompt? {
        prompts.first { $0.id == id }
    }

    func photos(for prompt: EvalPrompt) -> [String] {
        prompt.photos ?? photos
    }

    var allPhotos: [String] {
        var names = photos
        for name in prompts.flatMap({ $0.photos ?? [] }) where !names.contains(name) {
            names.append(name)
        }
        return names
    }

    func request(for prompt: EvalPrompt) -> MealEstimateRequest {
        let usesContext = prompt.useContext ?? true
        return MealEstimateRequest(
            description: prompt.text,
            photos: photos(for: prompt).compactMap { name in folder.map { .file($0.appending(path: name)) } },
            locationName: usesContext ? context?.locationName : nil,
            capturedAt: usesContext ? context?.capturedAt.flatMap(Self.parseDate) : nil
        )
    }

    nonisolated private static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}

struct EvalSet {
    var meals: [EvalMeal] = []
    var loadErrors: [String] = []

    static func load() -> EvalSet {
        var set = EvalSet()
        guard let bundle = Bundle.main.url(forResource: "Evals", withExtension: "bundle") else {
            set.loadErrors.append("Evals.bundle isn't in this build.")
            return set
        }
        let mealsURL = bundle.appending(path: "meals")
        let folders =
            (try? FileManager.default.contentsOfDirectory(
                at: mealsURL,
                includingPropertiesForKeys: [.isDirectoryKey]
            )) ?? []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = folder.lastPathComponent
            guard !name.hasPrefix("_"), !name.hasPrefix("."),
                (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { continue }
            do {
                let data = try Data(contentsOf: folder.appending(path: "meal.json"))
                var meal = try JSONDecoder().decode(EvalMeal.self, from: data)
                meal.folder = folder
                if meal.id != name {
                    set.loadErrors.append("\(name): id '\(meal.id)' doesn't match the folder, using '\(name)'")
                    meal.id = name
                }
                let missing = meal.allPhotos.filter {
                    !FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
                }
                guard missing.isEmpty else {
                    set.loadErrors.append("\(name): missing \(missing.joined(separator: ", ")), skipped")
                    continue
                }
                set.meals.append(meal)
            } catch {
                set.loadErrors.append("\(name): \(error.localizedDescription)")
            }
        }
        return set
    }
}

struct EvalItemSummary: Codable, Equatable {
    var name: String
    var portion: String
    var grams: Double
    var calories: Double
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0
    var confidence: String
    var servings: Double? = nil
    var caloriesPerServing: Double? = nil
    var eatenGrams: Double? = nil
    var sanityIssue: String? = nil
    var serving: String? = nil
    var servingGrams: Double? = nil
    var weightState: String? = nil
    var containerMl: Double? = nil
    var fillFraction: Double? = nil
    var iceFraction: Double? = nil
    var drinkFlag: Bool? = nil
    var caffeineMg: Double? = nil
    var abv: Double? = nil

    var isDrink: Bool {
        drinkFlag ?? (containerMl != nil || serving.map { EstimatedItem.isVolume($0) } == true)
    }

    var amountDetail: String? {
        guard let containerMl, containerMl > 0 else { return nil }
        var parts = ["container \(Int(containerMl)) ml"]
        if let fillFraction { parts.append(String(format: "fill %.2f", fillFraction)) }
        if let iceFraction { parts.append(String(format: "ice %.0f%%", iceFraction * 100)) }
        return parts.joined(separator: " · ")
    }
}

struct EvalCaseResult: Codable, Identifiable, Equatable {
    var id: String { "\(mealID)/\(promptID)" }
    var mealID: String
    var promptID: String
    var kind: String
    var model: String
    var reasoning: String
    var promptVersion: String
    var seconds: Double?
    var error: String?

    var expectedNotFood: Bool
    var returnedNotFood: Bool?

    var truthCalories: Double?
    var truthProtein: Double?
    var truthCarbs: Double?
    var truthFat: Double?
    var truthItemCount: Int?
    var truthGrams: Double?

    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var grams: Double?
    var items: [EvalItemSummary] = []
    var assumptions: [String] = []

    var fiber: Double?
    var truthFiber: Double?
    var prompt = ""
    var promptText = ""
    var photos: [String] = []
    var locationName: String?
    var capturedAt: Date?
    var portion: Double = 1
    var greedy: Bool?
    var modelReasoning: String?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var reasoningEntries: Int?
    var readLabelText: Bool?
    var photoText: [PhotoText] = []
    var textSeconds: Double?
    var source: String?
    var truthDrinkML: Double?
    var truthCaffeineMg: Double?
    var truthABV: Double?

    var caffeineMg: Double? {
        let values = items.compactMap(\.caffeineMg)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    var abv: Double? {
        let values = items.filter(\.isDrink).compactMap(\.abv)
        return values.isEmpty ? nil : values.max()
    }

    var drinkML: Double? {
        let drinks = items.filter(\.isDrink)
        return drinks.isEmpty ? nil : drinks.reduce(0) { $0 + $1.grams }
    }

    var drinkErrorPercent: Double? {
        guard let truthDrinkML, truthDrinkML > 0 else { return nil }
        return ((drinkML ?? 0) - truthDrinkML) / truthDrinkML * 100
    }

    var calorieErrorPercent: Double? {
        guard let calories, let truthCalories, truthCalories > 0 else { return nil }
        return (calories - truthCalories) / truthCalories * 100
    }

    var gramsErrorPercent: Double? {
        guard let grams, let truthGrams, truthGrams > 0 else { return nil }
        return (grams - truthGrams) / truthGrams * 100
    }

    var line: String {
        var parts = ["[Eval] \(id)", model, reasoning, greedy == true ? "greedy" : "random"]
        if readLabelText == true {
            parts.append("labels \(photoText.filter(\.isNutritionLabel).count)/\(photos.count)")
        }
        if let error {
            parts.append("ERROR \(error)")
        } else if expectedNotFood {
            parts.append(returnedNotFood == true ? "notFood ✓" : "notFood ✗ (\(Int(calories ?? 0)) kcal)")
        } else if let calories, let truthCalories {
            let error = calorieErrorPercent.map { String(format: "%+.0f%%", $0) } ?? "-"
            parts.append("\(Int(calories))/\(Int(truthCalories)) kcal \(error)")
            parts.append(
                String(
                    format: "P %.0f/%.0f C %.0f/%.0f F %.0f/%.0f",
                    protein ?? 0, truthProtein ?? 0, carbs ?? 0, truthCarbs ?? 0, fat ?? 0, truthFat ?? 0
                )
            )
            if let truthGrams {
                let error = gramsErrorPercent.map { String(format: "%+.0f%%", $0) } ?? "-"
                parts.append("size \(Int(grams ?? 0))/\(Int(truthGrams)) g \(error)")
            }
            if let truthDrinkML {
                let error = drinkErrorPercent.map { String(format: "%+.0f%%", $0) } ?? "-"
                let detail = items.compactMap(\.amountDetail).joined(separator: "; ")
                parts.append("drink \(Int(drinkML ?? 0))/\(Int(truthDrinkML)) ml \(error)\(detail.isEmpty ? "" : " (\(detail))")")
            } else if let detail = items.compactMap(\.amountDetail).first {
                parts.append("drink on non-drink meal (\(detail))")
            }
            if let truthCaffeineMg, let caffeineMg {
                parts.append("caffeine \(Int(caffeineMg))/\(Int(truthCaffeineMg)) mg")
            }
            if let truthABV, let abv {
                parts.append(String(format: "ABV %.1f/%.1f%%", abv, truthABV))
            }
            parts.append("items \(items.count)/\(truthItemCount.map(String.init) ?? "-")")
            parts.append("source \(source ?? "-")")
        }
        if let reasoningTokens, let outputTokens {
            parts.append("tokens \(reasoningTokens) reasoning / \(outputTokens) out")
        }
        if let reasoningEntries {
            parts.append(reasoningEntries > 0 ? "reasoned" : "no reasoning")
        }
        if let seconds { parts.append(String(format: "%.1fs", seconds)) }
        return parts.joined(separator: " | ")
    }
}

extension EvalCaseResult {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mealID = try container.decode(String.self, forKey: .mealID)
        promptID = try container.decode(String.self, forKey: .promptID)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
        reasoning = try container.decodeIfPresent(String.self, forKey: .reasoning) ?? ""
        promptVersion = try container.decodeIfPresent(String.self, forKey: .promptVersion) ?? ""
        seconds = try container.decodeIfPresent(Double.self, forKey: .seconds)
        error = try container.decodeIfPresent(String.self, forKey: .error)
        expectedNotFood = try container.decodeIfPresent(Bool.self, forKey: .expectedNotFood) ?? false
        returnedNotFood = try container.decodeIfPresent(Bool.self, forKey: .returnedNotFood)
        truthCalories = try container.decodeIfPresent(Double.self, forKey: .truthCalories)
        truthProtein = try container.decodeIfPresent(Double.self, forKey: .truthProtein)
        truthCarbs = try container.decodeIfPresent(Double.self, forKey: .truthCarbs)
        truthFat = try container.decodeIfPresent(Double.self, forKey: .truthFat)
        truthItemCount = try container.decodeIfPresent(Int.self, forKey: .truthItemCount)
        truthGrams = try container.decodeIfPresent(Double.self, forKey: .truthGrams)
        calories = try container.decodeIfPresent(Double.self, forKey: .calories)
        protein = try container.decodeIfPresent(Double.self, forKey: .protein)
        carbs = try container.decodeIfPresent(Double.self, forKey: .carbs)
        fat = try container.decodeIfPresent(Double.self, forKey: .fat)
        grams = try container.decodeIfPresent(Double.self, forKey: .grams)
        items = try container.decodeIfPresent([EvalItemSummary].self, forKey: .items) ?? []
        assumptions = try container.decodeIfPresent([String].self, forKey: .assumptions) ?? []
        source = try container.decodeIfPresent(String.self, forKey: .source)
        fiber = try container.decodeIfPresent(Double.self, forKey: .fiber)
        truthFiber = try container.decodeIfPresent(Double.self, forKey: .truthFiber)
        prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        promptText = try container.decodeIfPresent(String.self, forKey: .promptText) ?? ""
        photos = try container.decodeIfPresent([String].self, forKey: .photos) ?? []
        locationName = try container.decodeIfPresent(String.self, forKey: .locationName)
        capturedAt = try container.decodeIfPresent(Date.self, forKey: .capturedAt)
        portion = try container.decodeIfPresent(Double.self, forKey: .portion) ?? 1
        greedy = try container.decodeIfPresent(Bool.self, forKey: .greedy)
        modelReasoning = try container.decodeIfPresent(String.self, forKey: .modelReasoning)
        outputTokens = try container.decodeIfPresent(Int.self, forKey: .outputTokens)
        reasoningTokens = try container.decodeIfPresent(Int.self, forKey: .reasoningTokens)
        reasoningEntries = try container.decodeIfPresent(Int.self, forKey: .reasoningEntries)
        readLabelText = try container.decodeIfPresent(Bool.self, forKey: .readLabelText)
        photoText = try container.decodeIfPresent([PhotoText].self, forKey: .photoText) ?? []
        textSeconds = try container.decodeIfPresent(Double.self, forKey: .textSeconds)
        truthDrinkML = try container.decodeIfPresent(Double.self, forKey: .truthDrinkML)
        truthCaffeineMg = try container.decodeIfPresent(Double.self, forKey: .truthCaffeineMg)
        truthABV = try container.decodeIfPresent(Double.self, forKey: .truthABV)
    }
}

extension EvalItemSummary {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        portion = try container.decodeIfPresent(String.self, forKey: .portion) ?? ""
        grams = try container.decodeIfPresent(Double.self, forKey: .grams) ?? 0
        calories = try container.decodeIfPresent(Double.self, forKey: .calories) ?? 0
        protein = try container.decodeIfPresent(Double.self, forKey: .protein) ?? 0
        carbs = try container.decodeIfPresent(Double.self, forKey: .carbs) ?? 0
        fat = try container.decodeIfPresent(Double.self, forKey: .fat) ?? 0
        fiber = try container.decodeIfPresent(Double.self, forKey: .fiber) ?? 0
        confidence = try container.decodeIfPresent(String.self, forKey: .confidence) ?? ""
        servings = try container.decodeIfPresent(Double.self, forKey: .servings)
        caloriesPerServing = try container.decodeIfPresent(Double.self, forKey: .caloriesPerServing)
        eatenGrams = try container.decodeIfPresent(Double.self, forKey: .eatenGrams)
        sanityIssue = try container.decodeIfPresent(String.self, forKey: .sanityIssue)
        serving = try container.decodeIfPresent(String.self, forKey: .serving)
        servingGrams = try container.decodeIfPresent(Double.self, forKey: .servingGrams)
        weightState = try container.decodeIfPresent(String.self, forKey: .weightState)
        containerMl = try container.decodeIfPresent(Double.self, forKey: .containerMl)
        fillFraction = try container.decodeIfPresent(Double.self, forKey: .fillFraction)
        iceFraction = try container.decodeIfPresent(Double.self, forKey: .iceFraction)
        drinkFlag = try container.decodeIfPresent(Bool.self, forKey: .drinkFlag)
        caffeineMg = try container.decodeIfPresent(Double.self, forKey: .caffeineMg)
        abv = try container.decodeIfPresent(Double.self, forKey: .abv)
    }
}

struct EvalRun: Codable, Identifiable, Equatable {
    var date: Date
    var promptVersion: String
    var instructions: String?
    var model: String
    var reasoning: String
    var greedy: Bool?
    var readLabelText: Bool?
    var summary: String
    var results: [EvalCaseResult]

    var url: URL?

    var id: String { url?.lastPathComponent ?? date.ISO8601Format() }

    private enum CodingKeys: String, CodingKey {
        case date, promptVersion, instructions, model, reasoning, greedy, readLabelText, summary, results
    }

    static var folder: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appending(path: "EvalRuns")
    }

    static func loadAll() -> [EvalRun] {
        guard let folder,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                    var run = try? decoder.decode(EvalRun.self, from: data)
                else { return nil }
                run.url = url
                return run
            }
            .sorted { $0.date > $1.date }
    }
}

struct EvalSummary: Equatable {
    var caseCount = 0
    var errorCount = 0
    var scoredCount = 0
    var meanAbsoluteCaloriePercent: Double?
    var medianAbsoluteCaloriePercent: Double?
    var meanCalorieBiasPercent: Double?
    var withinTwentyPercent: Double?
    var meanAbsoluteProtein: Double?
    var meanAbsoluteCarbs: Double?
    var meanAbsoluteFat: Double?
    var meanAbsoluteCalories: Double?
    var meanAbsoluteGramsPercent: Double?
    var gramsScoredCount = 0
    var notFoodCorrect = 0
    var notFoodTotal = 0
    var wronglyNotFood = 0
    var itemsWithIssues = 0
    var itemCount = 0
    var meanSeconds: Double?
    var meanReasoningTokens: Double?
    var meanOutputTokens: Double?
    var reasonedCount = 0
    var reasoningCheckedCount = 0
    var meanAbsoluteDrinkPercent: Double?
    var drinkWithinThirtyPercent: Double?
    var drinkScoredCount = 0
    var containersOnNonDrinks = 0
    var meanAbsoluteCaffeine: Double?
    var caffeineScoredCount = 0
    var meanAbsoluteABV: Double?
    var abvScoredCount = 0

    init() {}

    init(_ results: [EvalCaseResult]) {
        caseCount = results.count
        errorCount = results.filter { $0.error != nil }.count

        let scored = results.filter { $0.error == nil && !$0.expectedNotFood && $0.calorieErrorPercent != nil }
        scoredCount = scored.count
        let percents = scored.compactMap(\.calorieErrorPercent)
        if !percents.isEmpty {
            let absolute = percents.map(abs).sorted()
            meanAbsoluteCaloriePercent = absolute.reduce(0, +) / Double(absolute.count)
            medianAbsoluteCaloriePercent =
                absolute.count.isMultiple(of: 2)
                ? (absolute[absolute.count / 2 - 1] + absolute[absolute.count / 2]) / 2
                : absolute[absolute.count / 2]
            meanCalorieBiasPercent = percents.reduce(0, +) / Double(percents.count)
            withinTwentyPercent = Double(absolute.filter { $0 <= 20 }.count) / Double(absolute.count) * 100
        }
        func meanAbsolute(_ value: (EvalCaseResult) -> Double?, _ truth: (EvalCaseResult) -> Double?) -> Double? {
            let errors = scored.compactMap { result -> Double? in
                guard let value = value(result), let truth = truth(result) else { return nil }
                return abs(value - truth)
            }
            return errors.isEmpty ? nil : errors.reduce(0, +) / Double(errors.count)
        }
        meanAbsoluteProtein = meanAbsolute(\.protein, \.truthProtein)
        meanAbsoluteCarbs = meanAbsolute(\.carbs, \.truthCarbs)
        meanAbsoluteFat = meanAbsolute(\.fat, \.truthFat)

        let answeredFood = results.filter { $0.error == nil && !$0.expectedNotFood }
        let calorieErrors = answeredFood.compactMap { result -> Double? in
            guard let calories = result.calories, let truth = result.truthCalories else { return nil }
            return abs(calories - truth)
        }
        meanAbsoluteCalories = calorieErrors.isEmpty ? nil : calorieErrors.reduce(0, +) / Double(calorieErrors.count)
        let gramsErrors = answeredFood.compactMap(\.gramsErrorPercent).map(abs)
        gramsScoredCount = gramsErrors.count
        meanAbsoluteGramsPercent = gramsErrors.isEmpty ? nil : gramsErrors.reduce(0, +) / Double(gramsErrors.count)

        let answered = results.filter { $0.error == nil }
        itemCount = answered.reduce(0) { $0 + $1.items.count }
        itemsWithIssues = answered.reduce(0) { $0 + $1.items.filter { $0.sanityIssue != nil }.count }
        notFoodTotal = answered.filter(\.expectedNotFood).count
        notFoodCorrect = answered.filter { $0.expectedNotFood && $0.returnedNotFood == true }.count
        wronglyNotFood = answered.filter { !$0.expectedNotFood && $0.returnedNotFood == true }.count

        let drinkErrors = answeredFood.compactMap(\.drinkErrorPercent).map(abs)
        drinkScoredCount = drinkErrors.count
        if !drinkErrors.isEmpty {
            meanAbsoluteDrinkPercent = drinkErrors.reduce(0, +) / Double(drinkErrors.count)
            drinkWithinThirtyPercent = Double(drinkErrors.filter { $0 <= 30 }.count) / Double(drinkErrors.count) * 100
        }
        containersOnNonDrinks = answeredFood.filter { $0.truthDrinkML == nil && $0.items.contains { $0.drinkFlag ?? ($0.containerMl != nil) } }.count

        let caffeineErrors = answeredFood.compactMap { result -> Double? in
            guard let truth = result.truthCaffeineMg, let value = result.caffeineMg else { return nil }
            return abs(value - truth)
        }
        caffeineScoredCount = caffeineErrors.count
        meanAbsoluteCaffeine = caffeineErrors.isEmpty ? nil : caffeineErrors.reduce(0, +) / Double(caffeineErrors.count)
        let abvErrors = answeredFood.compactMap { result -> Double? in
            guard let truth = result.truthABV, let value = result.abv else { return nil }
            return abs(value - truth)
        }
        abvScoredCount = abvErrors.count
        meanAbsoluteABV = abvErrors.isEmpty ? nil : abvErrors.reduce(0, +) / Double(abvErrors.count)

        let seconds = results.compactMap(\.seconds)
        meanSeconds = seconds.isEmpty ? nil : seconds.reduce(0, +) / Double(seconds.count)
        let reasoningTokens = results.compactMap(\.reasoningTokens)
        meanReasoningTokens = reasoningTokens.isEmpty ? nil : Double(reasoningTokens.reduce(0, +)) / Double(reasoningTokens.count)
        let outputTokens = results.compactMap(\.outputTokens)
        meanOutputTokens = outputTokens.isEmpty ? nil : Double(outputTokens.reduce(0, +)) / Double(outputTokens.count)
        let entries = results.compactMap(\.reasoningEntries)
        reasoningCheckedCount = entries.count
        reasonedCount = entries.filter { $0 > 0 }.count
    }

    var line: String {
        func format(_ value: Double?, _ suffix: String = "%") -> String {
            value.map { String(format: "%.1f", $0) + suffix } ?? "-"
        }
        return [
            "[Eval] SUMMARY \(caseCount) cases, \(errorCount) errors, \(scoredCount) scored",
            "kcal MAPE \(format(meanAbsoluteCaloriePercent)) median \(format(medianAbsoluteCaloriePercent)) bias \(format(meanCalorieBiasPercent)) within20 \(format(withinTwentyPercent))",
            "abs err kcal \(format(meanAbsoluteCalories, "")) P \(format(meanAbsoluteProtein, "g")) C \(format(meanAbsoluteCarbs, "g")) F \(format(meanAbsoluteFat, "g"))",
            "size MAPE \(format(meanAbsoluteGramsPercent)) (\(gramsScoredCount))",
            "drink MAPE \(format(meanAbsoluteDrinkPercent)) within30 \(format(drinkWithinThirtyPercent)) (\(drinkScoredCount)) non-drinks flagged \(containersOnNonDrinks)",
            "caffeine abs err \(format(meanAbsoluteCaffeine, " mg")) (\(caffeineScoredCount)) ABV abs err \(format(meanAbsoluteABV, " pts")) (\(abvScoredCount))",
            "notFood \(notFoodCorrect)/\(notFoodTotal) wrongly \(wronglyNotFood)",
            "macro issues \(itemsWithIssues)/\(itemCount) items",
            "avg \(format(meanSeconds, "s"))",
            "tokens avg \(format(meanReasoningTokens, "")) reasoning / \(format(meanOutputTokens, "")) out",
            "reasoned \(reasonedCount)/\(reasoningCheckedCount)",
        ].joined(separator: " | ")
    }
}

enum EvalReasoning: String, CaseIterable, Identifiable {
    case none
    case light
    case moderate
    case deep

    var id: Self { self }

    var level: ContextOptions.ReasoningLevel? {
        switch self {
        case .none: nil
        case .light: .light
        case .moderate: .moderate
        case .deep: .deep
        }
    }
}

@MainActor
@Observable
final class EvalRunner {
    static let shared = EvalRunner()

    var set = EvalSet.load()
    var pastRuns = EvalRun.loadAll()
    var model: EstimatorModel = .cloud
    var reasoning: EvalReasoning = .moderate
    var firstPromptOnly = false
    var greedy = true
    var readLabelText = true
    var promptVariant: EvalPromptVariant = .current
    var results: [EvalCaseResult] = []
    var progress: (done: Int, total: Int)?
    var savedRunURL: URL?

    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    var cloudRequestsToday: Int {
        let saved = pastRuns
            .filter { $0.model == EstimatorModel.cloud.rawValue && Calendar.current.isDateInToday($0.date) }
            .reduce(0) { $0 + $1.results.count }
        let live = isRunning ? results.filter { $0.model == EstimatorModel.cloud.rawValue }.count : 0
        return saved + live
    }

    func reload() {
        set = EvalSet.load()
        pastRuns = EvalRun.loadAll()
    }

    func delete(_ run: EvalRun) {
        if let url = run.url {
            try? FileManager.default.removeItem(at: url)
        }
        pastRuns.removeAll { $0.id == run.id }
    }

    var drinkMeals: [EvalMeal] {
        self.set.meals.filter(\.hasDrinkTruth)
    }

    var subsetMeals: [EvalMeal] {
        self.set.meals.filter { EvalPromptVariant.subsetMealIDs.contains($0.id) }
    }

    var foodMeals: [EvalMeal] {
        self.set.meals.filter { !$0.hasDrinkTruth }
    }

    func caseCount(for meals: [EvalMeal], allPrompts: Bool = false) -> Int {
        meals.reduce(0) { $0 + (firstPromptOnly && !allPrompts ? min(1, $1.prompts.count) : $1.prompts.count) }
    }

    var reasoningSubsetCases: [(EvalMeal, EvalPrompt)] {
        EvalPromptVariant.reasoningSubset.compactMap { ids in
            guard let meal = self.set.meals.first(where: { $0.id == ids.meal }),
                let prompt = meal.prompts.first(where: { $0.id == ids.prompt })
            else { return nil }
            return (meal, prompt)
        }
    }

    func run(_ meals: [EvalMeal], allPrompts: Bool = false) {
        run(cases: meals.flatMap { meal in
            (firstPromptOnly && !allPrompts ? Array(meal.prompts.prefix(1)) : meal.prompts).map { (meal, $0) }
        })
    }

    func run(cases: [(EvalMeal, EvalPrompt)], variant: EvalPromptVariant? = nil) {
        guard task == nil else { return }
        results = []
        savedRunURL = nil
        progress = (0, cases.count)
        let model = model
        let reasoning = reasoning
        let greedy = greedy
        let readLabelText = readLabelText
        let variant = variant ?? promptVariant
        let promptVersion = variant.version
        let instructions = variant.instructions
        print("[Eval] START \(cases.count) cases | \(model.rawValue) | \(reasoning.rawValue) | \(greedy ? "greedy" : "random") | \(readLabelText ? "label text" : "no label text") | \(promptVersion)")

        task = Task {
            for (meal, prompt) in cases {
                if Task.isCancelled { break }
                let result = await Self.run(
                    meal,
                    prompt,
                    model: model,
                    reasoning: reasoning,
                    greedy: greedy,
                    readLabelText: readLabelText,
                    variant: variant
                )
                print(result.line)
                results.append(result)
                progress = (results.count, cases.count)
            }
            let summary = EvalSummary(results)
            print(summary.line)
            savedRunURL = save(
                results,
                summary: summary,
                model: model,
                reasoning: reasoning,
                greedy: greedy,
                readLabelText: readLabelText,
                promptVersion: promptVersion,
                instructions: instructions
            )
            pastRuns = EvalRun.loadAll()
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private static func run(
        _ meal: EvalMeal,
        _ prompt: EvalPrompt,
        model: EstimatorModel,
        reasoning: EvalReasoning,
        greedy: Bool,
        readLabelText: Bool,
        variant: EvalPromptVariant
    ) async -> EvalCaseResult {
        let promptTruth = meal.truth(for: prompt)
        let truth = promptTruth?.totals.scaled(by: prompt.portion ?? 1)
        var result = EvalCaseResult(
            mealID: meal.id,
            promptID: prompt.id,
            kind: meal.kind,
            model: model.rawValue,
            reasoning: model == .cloud ? reasoning.rawValue : "none",
            promptVersion: variant.version,
            expectedNotFood: meal.isNotFood,
            truthCalories: truth?.calories,
            truthProtein: truth?.protein,
            truthCarbs: truth?.carbs,
            truthFat: truth?.fat,
            truthItemCount: promptTruth?.items?.count,
            truthGrams: promptTruth?.grams.map { $0 * (prompt.portion ?? 1) }
        )
        var request = meal.request(for: prompt)
        result.readLabelText = readLabelText
        if readLabelText {
            let clock = ContinuousClock()
            let start = clock.now
            request.photoText = await PhotoTextReader.read(request.photos)
            let components = (clock.now - start).components
            result.textSeconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            result.photoText = request.photoText
        }
        result.prompt = EstimatorPrompts.renderedMealPrompt(for: request)
        result.promptText = prompt.text
        result.photos = meal.photos(for: prompt)
        result.locationName = request.locationName
        result.capturedAt = request.capturedAt
        result.portion = prompt.portion ?? 1
        result.truthFiber = truth?.fiber
        result.truthDrinkML = meal.truthDrinkML(for: prompt)
        result.truthCaffeineMg = meal.truthCaffeineMg(for: prompt)
        result.truthABV = meal.truthABV(for: prompt)
        result.greedy = greedy
        do {
            let response = try await NutritionEstimator.shared.estimateMeal(
                request,
                variant: variant,
                using: model,
                reasoning: reasoning.level,
                greedy: greedy
            )
            let estimate = response.estimate
            let duration = response.duration
            let totals = estimate.totals
            let components = duration.components
            result.seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            result.returnedNotFood = estimate.notFood
            result.calories = totals.calories
            result.protein = totals.protein
            result.carbs = totals.carbs
            result.fat = totals.fat
            result.grams = totals.grams
            result.fiber = totals.fiber
            let hasDrinkFields = variant == .drinkPrompt
            result.items = estimate.items.map { item in
                let totals = item.totals
                return EvalItemSummary(
                    name: item.name,
                    portion: item.portionDescription,
                    grams: totals.grams,
                    calories: totals.calories,
                    protein: totals.protein,
                    carbs: totals.carbs,
                    fat: totals.fat,
                    fiber: totals.fiber,
                    confidence: item.confidence.rawValue,
                    servings: item.servingsEaten,
                    caloriesPerServing: item.caloriesPerServing,
                    eatenGrams: item.eatenGrams,
                    sanityIssue: item.sanityIssue,
                    serving: item.serving,
                    servingGrams: item.servingGrams,
                    weightState: item.weightState?.rawValue,
                    containerMl: hasDrinkFields && item.isDrink ? item.containerMl : nil,
                    fillFraction: hasDrinkFields && item.isDrink ? item.fillFraction : nil,
                    iceFraction: hasDrinkFields && item.isDrink ? item.iceFraction : nil,
                    drinkFlag: hasDrinkFields ? item.isDrink : nil,
                    caffeineMg: hasDrinkFields ? item.caffeineMg : nil,
                    abv: hasDrinkFields ? item.abvPercent : nil
                )
            }
            result.assumptions = estimate.assumptions
            result.source = estimate.source
            result.modelReasoning = response.reasoning
            result.outputTokens = response.outputTokens
            result.reasoningTokens = response.reasoningTokens
            result.reasoningEntries = response.reasoningEntries
        } catch {
            result.error = [error.title, error.detail ?? error.message].compactMap(\.self).joined(separator: ": ")
        }
        return result
    }

    private func save(
        _ results: [EvalCaseResult],
        summary: EvalSummary,
        model: EstimatorModel,
        reasoning: EvalReasoning,
        greedy: Bool,
        readLabelText: Bool,
        promptVersion: String,
        instructions: String
    ) -> URL? {
        let run = EvalRun(
            date: .now,
            promptVersion: promptVersion,
            instructions: instructions,
            model: model.rawValue,
            reasoning: reasoning.rawValue,
            greedy: greedy,
            readLabelText: readLabelText,
            summary: summary.line,
            results: results,
            url: nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(run), let folder = EvalRun.folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let labels = readLabelText ? "-labels" : ""
        let url = folder.appending(path: "\(stamp)-\(promptVersion)-\(model.rawValue)\(labels).json")
        do {
            try data.write(to: url)
            print("[Eval] SAVED \(url.path(percentEncoded: false))")
            return url
        } catch {
            return nil
        }
    }
}
#endif
