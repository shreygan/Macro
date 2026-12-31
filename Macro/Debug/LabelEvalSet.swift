//
//  LabelEvalSet.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

#if DEBUG
import Foundation
import Observation

struct LabelTruthServing: Codable, Equatable {
    var amount: Double?
    var unit: String?
    var plural: String?
    var weight: Double?
    var weightUnit: String?
}

struct LabelTruth: Codable, Equatable {
    var printedServing: String?
    var column: String?
    var serving: LabelTruthServing
    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var fiber: Double?
    var caffeine: Double?
    var abv: Double?
    var conversions: [String]?
    var blankOrZero: [String]?
    var notes: String?
}

struct EvalLabelCase: Identifiable, Equatable {
    var labelID: String
    var caseID: String
    var photos: [String]
    var truth: LabelTruth
    var notes: String?
    var folder: URL

    var id: String { "\(labelID)/\(caseID)" }

    var request: LabelReadRequest {
        LabelReadRequest(photos: photos.map { .file(folder.appending(path: $0)) })
    }
}

struct EvalLabel: Identifiable, Equatable {
    var id: String
    var name: String
    var kind: String
    var format: String
    var tags: [String]
    var cases: [EvalLabelCase]
}

struct LabelEvalSet {
    var labels: [EvalLabel] = []
    var loadErrors: [String] = []

    var cases: [EvalLabelCase] { labels.flatMap(\.cases) }

    static func load() -> LabelEvalSet {
        var set = LabelEvalSet()
        guard let bundle = Bundle.main.url(forResource: "Evals", withExtension: "bundle") else {
            set.loadErrors.append("Evals.bundle isn't in this build.")
            return set
        }
        let folders =
            (try? FileManager.default.contentsOfDirectory(
                at: bundle.appending(path: "labels"),
                includingPropertiesForKeys: [.isDirectoryKey]
            )) ?? []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let id = folder.lastPathComponent
            guard !id.hasPrefix("_"), !id.hasPrefix("."),
                (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { continue }
            do {
                set.labels.append(try label(id: id, folder: folder))
            } catch {
                set.loadErrors.append("\(id): \(error.localizedDescription)")
            }
        }
        return set
    }

    private static func label(id: String, folder: URL) throws -> EvalLabel {
        let data = try Data(contentsOf: folder.appending(path: "label.json"))
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let baseTruth = json["truth"] as? [String: Any],
            let rawCases = json["cases"] as? [[String: Any]]
        else {
            throw CocoaError(.coderReadCorrupt)
        }
        var cases: [EvalLabelCase] = []
        for rawCase in rawCases {
            guard let caseID = rawCase["id"] as? String, let photos = rawCase["photos"] as? [String] else {
                throw CocoaError(.coderValueNotFound)
            }
            let missing = photos.filter {
                !FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
            }
            guard missing.isEmpty else {
                throw CocoaError(
                    .fileNoSuchFile,
                    userInfo: [NSLocalizedDescriptionKey: "\(caseID): missing \(missing.joined(separator: ", "))"]
                )
            }
            var merged = baseTruth
            for (key, value) in rawCase["truth"] as? [String: Any] ?? [:] {
                merged[key] = value
            }
            let truthData = try JSONSerialization.data(withJSONObject: merged)
            let truth = try JSONDecoder().decode(LabelTruth.self, from: truthData)
            cases.append(
                EvalLabelCase(
                    labelID: id,
                    caseID: caseID,
                    photos: photos,
                    truth: truth,
                    notes: rawCase["notes"] as? String,
                    folder: folder
                )
            )
        }
        return EvalLabel(
            id: id,
            name: json["name"] as? String ?? id,
            kind: json["kind"] as? String ?? "food",
            format: json["format"] as? String ?? "us",
            tags: json["tags"] as? [String] ?? [],
            cases: cases
        )
    }
}

struct LabelFieldResult: Codable, Equatable, Identifiable {
    var field: String
    var expected: String
    var got: String
    var passed: Bool

