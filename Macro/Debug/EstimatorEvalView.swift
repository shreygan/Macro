//
//  EstimatorEvalView.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-26.
//

#if DEBUG
import FoundationModels
import SwiftUI

private func evalPercent(_ value: Double?, signed: Bool = false) -> String {
    guard let value else { return "-" }
    return String(format: signed ? "%+.1f%%" : "%.1f%%", value)
}

private func evalValueRow(_ title: String, _ value: String) -> some View {
    BaseRowLayout(title: title, fitsRightContent: true) {
        Text(value)
            .font(.rowValue)
            .foregroundStyle(.secondary)
    }
}

struct EvalSummaryCard: View {
    var results: [EvalCaseResult]
    var progress: (done: Int, total: Int)? = nil
    var savedURL: URL? = nil

    private func grams(_ value: Double?) -> String {
        value.map { String(format: "%.1f g", $0) } ?? "-"
    }

    var body: some View {
        let summary = EvalSummary(results)
        Card("Summary") {
            RowGroup(.divider) {
                if let progress {
                    evalValueRow("Progress", "\(progress.done) / \(progress.total)")
                }
                evalValueRow("Calorie Error (Mean)", evalPercent(summary.meanAbsoluteCaloriePercent))
                evalValueRow("Calorie Error (Median)", evalPercent(summary.medianAbsoluteCaloriePercent))
                evalValueRow("Calorie Bias", evalPercent(summary.meanCalorieBiasPercent, signed: true))
                evalValueRow("Within ±20%", evalPercent(summary.withinTwentyPercent))
                evalValueRow(
                    "Calorie Error (kcal)",
                    summary.meanAbsoluteCalories.map { String(format: "%.0f", $0) } ?? "-"
                )
                evalValueRow("Portion Error (Mean)", evalPercent(summary.meanAbsoluteGramsPercent))
                if summary.drinkScoredCount > 0 {
                    evalValueRow("Drink Amount Error (Mean)", evalPercent(summary.meanAbsoluteDrinkPercent))
                    evalValueRow("Drink Amount Within ±30%", evalPercent(summary.drinkWithinThirtyPercent))
                }
                if summary.caffeineScoredCount > 0 {
                    evalValueRow(
                        "Caffeine Error",
                        summary.meanAbsoluteCaffeine.map { String(format: "%.0f mg", $0) } ?? "-"
                    )
                }
                if summary.abvScoredCount > 0 {
                    evalValueRow(
                        "ABV Error",
                        summary.meanAbsoluteABV.map { String(format: "%.1f pts", $0) } ?? "-"
                    )
                }
                if summary.containersOnNonDrinks > 0 {
                    evalValueRow("Non-Drinks Flagged as Drinks", "\(summary.containersOnNonDrinks)")
                }
                evalValueRow("Protein Error", grams(summary.meanAbsoluteProtein))
                evalValueRow("Carbs Error", grams(summary.meanAbsoluteCarbs))
                evalValueRow("Fat Error", grams(summary.meanAbsoluteFat))
                if summary.notFoodTotal > 0 {
                    evalValueRow("Not Food Caught", "\(summary.notFoodCorrect) / \(summary.notFoodTotal)")
                }
                if summary.wronglyNotFood > 0 {
                    evalValueRow("Food Called Not Food", "\(summary.wronglyNotFood)")
                }
                evalValueRow("Items Failing Macro Check", "\(summary.itemsWithIssues) / \(summary.itemCount)")
                evalValueRow("Errors", "\(summary.errorCount)")
                evalValueRow(
                    "Average Time",
                    summary.meanSeconds.map { String(format: "%.1f s", $0) } ?? "-"
                )
                if summary.reasoningCheckedCount > 0 {
                    evalValueRow("Reasoned", "\(summary.reasonedCount) / \(summary.reasoningCheckedCount)")
                }
                evalValueRow(
                    "Reasoning Tokens (Mean)",
                    summary.meanReasoningTokens.map { String(format: "%.0f", $0) } ?? "-"
                )
                evalValueRow(
                    "Output Tokens (Mean)",
                    summary.meanOutputTokens.map { String(format: "%.0f", $0) } ?? "-"
                )
                if let savedURL {
                    BaseRowLayout(title: "Saved Run", subtitle: savedURL.lastPathComponent) {
                        Spacer()
                        ShareLink(item: savedURL) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.rowValue)
                        }
                    }
                }
            }
        }
    }
}

