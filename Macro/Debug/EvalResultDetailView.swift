//
//  EvalResultDetailView.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/26/26.
//

#if DEBUG
import SwiftUI

struct EvalResultDetailView: View {
    let result: EvalCaseResult
    let meal: EvalMeal?

    private var photos: [UIImage] {
        guard let folder = meal?.folder else { return [] }
        return result.photos.compactMap { UIImage(contentsOfFile: folder.appending(path: $0).path(percentEncoded: false)) }
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "-" }
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func comparison(_ estimate: Double?, _ truth: Double?, unit: String) -> String {
        let base = "\(number(estimate)) / \(number(truth)) \(unit)"
        guard let estimate, let truth, truth > 0 else { return base }
        return base + String(format: "  (%+.0f%%)", (estimate - truth) / truth * 100)
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        BaseRowLayout(title: title, fitsRightContent: true) {
            Text(value)
                .font(.rowValue)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func textBlock(_ text: String, monospaced: Bool = false) -> some View {
        Text(text)
            .font(monospaced ? .system(size: 12, design: .monospaced) : .subtitle)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
    }

    private func macroLine(
        calories: Double,
        protein: Double,
        carbs: Double,
        fat: Double,
        fiber: Double?
    ) -> Text {
        let parts: [(RowIcon, Double)] = [
            (.protein, protein), (.carbs, carbs), (.fat, fat), (.fiber, fiber ?? 0),
        ]
        var line = RowIcon.calorie.macroText(
            EntryHelper.formatMacro(calories),
            iconSize: 12,
            valueSize: 12,
            valueColor: .primary,
            isFirst: true
        )
        for (icon, value) in parts where value > 0 {
            let text = icon.macroText(
                EntryHelper.formatMacro(value),
                iconSize: 12,
                valueSize: 12,
                valueColor: .primary,
                isFirst: false
            )
            line = Text("\(line)\(text)")
        }
        return line
    }

    private func itemRow(_ name: String, detail: String?, macros: Text, issue: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
                .font(.rowTitle)
            if let detail {
                Text(detail)
                    .font(.subtitle)
                    .foregroundStyle(.secondary)
            }
            macros
            if let issue {
                Text(issue)
                    .font(.subtitle)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, RowMetrics.verticalPadding)
    }

    private var copyText: String {
        var lines = [result.line, "", "PROMPT", result.prompt, "", "ITEMS"]
        lines += result.items.map {
            "\($0.name) | \($0.portion) | \(Int($0.grams)) g | \(Int($0.calories)) kcal | P \(number($0.protein)) C \(number($0.carbs)) F \(number($0.fat)) | \($0.weightState ?? "-") | \($0.confidence)"
        }
        lines += ["", "ASSUMPTIONS"] + result.assumptions
        lines += ["", "SOURCE", result.source ?? "-"]
        for reading in result.photoText {
            lines += ["", "PHOTO \(reading.photo + 1) TEXT (\(reading.isNutritionLabel ? "label, sent" : "not a label, not sent"))", reading.text]
        }
        if let reasoning = result.modelReasoning {
            lines += ["", "REASONING", reasoning]
        }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private var photosCard: some View {
        let images = photos
        if !images.isEmpty {
            Card("Photos (\(images.count))") {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(images.indices, id: \.self) { index in
                            Image(uiImage: images[index])
                                .resizable()
                                .scaledToFit()
                                .frame(height: 260)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal)
        }
    }

    private var comparisonCard: some View {
        Card("Estimate / Truth") {
            RowGroup(.divider) {
                if result.expectedNotFood || result.returnedNotFood == true {
                    valueRow(
                        "Not Food",
                        "\(result.returnedNotFood == true ? "yes" : "no") / \(result.expectedNotFood ? "yes" : "no")"
                    )
                }
                valueRow("Calories", comparison(result.calories, result.truthCalories, unit: "kcal"))
                valueRow("Protein", comparison(result.protein, result.truthProtein, unit: "g"))
                valueRow("Carbs", comparison(result.carbs, result.truthCarbs, unit: "g"))
                valueRow("Fat", comparison(result.fat, result.truthFat, unit: "g"))
                valueRow("Fiber", comparison(result.fiber, result.truthFiber, unit: "g"))
                valueRow("Portion", comparison(result.grams, result.truthGrams, unit: "g"))
                if result.truthDrinkML != nil || result.drinkML != nil {
                    valueRow("Drink Amount", comparison(result.drinkML, result.truthDrinkML, unit: "ml"))
                }
                if result.truthCaffeineMg != nil || (result.caffeineMg ?? 0) > 0 {
                    valueRow("Caffeine", comparison(result.caffeineMg, result.truthCaffeineMg, unit: "mg"))
                }
                if result.truthABV != nil || (result.abv ?? 0) > 0 {
                    valueRow("ABV", comparison(result.abv, result.truthABV, unit: "%"))
                }
                valueRow("Items", "\(result.items.count) / \(result.truthItemCount.map(String.init) ?? "-")")
                valueRow("Source", result.source ?? "-")
            }
        }
        .padding([.top, .horizontal])
    }

    private var estimatedItemsCard: some View {
        Card("Estimated Items") {
            RowGroup(.divider) {
                ForEach(result.items.indices, id: \.self) { index in
                    let item = result.items[index]
                    itemRow(
                        item.name,
                        detail: [
                            item.portion,
                            "\(number(item.grams)) g",
                            item.caloriesPerServing.flatMap { perServing in
                                (item.servings ?? 1) == 1 ? nil : "\(number(perServing)) kcal each"
                            },
                            item.weightState.map { "weighed \($0)" },
                            item.amountDetail,
                            "\(item.confidence) confidence",
                        ].compactMap(\.self).joined(separator: " · "),
                        macros: macroLine(
                            calories: item.calories,
                            protein: item.protein,
                            carbs: item.carbs,
                            fat: item.fat,
                            fiber: item.fiber
                        ),
                        issue: item.sanityIssue
                    )
                }
            }
        }
        .padding([.top, .horizontal])
    }

    @ViewBuilder
    private var truthCard: some View {
        if let truth = meal.flatMap({ meal in
            meal.prompt(id: result.promptID).map(meal.truth(for:)) ?? meal.truth
        }) {
            Card("True Items (\(truth.basis))") {
                RowGroup(.divider) {
                    ForEach((truth.items ?? []).indices, id: \.self) { index in
                        let item = truth.items![index]
                        itemRow(
                            item.name,
                            detail: item.grams.map { "\(number($0)) g" },
                            macros: macroLine(
                                calories: item.calories,
                                protein: item.protein,
                                carbs: item.carbs,
                                fat: item.fat,
                                fiber: item.fiber
                            )
                        )
                    }
                    if let notes = truth.notes, !notes.isEmpty {
                        textBlock(notes)
                    }
                    if result.portion != 1 {
                        valueRow("Scaled By", number(result.portion))
                    }
                }
            }
            .padding([.top, .horizontal])
        }
    }

    @ViewBuilder
    private var photoTextCard: some View {
        if result.readLabelText == true {
            Card("Photo Text") {
                RowGroup(.divider) {
                    if result.photoText.isEmpty {
                        valueRow("Text Found", "None")
                    }
                    ForEach(result.photoText, id: \.photo) { reading in
                        VStack(alignment: .leading, spacing: 0) {
                            BaseRowLayout(
                                title: "Photo \(reading.photo + 1)",
                                subtitle: reading.isNutritionLabel ? "Nutrition label, sent" : "Not a label, not sent",
                                fitsRightContent: true
                            ) {
                                Spacer()
                            }
                            textBlock(reading.text, monospaced: true)
                                .padding(.top, -12)
                        }
                    }
                }
            }
            .padding([.top, .horizontal])
        }
    }

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    photosCard

                    if let error = result.error {
                        Card("Error") {
                            textBlock(error)
                        }
                        .padding([.top, .horizontal])
                    } else {
                        comparisonCard
                        estimatedItemsCard
                        if !result.assumptions.isEmpty {
                            Card("Assumptions") {
                                InformationRow(blocks: [.bullets(result.assumptions)])
                            }
                            .padding([.top, .horizontal])
                        }
                    }

                    truthCard

                    photoTextCard

                    Card("Request") {
                        RowGroup(.divider) {
                            valueRow("Model", result.model)
                            valueRow("Reasoning", result.reasoning)
                            valueRow("Sampling", result.greedy == true ? "Greedy" : "Random")
                            valueRow("Label Text", result.readLabelText == true ? "On" : "Off")
                            if let textSeconds = result.textSeconds {
                                valueRow("Text Time", String(format: "%.1f s", textSeconds))
                            }
                            valueRow("Prompt Version", result.promptVersion)
                            valueRow("Time", result.seconds.map { String(format: "%.1f s", $0) } ?? "-")
                            valueRow(
                                "Reasoned",
                                result.reasoningEntries.map { $0 > 0 ? "Yes" : "No" } ?? "-"
                            )
                            valueRow("Reasoning Tokens", result.reasoningTokens.map(String.init) ?? "-")
                            valueRow("Output Tokens", result.outputTokens.map(String.init) ?? "-")
                            valueRow("Location", result.locationName ?? "-")
                            valueRow(
                                "Photo Time",
                                result.capturedAt?.formatted(date: .abbreviated, time: .shortened) ?? "-"
                            )
                        }
                    }
                    .padding([.top, .horizontal])

                    Card("Prompt Sent") {
                        textBlock(result.prompt.isEmpty ? "-" : result.prompt, monospaced: true)
                    }
                    .padding([.top, .horizontal])

                    Card("Instructions (\(result.promptVersion))") {
                        textBlock(EstimatorPrompts.mealInstructions, monospaced: true)
                    }
                    .padding([.top, .horizontal])
                }
                .padding(.bottom)
            }
        }
        .navigationTitle("\(result.mealID) · \(result.promptID)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = copyText
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("Copy Result")
            }
        }
    }
}