    var id: String { field }

    static let fields = [
        "servingAmount", "servingUnit", "servingWeight", "servingWeightUnit",
        "calories", "protein", "carbs", "fat", "fiber", "caffeine", "abv",
    ]

    static func score(_ fill: LabelFill, against truth: LabelTruth) -> [LabelFieldResult] {
        let lenient = Set(truth.blankOrZero ?? [])

        func text(_ value: Double?) -> String {
            value.map { String(format: "%g", $0) } ?? "–"
        }

        func number(_ field: String, _ got: Double?, _ expected: Double?, tolerance: Double) -> LabelFieldResult {
            let passed: Bool
            switch (got, expected) {
            case (nil, nil): passed = true
            case (let got?, nil): passed = lenient.contains(field) && got == 0
            case (nil, .some): passed = false
            case (let got?, let expected?): passed = abs(got - expected) <= tolerance
            }
            return LabelFieldResult(field: field, expected: text(expected), got: text(got), passed: passed)
        }

        func word(_ field: String, _ got: String?, _ expected: String?) -> LabelFieldResult {
            let passed = got?.lowercased() == expected?.lowercased()
            return LabelFieldResult(field: field, expected: expected ?? "–", got: got ?? "–", passed: passed)
        }

        var results = [
            number("servingAmount", fill.servingAmount, truth.serving.amount, tolerance: 0.011),
            word("servingUnit", fill.servingUnit, truth.serving.unit),
            number("servingWeight", fill.servingWeight, truth.serving.weight, tolerance: 1),
        ]
        if truth.serving.weight != nil {
            results.append(word("servingWeightUnit", fill.servingWeightUnit, truth.serving.weightUnit))
        }
        results += [
            number("calories", fill.calories, truth.calories, tolerance: 0.5),
            number("protein", fill.protein, truth.protein, tolerance: 0.05),
            number("carbs", fill.carbs, truth.carbs, tolerance: 0.05),
            number("fat", fill.fat, truth.fat, tolerance: 0.05),
            number("fiber", fill.fiber, truth.fiber, tolerance: 0.05),
            number("caffeine", fill.caffeine, truth.caffeine, tolerance: 0.5),
            number("abv", fill.abv, truth.abv, tolerance: 0.05),
        ]
        return results
    }
}

struct LabelCaseResult: Codable, Equatable, Identifiable {
    var labelID: String
    var caseID: String
    var model: String
    var promptVersion: String
    var attachesPhotos: Bool
    var locatesTable: Bool
    var photos: [String]
    var prompt = ""
    var photoText: [PhotoText] = []
    var textSeconds: Double?
    var seconds: Double?
    var error: String?
    var reading: LabelReading?
    var fill: LabelFill?
    var fields: [LabelFieldResult] = []
    var uncheckedFields: [LabelFieldResult]?
    var otherCheckFields: [LabelFieldResult]?

    var id: String { "\(labelID)/\(caseID)" }
    var passedCount: Int { fields.filter(\.passed).count }
    var isPerfect: Bool { error == nil && !fields.isEmpty && fields.allSatisfy(\.passed) }

    var line: String {
        var parts = ["[Label] \(id)", model, attachesPhotos ? "photos" : "text only"]
        if locatesTable { parts.append("locate") }
        if let error {
            parts.append("ERROR \(error)")
        } else {
            parts.append("\(passedCount)/\(fields.count) fields")
            if let uncheckedFields {
                parts.append("unchecked \(uncheckedFields.filter(\.passed).count)/\(uncheckedFields.count)")
            }
            if let otherCheckFields {
                parts.append("other check \(otherCheckFields.filter(\.passed).count)/\(otherCheckFields.count)")
            }
            let misses = fields.filter { !$0.passed }.map { "\($0.field) \($0.got)≠\($0.expected)" }
            if !misses.isEmpty { parts.append(misses.joined(separator: ", ")) }
            if let dropped = fill?.droppedFields, !dropped.isEmpty {
                parts.append("dropped \(dropped.joined(separator: ", "))")
            }
        }
        if let seconds { parts.append(String(format: "%.1fs", seconds)) }
        return parts.joined(separator: " | ")
    }
}

