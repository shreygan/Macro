//
//  FoodEval.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/10/26.
//

#if DEBUG
import FoundationModels
import SwiftUI

struct FoodEvalTruth: Codable, Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double?
    var servingWeight: Double?
    var caffeineMg: Double?
    var abv: Double?
}

struct FoodEvalCase: Codable, Identifiable, Equatable {
    var id: String
    var kind: String
    var name: String
    var source: String?
    var drink: Bool?
    var servingAmount: Double
    var servingUnit: String
    var servingWeight: Double?
    var details: String?
    var truth: FoodEvalTruth
    var truthSource: String
    var verified: Bool?

    var request: FoodEstimateRequest {
        FoodEstimateRequest(
            name: name,
            source: source,
            servingAmount: servingAmount,
            servingUnit: servingUnit,
            servingWeight: servingWeight,
            isDrink: drink ?? false,
            details: details ?? ""
        )
    }

    private struct File: Codable {
        var cases: [FoodEvalCase]
    }

    static func load() -> [FoodEvalCase] {
        guard let url = Bundle.main.url(forResource: "Evals", withExtension: "bundle")?.appending(path: "foods.json"),
            let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return file.cases
    }
}

enum FoodEvalKind: String, CaseIterable {
    case generic
    case chain
    case packaged
    case homemade

    var title: String { rawValue.capitalized }
}

struct FoodCaseResult: Codable, Identifiable, Equatable {
    var id: String
    var kind: String
    var prompt: String
    var truth: FoodEvalTruth
    var inputHadWeight: Bool
    var verified: Bool
    var estimate: FoodEstimate?
    var error: String?
    var seconds: Double?
    var outputTokens: Int?
    var reasoningEntries: Int?

    var calorieErrorPercent: Double? {
        guard let estimate, truth.calories > 0 else { return nil }
        return (estimate.calories - truth.calories) / truth.calories * 100
    }

    var weightErrorPercent: Double? {
        guard !inputHadWeight, let estimate, let weight = truth.servingWeight, weight > 0 else { return nil }
        return (estimate.servingGrams - weight) / weight * 100
    }

    var line: String {
        guard let estimate else { return "[Food] \(id) | ERROR \(error ?? "-")" }
        var parts = [
            "[Food] \(id)",
            "\(Int(estimate.calories)) / \(Int(truth.calories)) kcal",
            calorieErrorPercent.map { String(format: "%+.0f%%", $0) } ?? "-",
            "\(estimate.serving) · \(Int(estimate.servingGrams)) g",
        ]
        if let weightErrorPercent { parts.append(String(format: "size %+.0f%%", weightErrorPercent)) }
        parts.append(estimate.confidence.rawValue)
        if let seconds { parts.append(String(format: "%.1fs", seconds)) }
        if let reasoningEntries, reasoningEntries > 0 { parts.append("reasoned") }
        parts.append(estimate.assumptions.joined(separator: " / "))
        return parts.joined(separator: " | ")
    }
}

struct FoodEvalSummary {
    var count = 0
    var errorCount = 0
    var meanAbsoluteCaloriePercent: Double?
    var medianAbsoluteCaloriePercent: Double?
    var meanCalorieBiasPercent: Double?
    var withinTwenty = 0
    var meanAbsoluteProtein: Double?
    var meanAbsoluteCarbs: Double?
    var meanAbsoluteFat: Double?
    var meanAbsoluteWeightPercent: Double?
    var weightScoredCount = 0
    var sanityFailures = 0
    var reasoned = 0
    var meanSeconds: Double?