#Preview {
    let set = EvalSet.load()
    let meal = set.meals.first { $0.id == "chipotle-bowl" } ?? set.meals.first
    var result = EvalCaseResult(
        mealID: meal?.id ?? "meal",
        promptID: "photo-only",
        kind: meal?.kind ?? "restaurant",
        model: "cloud",
        reasoning: "moderate",
        promptVersion: EstimatorPrompts.version,
        expectedNotFood: false,
        truthCalories: meal?.truth?.totals.calories,
        truthProtein: meal?.truth?.totals.protein,
        truthCarbs: meal?.truth?.totals.carbs,
        truthFat: meal?.truth?.totals.fat,
        truthItemCount: meal?.truth?.items?.count
    )
    result.seconds = 6.5
    result.calories = 635
    result.protein = 47.5
    result.carbs = 69.5
    result.fat = 18.2
    result.grams = 562
    result.photos = meal?.photos ?? []
    result.items = [
        EvalItemSummary(name: "Chicken", portion: "about 3 oz", grams: 85, calories: 180, protein: 32, carbs: 0, fat: 7, fiber: 0, confidence: "medium"),
        EvalItemSummary(name: "White rice", portion: "about 1 cup", grams: 180, calories: 210, protein: 4, carbs: 40, fat: 4, fiber: 1, confidence: "medium"),
    ]
    result.assumptions = ["Portion sizes based on standard Chipotle serving amounts for a bowl."]
    if let meal, let prompt = meal.prompts.first {
        result.prompt = EstimatorPrompts.renderedMealPrompt(for: meal.request(for: prompt))
        result.locationName = meal.request(for: prompt).locationName
        result.capturedAt = meal.request(for: prompt).capturedAt
    }
    return NavigationStack {
        EvalResultDetailView(result: result, meal: meal)
    }
}
#endif
