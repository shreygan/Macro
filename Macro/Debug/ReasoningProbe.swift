//
//  ReasoningProbe.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/7/26.
//

#if DEBUG
import FoundationModels
import SwiftUI

@Generable
struct ReasoningProbeAnswer {
    var answer: String
    var cookies: Int
    var butterLeftGrams: Int
}

@Generable
struct ReasoningProbeMeal {
    var name: String
    var calories: Int
}

struct ReasoningProbeResult: Codable, Identifiable {
    var id: String { label }
    var label: String
    var level: String
    var format: String
    var greedy: Bool
    var hasPhoto: Bool
    var seconds: Double?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var reasoningEntries = 0
    var signatureBytes = 0
    var reasoningTextCharacters = 0
    var preview = ""
    var error: String?

    var line: String {
        var parts = ["[Probe] \(label)", level, format, greedy ? "greedy" : "default", hasPhoto ? "photo" : "no photo"]
        if let error {
            parts.append("ERROR \(error)")
        } else {
            parts.append("reasoning tokens \(reasoningTokens.map(String.init) ?? "-") / out \(outputTokens.map(String.init) ?? "-")")
            parts.append("entries \(reasoningEntries) signature \(signatureBytes) B text \(reasoningTextCharacters) chars")
            parts.append(seconds.map { String(format: "%.1fs", $0) } ?? "-")
        }
        return parts.joined(separator: " | ")
    }
}

@MainActor
@Observable
final class ReasoningProbe {
    static let shared = ReasoningProbe()

    var results: [ReasoningProbeResult] = []
    var progress: (done: Int, total: Int)?
    var savedURL: URL?

    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    private static let shortInstructions = "Answer the question. Work it out carefully."

    private static let question = """
        A cookie recipe makes 12 cookies and uses 150 g of butter. I have 400 g of butter and only bake whole batches. \
        Then I give away a third of the cookies and eat 2. How many cookies are left, and how much butter is left over?
        """

    private enum Body {
        case text
        case question(photo: EstimatorPhoto?)
        case mealSmall
        case mealFull
    }

    private struct Step {
        var label: String
        var level: ContextOptions.ReasoningLevel?
        var greedy: Bool
        var mealInstructions = false
        var body: Body
    }

    enum Mode {
        case full
        case bisect

        var stepCount: Int {
            switch self {
            case .full: 7
            case .bisect: 4
            }
        }
    }

    private static func steps(_ mode: Mode, photo: EstimatorPhoto?) -> [Step] {
        switch mode {
        case .full:
            [
                Step(label: "1 text, none", level: nil, greedy: false, body: .text),
                Step(label: "2 text, light", level: .light, greedy: false, body: .text),
                Step(label: "3 text, deep", level: .deep, greedy: false, body: .text),
                Step(label: "4 generable, deep", level: .deep, greedy: false, body: .question(photo: nil)),
                Step(label: "5 generable greedy, deep", level: .deep, greedy: true, body: .question(photo: nil)),
                Step(label: "6 generable greedy photo, deep", level: .deep, greedy: true, body: .question(photo: photo)),
                Step(label: "7 meal-v10 default sampling, deep", level: .deep, greedy: false, mealInstructions: true, body: .mealFull),
            ]
        case .bisect:
            [
                Step(label: "8 meal instructions + question, deep", level: .deep, greedy: true, mealInstructions: true, body: .question(photo: photo)),
                Step(label: "9 meal prompt + small schema, deep", level: .deep, greedy: true, body: .mealSmall),
                Step(label: "10 meal prompt + meal schema, deep", level: .deep, greedy: true, body: .mealFull),
                Step(label: "11 repeat of 7, deep", level: .deep, greedy: false, mealInstructions: true, body: .mealFull),
            ]
        }
    }