    init(_ results: [FoodCaseResult]) {
        count = results.count
        errorCount = results.filter { $0.error != nil }.count
        let errors = results.compactMap(\.calorieErrorPercent)
        if !errors.isEmpty {
            let absolute = errors.map(abs).sorted()
            meanAbsoluteCaloriePercent = absolute.reduce(0, +) / Double(absolute.count)
            medianAbsoluteCaloriePercent =
                absolute.count.isMultiple(of: 2)
                ? (absolute[absolute.count / 2 - 1] + absolute[absolute.count / 2]) / 2
                : absolute[absolute.count / 2]
            meanCalorieBiasPercent = errors.reduce(0, +) / Double(errors.count)
            withinTwenty = absolute.filter { $0 <= 20 }.count
        }
        let scored = results.filter { $0.estimate != nil }
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        meanAbsoluteProtein = mean(scored.compactMap { result in result.estimate.map { abs($0.protein - result.truth.protein) } })
        meanAbsoluteCarbs = mean(scored.compactMap { result in result.estimate.map { abs($0.carbs - result.truth.carbs) } })
        meanAbsoluteFat = mean(scored.compactMap { result in result.estimate.map { abs($0.fat - result.truth.fat) } })
        let weights = results.compactMap(\.weightErrorPercent).map(abs)
        weightScoredCount = weights.count
        meanAbsoluteWeightPercent = mean(weights)
        sanityFailures = scored.filter { $0.estimate?.sanityIssue != nil }.count
        reasoned = results.filter { ($0.reasoningEntries ?? 0) > 0 }.count
        meanSeconds = mean(results.compactMap(\.seconds))
    }

    var scoredCount: Int { count - errorCount }

    var line: String {
        let mean = meanAbsoluteCaloriePercent.map { String(format: "%.1f%%", $0) } ?? "-"
        let median = medianAbsoluteCaloriePercent.map { String(format: "%.1f%%", $0) } ?? "-"
        return "mean \(mean) | median \(median) | within ±20% \(withinTwenty)/\(scoredCount)"
    }
}

struct FoodEvalRun: Codable, Identifiable, Equatable {
    var date: Date
    var promptVersion: String
    var instructions: String
    var model: String
    var reasoning: String
    var greedy: Bool
    var results: [FoodCaseResult]

    var url: URL?

    var id: String { url?.lastPathComponent ?? date.ISO8601Format() }

    private enum CodingKeys: String, CodingKey {
        case date, promptVersion, instructions, model, reasoning, greedy, results
    }

    static var folder: URL? {
        EvalRun.folder?.appending(path: "Foods")
    }

    static func loadAll() -> [FoodEvalRun] {
        guard let folder,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                    var run = try? decoder.decode(FoodEvalRun.self, from: data)
                else { return nil }
                run.url = url
                return run
            }
            .sorted { $0.date > $1.date }
    }
}

@MainActor
@Observable
final class FoodEvalRunner {
    static let shared = FoodEvalRunner()

    var cases = FoodEvalCase.load()
    var results: [FoodCaseResult] = []
    var progress: (done: Int, total: Int)?
    var pastRuns = FoodEvalRun.loadAll()

    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    var shownResults: [FoodCaseResult] {
        isRunning ? results : pastRuns.first?.results ?? []
    }

    func reload() {
        cases = FoodEvalCase.load()
    }