struct LabelEvalSummary: Equatable {
    var caseCount = 0
    var errorCount = 0
    var perfectCount = 0
    var fieldsPassed = 0
    var fieldCount = 0
    var uncheckedPassed = 0
    var otherCheckPassed = 0
    var droppedCount = 0
    var fieldAccuracy: [(field: String, passed: Int, total: Int)] = []
    var meanSeconds: Double?

    static func == (lhs: LabelEvalSummary, rhs: LabelEvalSummary) -> Bool {
        lhs.line == rhs.line
    }

    init(_ results: [LabelCaseResult]) {
        caseCount = results.count
        errorCount = results.filter { $0.error != nil }.count
        perfectCount = results.filter(\.isPerfect).count
        let fields = results.flatMap(\.fields)
        fieldsPassed = fields.filter(\.passed).count
        fieldCount = fields.count
        uncheckedPassed = results.flatMap { $0.uncheckedFields ?? [] }.filter(\.passed).count
        otherCheckPassed = results.flatMap { $0.otherCheckFields ?? [] }.filter(\.passed).count
        droppedCount = results.reduce(0) { $0 + ($1.fill?.droppedFields.count ?? 0) }
        fieldAccuracy = LabelFieldResult.fields.compactMap { name in
            let matching = fields.filter { $0.field == name }
            guard !matching.isEmpty else { return nil }
            return (name, matching.filter(\.passed).count, matching.count)
        }
        let seconds = results.compactMap(\.seconds)
        meanSeconds = seconds.isEmpty ? nil : seconds.reduce(0, +) / Double(seconds.count)
    }

    var line: String {
        let fields = fieldAccuracy.map { "\($0.field) \($0.passed)/\($0.total)" }.joined(separator: " ")
        return [
            "[Label] SUMMARY \(caseCount) cases, \(errorCount) errors, \(perfectCount) perfect",
            "fields \(fieldsPassed)/\(fieldCount) (unchecked \(uncheckedPassed), other check \(otherCheckPassed), dropped \(droppedCount))",
            fields,
            "avg \(meanSeconds.map { String(format: "%.1fs", $0) } ?? "-")",
        ].joined(separator: " | ")
    }
}

struct LabelEvalRun: Codable, Identifiable, Equatable {
    var date: Date
    var promptVersion: String
    var instructions: String
    var model: String
    var attachesPhotos: Bool
    var locatesTable: Bool
    var summary: String
    var results: [LabelCaseResult]

    var url: URL?

    var id: String { url?.lastPathComponent ?? date.ISO8601Format() }

    private enum CodingKeys: String, CodingKey {
        case date, promptVersion, instructions, model, attachesPhotos, locatesTable, summary, results
    }

    static var folder: URL? {
        EvalRun.folder?.appending(path: "Labels")
    }

    static func loadAll() -> [LabelEvalRun] {
        guard let folder,
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                    var run = try? decoder.decode(LabelEvalRun.self, from: data)
                else { return nil }
                run.url = url
                return run
            }
            .sorted { $0.date > $1.date }
    }
}

@MainActor
@Observable
final class LabelEvalRunner {
    static let shared = LabelEvalRunner()

    var set = LabelEvalSet.load()
    var pastRuns = LabelEvalRun.loadAll()
    var model: EstimatorModel = .onDevice
    var attachesPhotos = true
    var locatesTable = false
    var results: [LabelCaseResult] = []
    var progress: (done: Int, total: Int)?
    var savedRunURL: URL?

    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    func reload() {
        set = LabelEvalSet.load()
        pastRuns = LabelEvalRun.loadAll()
    }

    func delete(_ run: LabelEvalRun) {
        if let url = run.url {
            try? FileManager.default.removeItem(at: url)
        }
        pastRuns.removeAll { $0.id == run.id }
    }