struct EvalResultsCard: View {
    var results: [EvalCaseResult]
    var meals: [EvalMeal]

    private func subtitle(_ result: EvalCaseResult) -> String {
        if let error = result.error { return error }
        if result.expectedNotFood {
            return result.returnedNotFood == true ? "Correctly flagged as not food" : "Missed: estimated as food"
        }
        let calories = result.calories.map { "\(Int($0))" } ?? "-"
        let truth = result.truthCalories.map { "\(Int($0))" } ?? "-"
        let time = result.seconds.map { String(format: " · %.1fs", $0) } ?? ""
        let size = result.truthGrams.map { " · \(Int(result.grams ?? 0)) / \(Int($0)) g" } ?? ""
        return "\(calories) / \(truth) kcal\(size) · \(result.items.count) items\(time)"
    }

    var body: some View {
        Card("Results") {
            RowGroup(.divider) {
                ForEach(results) { result in
                    NavigationLink {
                        EvalResultDetailView(
                            result: result,
                            meal: meals.first { $0.id == result.mealID }
                        )
                    } label: {
                        BaseRowLayout(
                            title: "\(result.mealID) · \(result.promptID)",
                            subtitle: subtitle(result)
                        ) {
                            Spacer()
                            Text(
                                result.calorieErrorPercent == nil && result.gramsErrorPercent != nil
                                    ? "size " + evalPercent(result.gramsErrorPercent, signed: true)
                                    : evalPercent(result.calorieErrorPercent, signed: true)
                            )
                            .font(.rowValue)
                            .foregroundStyle(result.error == nil ? Color.primary : Color.red)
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
    }
}

struct EvalRunView: View {
    let run: EvalRun
    let meals: [EvalMeal]

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Card("Run") {
                        RowGroup(.divider) {
                            evalValueRow("Date", run.date.formatted(date: .abbreviated, time: .shortened))
                            evalValueRow("Model", run.model)
                            evalValueRow("Reasoning", run.reasoning)
                            evalValueRow("Sampling", run.greedy == true ? "Greedy" : "Random")
                            evalValueRow("Label Text", run.readLabelText == true ? "On" : "Off")
                            evalValueRow("Prompt Version", run.promptVersion)
                        }
                    }
                    .padding(.horizontal)

                    EvalSummaryCard(results: run.results, savedURL: run.url)
                        .padding([.top, .horizontal])

                    if !run.results.isEmpty {
                        EvalResultsCard(results: run.results, meals: meals)
                            .padding([.top, .horizontal])

                        LibraryMatchCard(results: run.results)
                            .padding([.top, .horizontal])
                    }
                }
                .padding(.bottom)
            }
        }
        .navigationTitle(run.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EstimatorEvalView: View {
    @Bindable private var runner = EvalRunner.shared

    @State private var newModelQuota: PrivateCloudComputeLanguageModel.QuotaUsage?

    private func statusText(_ quota: PrivateCloudComputeLanguageModel.QuotaUsage?) -> String {
        guard let quota else { return "Checking…" }
        return switch quota.status {
        case .limitReached: "Limit reached"
        case .belowLimit(let info): info.isApproachingLimit ? "Approaching limit" : "Below limit"
        @unknown default: "Unknown"
        }
    }

    private func resetText(_ quota: PrivateCloudComputeLanguageModel.QuotaUsage?) -> String {
        guard let quota else { return "Checking…" }
        return quota.resetDate?.formatted(date: .abbreviated, time: .shortened) ?? "Not given"
    }

    private var refusalResetText: String {
        guard let refusal = NutritionEstimator.shared.lastQuotaRefusal else { return "No refusal yet" }
        return refusal.resetDate?.formatted(date: .abbreviated, time: .shortened) ?? "Not given"
    }

    private func loadNewModelQuota() async {
        let model = PrivateCloudComputeLanguageModel()
        // Whether a new model's first read is already current is undocumented, so give it a second.
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        newModelQuota = model.quotaUsage
    }

    private var setupCard: some View {
        Card("Setup") {
            RowGroup(.divider) {
                BaseRowLayout(title: "Model") {
                    Spacer()
                    Picker("Model", selection: $runner.model) {
                        Text("PCC").tag(EstimatorModel.cloud)
                        Text("On-Device").tag(EstimatorModel.onDevice)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }

                if runner.model == .cloud {
                    BaseRowLayout(title: "Reasoning", fitsRightContent: true) {
                        Picker("Reasoning", selection: $runner.reasoning) {
                            ForEach(EvalReasoning.allCases) { level in
                                Text(level.rawValue.capitalized).tag(level)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }

                ToggleRow(title: "First Prompt Only", isOn: $runner.firstPromptOnly)

                ToggleRow(title: "Greedy Sampling", isOn: $runner.greedy)

                ToggleRow(title: "Read Label Text", isOn: $runner.readLabelText)

                BaseRowLayout(title: "Prompt", fitsRightContent: true) {
                    Picker("Prompt", selection: $runner.promptVariant) {
                        ForEach(EvalPromptVariant.allCases) { variant in
                            Text(variant.title).tag(variant)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }

                evalValueRow("Prompt Version", runner.promptVariant.version)

                let quota = NutritionEstimator.shared.quotaUsage
                evalValueRow("Quota", statusText(quota))

                evalValueRow("Quota Resets", resetText(quota))

                evalValueRow("New Model Quota", statusText(newModelQuota))

                evalValueRow("New Model Resets", resetText(newModelQuota))

                evalValueRow("Last Refusal Resets", refusalResetText)

                evalValueRow("PCC Requests Today", "\(runner.cloudRequestsToday)")

                if AIStatusRow(model: runner.model).hasStatus {
                    AIStatusRow(model: runner.model)
                }
            }

            ButtonRow(
                icon: .customSymbol(runner.isRunning ? "stop.fill" : "play.fill"),
                title: runner.isRunning
                    ? "Cancel"
                    : "Run All (\(runner.caseCount(for: runner.set.meals)) Requests)",
                bottomPadding: runner.isRunning ? 16 : 0
            ) {
                if runner.isRunning {
                    runner.cancel()
                } else {
                    runner.run(runner.set.meals)
                }
            }
            .disabled(!runner.isRunning && runner.set.meals.isEmpty)

            if !runner.isRunning {
                ButtonRow(
                    icon: .customSymbol("scope"),
                    title: "Run Subset (\(runner.caseCount(for: runner.subsetMeals, allPrompts: true)) Requests)",
                    bottomPadding: 0
                ) {
                    runner.run(runner.subsetMeals, allPrompts: true)
                }
                .disabled(runner.subsetMeals.isEmpty)

                ButtonRow(
                    icon: .customSymbol("brain"),
                    title: "Run Reasoning Subset (\(runner.reasoningSubsetCases.count) Requests)",
                    bottomPadding: 0
                ) {
                    runner.run(cases: runner.reasoningSubsetCases)
                }
                .disabled(runner.reasoningSubsetCases.isEmpty)

                ButtonRow(
                    icon: .customSymbol("fork.knife"),
                    title: "Run Foods (\(runner.caseCount(for: runner.foodMeals, allPrompts: true)) Requests)",
                    bottomPadding: 0
                ) {
                    runner.run(runner.foodMeals, allPrompts: true)
                }
                .disabled(runner.foodMeals.isEmpty)

                ButtonRow(
                    icon: .customSymbol("drop.fill"),
                    title: "Run Drinks (\(runner.caseCount(for: runner.drinkMeals, allPrompts: true)) Requests)"
                ) {
                    runner.run(runner.drinkMeals, allPrompts: true)
                }
                .disabled(runner.drinkMeals.isEmpty)
            }
        }
        .padding(.horizontal)
    }

    private var mealsCard: some View {
        Card("Meals (\(runner.set.meals.count))") {
            RowGroup(.divider) {
                ForEach(runner.set.meals) { meal in
                    BaseRowLayout(
                        title: meal.id,
                        subtitle: "\(meal.kind) · \(meal.allPhotos.count) photos · \(meal.prompts.count) prompts"
                    ) {
                        Spacer()
                        Button {
                            runner.run([meal])
                        } label: {
                            Text("Run")
                                .font(.rowButton)
                                .padding(.horizontal, 14)
                                .frame(height: RowMetrics.controlHeight)
                                .background(Color.controlFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(runner.isRunning)
                    }
                }

                ForEach(runner.set.loadErrors, id: \.self) { error in
                    BaseRowLayout(
                        icon: .customSymbol("exclamationmark.triangle", tint: .red),
                        title: "Couldn't Load",
                        subtitle: error
                    ) {
                        Spacer()
                    }
                }
            }
        } menuItems: {
            Button {
                runner.reload()
            } label: {
                Label("Reload Meals", systemImage: "arrow.clockwise")
            }
        }
        .padding([.top, .horizontal])
    }

    private func runSubtitle(_ run: EvalRun) -> String {
        let summary = EvalSummary(run.results)
        let calories = summary.meanAbsoluteCaloriePercent.map { String(format: "kcal error %.0f%%", $0) }
        let size = summary.meanAbsoluteGramsPercent.map { String(format: "size error %.0f%%", $0) }
        let errors = summary.errorCount > 0 ? "\(summary.errorCount) errors" : nil
        let details = [calories, size, errors].compactMap(\.self).joined(separator: " · ")
        let sampling = run.greedy == true ? "greedy" : "random"
        let labels = run.readLabelText == true ? " · label text" : ""
        let header = "\(run.promptVersion) · \(run.model) · \(run.reasoning) · \(sampling)\(labels) · \(run.results.count) cases"
        return details.isEmpty ? header : "\(header)\n\(details)"
    }

    private var pastRunsCard: some View {
        Card("Past Runs (\(runner.pastRuns.count))") {
            RowGroup(.divider) {
                ForEach(runner.pastRuns) { run in
                    NavigationLink {
                        EvalRunView(run: run, meals: runner.set.meals)
                    } label: {
                        BaseRowLayout(
                            title: run.date.formatted(date: .abbreviated, time: .shortened),
                            subtitle: runSubtitle(run)
                        ) {
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.subtitle)
                                .foregroundStyle(Color.tertiaryText)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if let url = run.url {
                            ShareLink(item: url) {
                                Label("Share Run", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button(role: .destructive) {
                            withAnimation(.snappy) { runner.delete(run) }
                        } label: {
                            Label("Delete Run", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding([.top, .horizontal])
    }

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    setupCard

                    if runner.progress != nil {
                        EvalSummaryCard(
                            results: runner.results,
                            progress: runner.progress,
                            savedURL: runner.savedRunURL
                        )
                        .padding([.top, .horizontal])

                        if !runner.results.isEmpty {
                            EvalResultsCard(results: runner.results, meals: runner.set.meals)
                                .padding([.top, .horizontal])
                        }
                    }

                    FoodEvalCard()
                        .padding([.top, .horizontal])

                    DrinkRouterCard(meals: runner.set.meals, isEvalRunning: runner.isRunning)
                        .padding([.top, .horizontal])

                    RoutedScoringCard()
                        .padding([.top, .horizontal])

                    ReasoningProbeCard(meals: runner.set.meals, isEvalRunning: runner.isRunning)
                        .padding([.top, .horizontal])

                    mealsCard

                    if !runner.pastRuns.isEmpty {
                        pastRunsCard
                    }
                }
                .padding(.bottom)
            }
        }
        .navigationTitle("AI Evals")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadNewModelQuota() }
    }
}
#endif
