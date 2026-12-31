//
//  RouteEval.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/9/26.
//

#if DEBUG
import FoundationModels
import SwiftUI

struct RouteCaseResult: Codable, Identifiable, Equatable {
    var id: String { "\(mealID)/\(promptID)" }
    var mealID: String
    var promptID: String
    var promptText: String
    var photoCount: Int
    var truth: EntryKind?
    var kind: EntryKind
    var reason: String?
    var seconds: Double
    var fallback: String?

    var isMisroute: Bool { truth != nil && truth != kind }

    var line: String {
        var parts = ["[Route] \(id)", "\(photoCount) photos", kind.rawValue]
        if let truth { parts.append(truth == kind ? "✓" : "✗ truth \(truth.rawValue)") }
        if let fallback { parts.append("FALLBACK \(fallback)") }
        parts.append(String(format: "%.2fs", seconds))
        if let reason { parts.append(reason) }
        return parts.joined(separator: " | ")
    }
}

struct RouteTextCase: Codable {
    static let mealID = "text"

    var id: String
    var text: String
    var routeTruth: EntryKind

    private struct File: Codable {
        var cases: [RouteTextCase]
    }

    static func load() -> [RouteTextCase] {
        guard let url = Bundle.main.url(forResource: "Evals", withExtension: "bundle")?.appending(path: "routes.json"),
            let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return file.cases
    }
}

struct RouteSummary {
    var drinkTotal = 0
    var drinkCorrect = 0
    var foodTotal = 0
    var foodToDrink = 0
    var fallbacks = 0
    var overTimeout = 0
    var medianSeconds: Double?
    var maxSeconds: Double?

    init(_ results: [RouteCaseResult]) {
        let drinks = results.filter { $0.truth == .drinksOnly }
        let foods = results.filter { $0.truth == .hasFood }
        drinkTotal = drinks.count
        drinkCorrect = drinks.filter { $0.kind == .drinksOnly }.count
        foodTotal = foods.count
        foodToDrink = foods.filter { $0.kind == .drinksOnly }.count
        fallbacks = results.filter { $0.fallback != nil }.count
        let timeout = NutritionEstimator.routeTimeout.components
        let limit = Double(timeout.seconds) + Double(timeout.attoseconds) / 1e18
        let times = results.filter { $0.fallback == nil }.map(\.seconds).sorted()
        overTimeout = times.filter { $0 > limit }.count
        if !times.isEmpty {
            medianSeconds =
                times.count.isMultiple(of: 2)
                ? (times[times.count / 2 - 1] + times[times.count / 2]) / 2
                : times[times.count / 2]
            maxSeconds = times.last
        }
    }

    var line: String {
        let median = medianSeconds.map { String(format: "%.2fs", $0) } ?? "-"
        return "[Route] SUMMARY drinks → drinks \(drinkCorrect)/\(drinkTotal) | food → drinks \(foodToDrink)/\(foodTotal) | fallbacks \(fallbacks) | median \(median) | over timeout \(overTimeout)"
    }
}

struct RouteRun: Codable, Identifiable, Equatable {
    var date: Date
    var version: String
    var instructions: String
    var results: [RouteCaseResult]

    var url: URL?

    var id: String { url?.lastPathComponent ?? date.ISO8601Format() }

    private enum CodingKeys: String, CodingKey {
        case date, version, instructions, results
    }

    static var folder: URL? {
        EvalRun.folder?.appending(path: "Routes")
    }

    static func loadAll() -> [RouteRun] {
        guard let folder,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                    var run = try? decoder.decode(RouteRun.self, from: data)
                else { return nil }
                run.url = url
                return run
            }
            .sorted { $0.date > $1.date }
    }
}

@MainActor
@Observable
final class RouteEvalRunner {
    static let shared = RouteEvalRunner()

    static let evalTimeout: Duration = .seconds(30)

    var results: [RouteCaseResult] = []
    var progress: (done: Int, total: Int)?
    var pastRuns = RouteRun.loadAll()

    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    var latestRun: RouteRun? {
        isRunning ? nil : pastRuns.first
    }

    var shownResults: [RouteCaseResult] {
        isRunning ? results : pastRuns.first?.results ?? []
    }

    let textCases = RouteTextCase.load()

    private struct RouteCase {
        var mealID: String
        var promptID: String
        var text: String
        var request: MealEstimateRequest
        var truth: EntryKind?
    }