    func run(_ cases: [EvalLabelCase]) {
        guard task == nil else { return }
        results = []
        savedRunURL = nil
        progress = (0, cases.count)
        let model = model
        let attachesPhotos = attachesPhotos
        let locatesTable = locatesTable
        print("[Label] START \(cases.count) cases | \(model.rawValue) | \(attachesPhotos ? "photos" : "text only") | \(locatesTable ? "locate" : "whole photo") | \(EstimatorPrompts.labelVersion)")

        task = Task {
            for labelCase in cases {
                if Task.isCancelled { break }
                let result = await Self.run(
                    labelCase,
                    model: model,
                    attachesPhotos: attachesPhotos,
                    locatesTable: locatesTable
                )
                print(result.line)
                results.append(result)
                progress = (results.count, cases.count)
            }
            let summary = LabelEvalSummary(results)
            print(summary.line)
            savedRunURL = save(
                results,
                summary: summary,
                model: model,
                attachesPhotos: attachesPhotos,
                locatesTable: locatesTable
            )
            pastRuns = LabelEvalRun.loadAll()
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private static func seconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private static func run(
        _ labelCase: EvalLabelCase,
        model: EstimatorModel,
        attachesPhotos: Bool,
        locatesTable: Bool
    ) async -> LabelCaseResult {
        var result = LabelCaseResult(
            labelID: labelCase.labelID,
            caseID: labelCase.caseID,
            model: model.rawValue,
            promptVersion: EstimatorPrompts.labelVersion,
            attachesPhotos: attachesPhotos,
            locatesTable: locatesTable,
            photos: labelCase.photos
        )
        var request = labelCase.request
        request.attachesPhotos = attachesPhotos
        let clock = ContinuousClock()
        let start = clock.now
        request.photoText = await PhotoTextReader.readLabels(request.photos, locatesTable: locatesTable)
        result.textSeconds = seconds(clock.now - start)
        result.photoText = request.photoText
        result.prompt = EstimatorPrompts.renderedLabelPrompt(for: request)
        do {
            let response = try await NutritionEstimator.shared.readLabel(request, using: model)
            result.seconds = seconds(response.duration)
            result.reading = response.reading
            let text = request.photoText.map(\.text).joined(separator: "\n")
            let check = model.labelTextCheck
            let fill = response.reading.fill(text: text, check: check)
            result.fill = fill
            result.fields = LabelFieldResult.score(fill, against: labelCase.truth)
            result.uncheckedFields = LabelFieldResult.score(
                response.reading.fill(text: text, check: .none),
                against: labelCase.truth
            )
            result.otherCheckFields = LabelFieldResult.score(
                response.reading.fill(text: text, check: check == .numbers ? .words : .numbers),
                against: labelCase.truth
            )
        } catch {
            result.error = [error.title, error.detail ?? error.message].compactMap(\.self).joined(separator: ": ")
        }
        return result
    }

    private func save(
        _ results: [LabelCaseResult],
        summary: LabelEvalSummary,
        model: EstimatorModel,
        attachesPhotos: Bool,
        locatesTable: Bool
    ) -> URL? {
        let run = LabelEvalRun(
            date: .now,
            promptVersion: EstimatorPrompts.labelVersion,
            instructions: EstimatorPrompts.labelInstructions,
            model: model.rawValue,
            attachesPhotos: attachesPhotos,
            locatesTable: locatesTable,
            summary: summary.line,
            results: results,
            url: nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(run), let folder = LabelEvalRun.folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let variant = (attachesPhotos ? "photos" : "text") + (locatesTable ? "-locate" : "")
        let url = folder.appending(path: "\(stamp)-\(EstimatorPrompts.labelVersion)-\(model.rawValue)-\(variant).json")
        do {
            try data.write(to: url)
            print("[Label] SAVED \(url.path(percentEncoded: false))")
            return url
        } catch {
            return nil
        }
    }
}
#endif