    func run(_ mode: Mode, meals: [EvalMeal]) {
        guard task == nil else { return }
        let meal = meals.first { $0.id == "chipotle-bowl" } ?? meals.first { !$0.photos.isEmpty }
        let request = meal.flatMap { meal in meal.prompts.first.map { meal.request(for: $0) } }
        let steps = Self.steps(mode, photo: request?.photos.first)
        results = []
        savedURL = nil
        progress = (0, steps.count)
        print("[Probe] START \(steps.count) requests")

        task = Task {
            for step in steps {
                if Task.isCancelled { break }
                let result = await Self.run(step, mealRequest: request)
                print(result.line)
                results.append(result)
                progress = (results.count, steps.count)
            }
            savedURL = save(results)
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private static func run(_ step: Step, mealRequest: MealEstimateRequest?) async -> ReasoningProbeResult {
        let format: String
        let hasPhoto: Bool
        switch step.body {
        case .text: (format, hasPhoto) = ("String", false)
        case .question(let photo): (format, hasPhoto) = ("Generable", photo != nil)
        case .mealSmall: (format, hasPhoto) = ("small meal Generable", true)
        case .mealFull: (format, hasPhoto) = ("MealEstimateOutput", true)
        }
        var result = ReasoningProbeResult(
            label: step.label,
            level: step.level.map { "\($0)" } ?? "none",
            format: format,
            greedy: step.greedy,
            hasPhoto: hasPhoto
        )
        let model = NutritionEstimator.shared.cloudModel
        let session = LanguageModelSession(
            model: model,
            instructions: step.mealInstructions ? EstimatorPrompts.mealInstructions : shortInstructions
        )
        let options = GenerationOptions(samplingMode: step.greedy ? .greedy : nil)
        let contextOptions = ContextOptions(reasoningLevel: step.level)
        switch step.body {
        case .mealFull, .mealSmall:
            if mealRequest == nil {
                result.error = "No meal photo found"
                return result
            }
        case .question, .text:
            break
        }
        let clock = ContinuousClock()
        let start = clock.now
        do throws(EstimatorError) {
            let (usage, preview) = try await NutritionEstimator.shared.withTimeout(NutritionEstimator.requestTimeout) {
                switch step.body {
                case .mealFull, .mealSmall:
                    let prompt = EstimatorPrompts.mealPrompt(for: mealRequest ?? MealEstimateRequest())
                    if case .mealSmall = step.body {
                        let response = try await session.respond(
                            to: prompt,
                            generating: ReasoningProbeMeal.self,
                            options: options,
                            contextOptions: contextOptions
                        )
                        return (response.usage, "\(response.content.name), \(response.content.calories) kcal")
                    }
                    let response = try await session.respond(
                        to: prompt,
                        generating: MealEstimateOutput.self,
                        options: options,
                        contextOptions: contextOptions
                    )
                    return (response.usage, response.content.mealEstimate.items.map(\.name).joined(separator: ", "))
                case .question(let photo):
                    let response = try await session.respond(
                        to: Prompt {
                            question
                            if let photo {
                                "This photo is unrelated to the question."
                                photo.attachment
                            }
                        },
                        generating: ReasoningProbeAnswer.self,
                        options: options,
                        contextOptions: contextOptions
                    )
                    return (
                        response.usage,
                        "\(response.content.cookies) cookies, \(response.content.butterLeftGrams) g butter"
                    )
                case .text:
                    let response = try await session.respond(to: question, options: options, contextOptions: contextOptions)
                    return (response.usage, String(response.content.prefix(200)))
                }
            }
            result.preview = preview
            let components = (clock.now - start).components
            result.seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            result.outputTokens = usage.output.totalTokenCount
            result.reasoningTokens = usage.output.reasoningTokenCount
            for entry in session.transcript {
                guard case .reasoning(let reasoning) = entry else { continue }
                result.reasoningEntries += 1
                result.signatureBytes += reasoning.signature?.count ?? 0
                for segment in reasoning.segments {
                    if case .text(let text) = segment {
                        result.reasoningTextCharacters += text.content.count
                    }
                }
            }
        } catch {
            result.error = [error.title, error.detail].compactMap(\.self).joined(separator: ": ")
        }
        return result
    }

    private func save(_ results: [ReasoningProbeResult]) -> URL? {
        guard
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appending(path: "ReasoningProbes")
        else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(results) else { return nil }
        let name = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let url = folder.appending(path: "\(name)-reasoning-probe.json")
        return (try? data.write(to: url)) == nil ? nil : url
    }
}

struct ReasoningProbeCard: View {
    @Bindable private var probe = ReasoningProbe.shared
    var meals: [EvalMeal]
    var isEvalRunning: Bool

    private func subtitle(_ result: ReasoningProbeResult) -> String {
        if let error = result.error { return error }
        let tokens = "reasoning \(result.reasoningTokens.map(String.init) ?? "-") / out \(result.outputTokens.map(String.init) ?? "-") tokens"
        let entries = "\(result.reasoningEntries) entries · \(result.signatureBytes) B signature · \(result.reasoningTextCharacters) chars"
        let time = result.seconds.map { String(format: "%.1f s", $0) } ?? "-"
        return "\(tokens)\n\(entries) · \(time)\n\(result.preview)"
    }

    var body: some View {
        Card("Reasoning Probe") {
            if !probe.results.isEmpty || probe.progress != nil {
                RowGroup(.divider) {
                    if let progress = probe.progress, probe.isRunning {
                        BaseRowLayout(title: "Progress", fitsRightContent: true) {
                            Text("\(progress.done) / \(progress.total)")
                                .font(.rowValue)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(probe.results) { result in
                        BaseRowLayout(title: result.label, subtitle: subtitle(result)) {
                            Spacer()
                        }
                    }
                    if let savedURL = probe.savedURL {
                        BaseRowLayout(title: "Saved Probe", subtitle: savedURL.lastPathComponent) {
                            Spacer()
                            ShareLink(item: savedURL) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.rowValue)
                            }
                        }
                    }
                }
            }

            ButtonRow(
                icon: .customSymbol(probe.isRunning ? "stop.fill" : "stethoscope"),
                title: probe.isRunning
                    ? "Cancel Probe" : "Run Probe (\(ReasoningProbe.Mode.full.stepCount) Requests)",
                bottomPadding: probe.isRunning ? 16 : 0
            ) {
                if probe.isRunning {
                    probe.cancel()
                } else {
                    probe.run(.full, meals: meals)
                }
            }
            .disabled(!probe.isRunning && isEvalRunning)

            if !probe.isRunning {
                ButtonRow(
                    icon: .customSymbol("arrow.triangle.branch"),
                    title: "Run Bisect (\(ReasoningProbe.Mode.bisect.stepCount) Requests)"
                ) {
                    probe.run(.bisect, meals: meals)
                }
                .disabled(isEvalRunning)
            }
        }
    }
}
#endif