    func run(model: EstimatorModel, reasoning: EvalReasoning, greedy: Bool) {
        guard task == nil else { return }
        let cases = cases
        results = []
        progress = (0, cases.count)
        print("[Food] START \(cases.count) cases | \(EstimatorPrompts.foodVersion) | \(model.rawValue) \(reasoning.rawValue)\(greedy ? " greedy" : "")")

        task = Task {
            for evalCase in cases {
                if Task.isCancelled { break }
                var result = FoodCaseResult(
                    id: evalCase.id,
                    kind: evalCase.kind,
                    prompt: EstimatorPrompts.foodPrompt(for: evalCase.request),
                    truth: evalCase.truth,
                    inputHadWeight: evalCase.servingWeight != nil,
                    verified: evalCase.verified ?? false
                )
                do throws(EstimatorError) {
                    let output = try await NutritionEstimator.shared.estimateFood(
                        evalCase.request,
                        using: model,
                        reasoning: reasoning.level,
                        greedy: greedy
                    )
                    let components = output.duration.components
                    result.estimate = output.estimate
                    result.seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
                    result.outputTokens = output.outputTokens
                    result.reasoningEntries = output.reasoningEntries
                } catch {
                    if error == .cancelled { break }
                    result.error = [error.title, error.detail].compactMap(\.self).joined(separator: ": ")
                }
                print(result.line)
                results.append(result)
                progress = (results.count, cases.count)
            }
            let summary = FoodEvalSummary(results)
            print("[Food] SUMMARY all | \(summary.line)")
            for kind in FoodEvalKind.allCases {
                print("[Food] SUMMARY \(kind.rawValue) | \(FoodEvalSummary(results.filter { $0.kind == kind.rawValue }).line)")
            }
            if !Task.isCancelled {
                save(results, model: model, reasoning: reasoning, greedy: greedy)
            }
            results = []
            progress = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    func delete(_ run: FoodEvalRun) {
        if let url = run.url {
            try? FileManager.default.removeItem(at: url)
        }
        pastRuns.removeAll { $0.id == run.id }
    }

    private func save(_ results: [FoodCaseResult], model: EstimatorModel, reasoning: EvalReasoning, greedy: Bool) {
        let run = FoodEvalRun(
            date: .now,
            promptVersion: EstimatorPrompts.foodVersion,
            instructions: EstimatorPrompts.foodInstructions,
            model: model.rawValue,
            reasoning: reasoning.rawValue,
            greedy: greedy,
            results: results
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(run), let folder = FoodEvalRun.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let url = folder.appending(path: "\(stamp)-\(EstimatorPrompts.foodVersion)-\(model.rawValue).json")
        guard (try? data.write(to: url)) != nil else { return }
        print("[Food] SAVED \(url.path(percentEncoded: false))")
        pastRuns = FoodEvalRun.loadAll()
    }
}

private func foodValueRow(_ title: String, _ value: String) -> some View {
    BaseRowLayout(title: title, fitsRightContent: true) {
        Text(value)
            .font(.rowValue)
            .foregroundStyle(.secondary)
    }
}

private func foodPercent(_ value: Double?, signed: Bool = false) -> String {
    guard let value else { return "-" }
    return String(format: signed ? "%+.1f%%" : "%.1f%%", value)
}

private func foodGrams(_ value: Double?) -> String {
    value.map { String(format: "%.1f g", $0) } ?? "-"
}

private func foodResultRow(_ result: FoodCaseResult) -> some View {
    let subtitle: String
    if let estimate = result.estimate {
        let truth = result.truth
        var lines = [
            "\(Int(estimate.calories)) / \(Int(truth.calories)) kcal · P \(Int(estimate.protein))/\(Int(truth.protein)) · C \(Int(estimate.carbs))/\(Int(truth.carbs)) · F \(Int(estimate.fat))/\(Int(truth.fat))",
            "\(estimate.serving) · \(Int(estimate.servingGrams))\(truth.servingWeight.map { " / \(Int($0))" } ?? "") g · \(estimate.confidence.rawValue)\(result.verified ? "" : " · truth unverified")",
        ]
        if truth.caffeineMg != nil || estimate.caffeineMg > 0 || estimate.abvPercent > 0 {
            lines.append("Caffeine \(Int(estimate.caffeineMg)) / \(Int(truth.caffeineMg ?? 0)) mg · ABV \(estimate.abvPercent.formatted()) / \((truth.abv ?? 0).formatted())%")
        }
        if let issue = estimate.sanityIssue { lines.append("⚠︎ \(issue)") }
        lines += estimate.assumptions.map { "• \($0)" }
        subtitle = lines.joined(separator: "\n")
    } else {
        subtitle = result.error ?? "-"
    }
    return BaseRowLayout(title: "\(result.id) · \(result.kind)", subtitle: subtitle) {
        Spacer()
        Text(foodPercent(result.calorieErrorPercent, signed: true))
            .font(.rowValue)
            .foregroundStyle(result.error == nil ? Color.primary : Color.red)
    }
}

struct FoodEvalCard: View {
    @Bindable private var runner = FoodEvalRunner.shared
    private var evalRunner = EvalRunner.shared

    var body: some View {
        let results = runner.shownResults
        let summary = FoodEvalSummary(results)
        Card("Estimate Macros (\(runner.cases.count) Foods)") {
            RowGroup(.divider) {
                foodValueRow("Prompt Version", runner.isRunning ? EstimatorPrompts.foodVersion : runner.pastRuns.first?.promptVersion ?? EstimatorPrompts.foodVersion)
                if let progress = runner.progress {
                    foodValueRow("Progress", "\(progress.done) / \(progress.total)")
                } else if let run = runner.pastRuns.first {
                    foodValueRow("Last Run", "\(run.date.formatted(date: .abbreviated, time: .shortened)) · \(run.reasoning)")
                }
                if !results.isEmpty {
                    foodValueRow("Calorie Error (Mean)", foodPercent(summary.meanAbsoluteCaloriePercent))
                    foodValueRow("Calorie Error (Median)", foodPercent(summary.medianAbsoluteCaloriePercent))
                    foodValueRow("Calorie Bias", foodPercent(summary.meanCalorieBiasPercent, signed: true))
                    foodValueRow("Within ±20%", "\(summary.withinTwenty) / \(summary.scoredCount)")
                    ForEach(FoodEvalKind.allCases, id: \.self) { kind in
                        let group = FoodEvalSummary(results.filter { $0.kind == kind.rawValue })
                        if group.count > 0 {
                            foodValueRow(
                                "\(kind.title): ±20% · Median",
                                "\(group.withinTwenty) / \(group.scoredCount) · \(foodPercent(group.medianAbsoluteCaloriePercent))"
                            )
                        }
                    }
                    foodValueRow("Size Error (\(summary.weightScoredCount) Unweighed)", foodPercent(summary.meanAbsoluteWeightPercent))
                    foodValueRow("Protein Error", foodGrams(summary.meanAbsoluteProtein))
                    foodValueRow("Carbs Error", foodGrams(summary.meanAbsoluteCarbs))
                    foodValueRow("Fat Error", foodGrams(summary.meanAbsoluteFat))
                    foodValueRow("Failing Macro Check", "\(summary.sanityFailures)")
                    foodValueRow("Reasoned", "\(summary.reasoned) / \(summary.count)")
                    foodValueRow("Errors", "\(summary.errorCount)")
                    foodValueRow("Average Time", summary.meanSeconds.map { String(format: "%.1f s", $0) } ?? "-")
                    if let run = runner.pastRuns.first, !runner.isRunning {
                        NavigationLink {
                            FoodEvalRunView(run: run)
                        } label: {
                            BaseRowLayout(title: "All Results", subtitle: run.url?.lastPathComponent) {
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.subtitle)
                                    .foregroundStyle(Color.tertiaryText)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            ButtonRow(
                icon: .customSymbol(runner.isRunning ? "stop.fill" : "fork.knife.circle"),
                title: runner.isRunning
                    ? "Cancel Food Run"
                    : "Run Foods by Name (\(runner.cases.count) Requests)"
            ) {
                if runner.isRunning {
                    runner.cancel()
                } else {
                    runner.run(model: evalRunner.model, reasoning: evalRunner.reasoning, greedy: evalRunner.greedy)
                }
            }
            .disabled(!runner.isRunning && (evalRunner.isRunning || runner.cases.isEmpty))
        } menuItems: {
            Button {
                runner.reload()
            } label: {
                Label("Reload Foods", systemImage: "arrow.clockwise")
            }
        }
    }
}

struct FoodEvalRunView: View {
    let run: FoodEvalRun

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Card("Results (\(run.results.count))") {
                        RowGroup(.divider) {
                            ForEach(run.results) { result in
                                foodResultRow(result)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom)
            }
        }
        .navigationTitle(run.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