    func caseCount(for meals: [EvalMeal]) -> Int {
        meals.reduce(0) { $0 + $1.prompts.count } + textCases.count
    }

    func run(_ meals: [EvalMeal]) {
        guard task == nil else { return }
        let mealCases = meals.flatMap { meal in
            meal.prompts.map { prompt in
                RouteCase(
                    mealID: meal.id,
                    promptID: prompt.id,
                    text: prompt.text,
                    request: meal.request(for: prompt),
                    truth: meal.routeTruth(for: prompt)
                )
            }
        }
        let cases = mealCases + textCases.map { textCase in
            RouteCase(
                mealID: RouteTextCase.mealID,
                promptID: textCase.id,
                text: textCase.text,
                request: MealEstimateRequest(description: textCase.text),
                truth: textCase.routeTruth
            )
        }
        results = []
        progress = (0, cases.count)
        print("[Route] START \(cases.count) cases | \(EstimatorPrompts.routeVersion)")

        task = Task {
            for routeCase in cases {
                if Task.isCancelled { break }
                let request = routeCase.request
                let route = await NutritionEstimator.shared.route(request, timeout: Self.evalTimeout)
                if Task.isCancelled { break }
                let components = route.duration.components
                let result = RouteCaseResult(
                    mealID: routeCase.mealID,
                    promptID: routeCase.promptID,
                    promptText: routeCase.text,
                    photoCount: request.photos.count,
                    truth: routeCase.truth,
                    kind: route.kind,
                    reason: route.reason,
                    seconds: Double(components.seconds) + Double(components.attoseconds) / 1e18,
                    fallback: route.fallback.map { [$0.title, $0.detail].compactMap(\.self).joined(separator: ": ") }
                )
                print(result.line)
                results.append(result)
                progress = (results.count, cases.count)
            }
            print(RouteSummary(results).line)
            if !Task.isCancelled {
                save(results)
            }
            results = []
            progress = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    func delete(_ run: RouteRun) {
        if let url = run.url {
            try? FileManager.default.removeItem(at: url)
        }
        pastRuns.removeAll { $0.id == run.id }
    }

    private func save(_ results: [RouteCaseResult]) {
        let run = RouteRun(
            date: .now,
            version: EstimatorPrompts.routeVersion,
            instructions: EstimatorPrompts.routeInstructions,
            results: results
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(run), let folder = RouteRun.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let url = folder.appending(path: "\(stamp)-\(EstimatorPrompts.routeVersion).json")
        guard (try? data.write(to: url)) != nil else { return }
        print("[Route] SAVED \(url.path(percentEncoded: false))")
        pastRuns = RouteRun.loadAll()
    }
}

struct RoutedScore {
    struct Group {
        var current: EvalSummary
        var routed: EvalSummary
    }

    var caseCount: Int
    var missingMeal: [String]
    var missingDrink: [String]
    var drinks: Group
    var foods: Group
    var all: Group

    init(route: [RouteCaseResult], mealResults: [String: EvalCaseResult], drinkResults: [String: EvalCaseResult]) {
        var current: [(EntryKind?, EvalCaseResult)] = []
        var routed: [(EntryKind?, EvalCaseResult)] = []
        var missingMeal: [String] = []
        var missingDrink: [String] = []
        for result in route where result.mealID != RouteTextCase.mealID {
            guard let meal = mealResults[result.id] else {
                missingMeal.append(result.id)
                continue
            }
            let answer: EvalCaseResult
            if result.kind == .drinksOnly {
                guard let drink = drinkResults[result.id] else {
                    missingDrink.append(result.id)
                    continue
                }
                answer = drink
            } else {
                answer = meal
            }
            current.append((result.truth, meal))
            routed.append((result.truth, answer))
        }
        self.missingMeal = missingMeal
        self.missingDrink = missingDrink
        caseCount = routed.count
        func group(_ truth: EntryKind?) -> Group {
            Group(
                current: EvalSummary(current.filter { truth == nil || $0.0 == truth }.map(\.1)),
                routed: EvalSummary(routed.filter { truth == nil || $0.0 == truth }.map(\.1))
            )
        }
        drinks = group(.drinksOnly)
        foods = group(.hasFood)
        all = group(nil)
    }

    static func results(
        from runs: [EvalRun],
        version: String,
        on day: Date
    ) -> [String: EvalCaseResult] {
        var results: [String: EvalCaseResult] = [:]
        for run in runs.reversed()
        where run.promptVersion == version && Calendar.current.isDate(run.date, inSameDayAs: day) {
            for result in run.results where result.error == nil {
                results[result.id] = result
            }
        }
        return results
    }

    static func days(in runs: [EvalRun]) -> [Date] {
        let days = runs
            .filter { $0.promptVersion == EstimatorPrompts.drinkVersion }
            .map { Calendar.current.startOfDay(for: $0.date) }
        return Array(Set(days)).sorted(by: >)
    }
}

private func routeValueRow(_ title: String, _ value: String) -> some View {
    BaseRowLayout(title: title, fitsRightContent: true) {
        Text(value)
            .font(.rowValue)
            .foregroundStyle(.secondary)
    }
}

private func routeResultRow(_ result: RouteCaseResult) -> some View {
    let truth = result.truth.map { $0 == result.kind ? "✓" : "✗ expected \($0.rawValue)" } ?? "no truth"
    let text = result.promptText.isEmpty ? "photo only" : "“\(result.promptText)”"
    let fallback = result.fallback.map { "\nFallback: \($0)" } ?? ""
    return BaseRowLayout(
        title: "\(result.id) · \(result.kind.rawValue)",
        subtitle: "\(truth) · \(String(format: "%.2f s", result.seconds)) · \(text)\n\(result.reason ?? "-")\(fallback)"
    ) {
        Spacer()
    }
}

struct DrinkRouterCard: View {
    @Bindable private var runner = RouteEvalRunner.shared
    var meals: [EvalMeal]
    var isEvalRunning: Bool

    var body: some View {
        let results = runner.shownResults
        let summary = RouteSummary(results)
        Card("Drink Router") {
            RowGroup(.divider) {
                routeValueRow("Version", runner.latestRun?.version ?? EstimatorPrompts.routeVersion)
                if let progress = runner.progress {
                    routeValueRow("Progress", "\(progress.done) / \(progress.total)")
                } else if let run = runner.latestRun {
                    routeValueRow("Last Run", run.date.formatted(date: .abbreviated, time: .shortened))
                }
                if !results.isEmpty {
                    routeValueRow("Drinks → Drinks", "\(summary.drinkCorrect) / \(summary.drinkTotal)")
                    routeValueRow("Food → Drinks", "\(summary.foodToDrink) / \(summary.foodTotal)")
                    let textResults = results.filter { $0.mealID == RouteTextCase.mealID }
                    if !textResults.isEmpty {
                        routeValueRow(
                            "Text Cases Correct",
                            "\(textResults.filter { !$0.isMisroute }.count) / \(textResults.count)"
                        )
                    }
                    routeValueRow("Fallbacks", "\(summary.fallbacks)")
                    routeValueRow("Median Time", summary.medianSeconds.map { String(format: "%.2f s", $0) } ?? "-")
                    routeValueRow("Max Time", summary.maxSeconds.map { String(format: "%.2f s", $0) } ?? "-")
                    routeValueRow("Over \(NutritionEstimator.routeTimeout.components.seconds) s Timeout", "\(summary.overTimeout)")
                    ForEach(results.filter { $0.isMisroute || $0.fallback != nil }) { result in
                        routeResultRow(result)
                    }
                    if let run = runner.latestRun {
                        NavigationLink {
                            RouteRunView(run: run)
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
                icon: .customSymbol(runner.isRunning ? "stop.fill" : "arrow.triangle.branch"),
                title: runner.isRunning
                    ? "Cancel Router Run"
                    : "Run Router (\(runner.caseCount(for: meals)) Prompts, On-Device)"
            ) {
                if runner.isRunning {
                    runner.cancel()
                } else {
                    runner.run(meals)
                }
            }
            .disabled(!runner.isRunning && (isEvalRunning || meals.isEmpty))
        }
    }
}

struct RouteRunView: View {
    let run: RouteRun

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Card("Results (\(run.results.count))") {
                        RowGroup(.divider) {
                            ForEach(run.results) { result in
                                routeResultRow(result)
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

struct RoutedScoringCard: View {
    @Bindable private var runner = EvalRunner.shared
    private var router = RouteEvalRunner.shared
    @State private var selectedDay: Date?

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "-"
    }

    private func compareRow(_ title: String, _ current: Double?, _ routed: Double?) -> some View {
        routeValueRow(title, "\(percent(current)) → \(percent(routed))")
    }

    var body: some View {
        let days = RoutedScore.days(in: runner.pastRuns)
        let day = selectedDay ?? days.first
        Card("Routed Scoring") {
            RowGroup(.divider) {
                if let day, let route = router.pastRuns.first(where: { $0.version == EstimatorPrompts.routeVersion }) {
                    let score = RoutedScore(
                        route: route.results,
                        mealResults: RoutedScore.results(from: runner.pastRuns, version: EstimatorPrompts.version, on: day),
                        drinkResults: RoutedScore.results(from: runner.pastRuns, version: EstimatorPrompts.drinkVersion, on: day)
                    )
                    BaseRowLayout(title: "Day", fitsRightContent: true) {
                        Picker("Day", selection: Binding(get: { day }, set: { selectedDay = $0 })) {
                            ForEach(days, id: \.self) { day in
                                Text(day.formatted(date: .abbreviated, time: .omitted)).tag(day)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    routeValueRow("Router Run", route.date.formatted(date: .abbreviated, time: .shortened))
                    routeValueRow("Scored Cases", "\(score.caseCount) / \(route.results.count)")
                    compareRow("Drinks: Amount Error", score.drinks.current.meanAbsoluteDrinkPercent, score.drinks.routed.meanAbsoluteDrinkPercent)
                    compareRow("Drinks: Amount ±30%", score.drinks.current.drinkWithinThirtyPercent, score.drinks.routed.drinkWithinThirtyPercent)
                    compareRow("Drinks: kcal Error", score.drinks.current.meanAbsoluteCaloriePercent, score.drinks.routed.meanAbsoluteCaloriePercent)
                    compareRow("Foods: kcal Error", score.foods.current.meanAbsoluteCaloriePercent, score.foods.routed.meanAbsoluteCaloriePercent)
                    compareRow("Foods: kcal Median", score.foods.current.medianAbsoluteCaloriePercent, score.foods.routed.medianAbsoluteCaloriePercent)
                    compareRow("All: kcal Error", score.all.current.meanAbsoluteCaloriePercent, score.all.routed.meanAbsoluteCaloriePercent)
                    compareRow("All: kcal Median", score.all.current.medianAbsoluteCaloriePercent, score.all.routed.medianAbsoluteCaloriePercent)
                    compareRow("All: Within ±20%", score.all.current.withinTwentyPercent, score.all.routed.withinTwentyPercent)
                    if !score.missingMeal.isEmpty {
                        BaseRowLayout(
                            title: "Missing \(EstimatorPrompts.version) (\(score.missingMeal.count))",
                            subtitle: score.missingMeal.joined(separator: ", ")
                        ) {
                            Spacer()
                        }
                    }
                    if !score.missingDrink.isEmpty {
                        BaseRowLayout(
                            title: "Missing \(EstimatorPrompts.drinkVersion) (\(score.missingDrink.count))",
                            subtitle: score.missingDrink.joined(separator: ", ")
                        ) {
                            Spacer()
                        }
                    }
                    if Calendar.current.isDateInToday(day), !score.missingDrink.isEmpty, !runner.isRunning {
                        let cases = missingCases(score.missingDrink)
                        ButtonRow(
                            icon: .customSymbol("drop.fill"),
                            title: "Run Missing on Drink Prompt (\(cases.count) Requests)",
                            bottomPadding: 0
                        ) {
                            runner.run(cases: cases, variant: .drinkPrompt)
                        }
                    }
                } else {
                    BaseRowLayout(
                        title: "Nothing to Score",
                        subtitle: "Needs a router run and a day with \(EstimatorPrompts.version) and \(EstimatorPrompts.drinkVersion) runs."
                    ) {
                        Spacer()
                    }
                }
            }
        }
    }

    private func missingCases(_ ids: [String]) -> [(EvalMeal, EvalPrompt)] {
        ids.compactMap { id in
            let parts = id.split(separator: "/").map(String.init)
            guard parts.count == 2,
                let meal = runner.set.meals.first(where: { $0.id == parts[0] }),
                let prompt = meal.prompt(id: parts[1])
            else { return nil }
            return (meal, prompt)
        }
    }
}
#endif
