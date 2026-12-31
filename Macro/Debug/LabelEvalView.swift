//
//  LabelEvalView.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

#if DEBUG
import SwiftUI

private func labelValueRow(_ title: String, _ value: String) -> some View {
    BaseRowLayout(title: title, fitsRightContent: true) {
        Text(value)
            .font(.rowValue)
            .foregroundStyle(.secondary)
    }
}

private func labelTextBlock(_ text: String) -> some View {
    Text(text)
        .font(.subtitle)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
}

struct LabelEvalSummaryCard: View {
    var results: [LabelCaseResult]
    var progress: (done: Int, total: Int)? = nil
    var savedURL: URL? = nil

    var body: some View {
        let summary = LabelEvalSummary(results)
        Card("Summary") {
            RowGroup(.divider) {
                if let progress {
                    labelValueRow("Progress", "\(progress.done) / \(progress.total)")
                }
                labelValueRow("All Fields Right", "\(summary.perfectCount) / \(summary.caseCount)")
                labelValueRow("Fields Right", "\(summary.fieldsPassed) / \(summary.fieldCount)")
                labelValueRow("Fields Right Without Text Check", "\(summary.uncheckedPassed) / \(summary.fieldCount)")
                labelValueRow("Fields Right With Other Check", "\(summary.otherCheckPassed) / \(summary.fieldCount)")
                labelValueRow("Values Dropped by Text Check", "\(summary.droppedCount)")
                ForEach(summary.fieldAccuracy, id: \.field) { field in
                    labelValueRow(field.field, "\(field.passed) / \(field.total)")
                }
                labelValueRow("Errors", "\(summary.errorCount)")
                labelValueRow("Average Time", summary.meanSeconds.map { String(format: "%.1f s", $0) } ?? "-")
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

struct LabelEvalResultsCard: View {
    var results: [LabelCaseResult]
    var set: LabelEvalSet

    private func subtitle(_ result: LabelCaseResult) -> String {
        if let error = result.error { return error }
        let misses = result.fields.filter { !$0.passed }.map { "\($0.field) \($0.got) ≠ \($0.expected)" }
        let time = result.seconds.map { String(format: "%.1fs", $0) }
        return ([misses.isEmpty ? "All right" : misses.joined(separator: ", ")] + [time].compactMap(\.self))
            .joined(separator: " · ")
    }

    var body: some View {
        Card("Results") {
            RowGroup(.divider) {
                ForEach(results) { result in
                    NavigationLink {
                        LabelEvalResultView(
                            result: result,
                            labelCase: set.cases.first { $0.id == result.id }
                        )
                    } label: {
                        BaseRowLayout(title: result.id, subtitle: subtitle(result)) {
                            Spacer()
                            Text(result.error == nil ? "\(result.passedCount)/\(result.fields.count)" : "Error")
                                .font(.rowValue)
                                .foregroundStyle(result.isPerfect ? Color.primary : Color.red)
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

struct LabelEvalResultView: View {
    let result: LabelCaseResult
    let labelCase: EvalLabelCase?

    private var readingText: String {
        guard let reading = result.reading else { return "–" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(reading) else { return "–" }
        return String(decoding: data, as: UTF8.self)
    }

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    if let labelCase {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(labelCase.photos, id: \.self) { photo in
                                    if let image = UIImage(contentsOfFile: labelCase.folder.appending(path: photo).path(percentEncoded: false)) {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(height: 240)
                                            .clipShape(.rect(cornerRadius: 12))
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    Card("Fields") {
                        RowGroup(.divider) {
                            if let error = result.error {
                                labelValueRow("Error", error)
                            }
                            ForEach(result.fields) { field in
                                BaseRowLayout(
                                    icon: .customSymbol(
                                        field.passed ? "checkmark.circle.fill" : "xmark.circle.fill",
                                        tint: field.passed ? .green : .red
                                    ),
                                    title: field.field,
                                    subtitle: field.passed ? nil : "Expected \(field.expected)"
                                ) {
                                    Spacer()
                                    Text(field.got)
                                        .font(.rowValue)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let dropped = result.fill?.droppedFields, !dropped.isEmpty {
                                labelValueRow("Dropped (Not in Text)", dropped.joined(separator: ", "))
                            }
                            if let conversions = result.fill?.conversions, !conversions.isEmpty {
                                labelValueRow("Conversions", conversions.map(\.rawValue).joined(separator: ", "))
                            }
                            if let truth = labelCase?.truth.conversions, !truth.isEmpty {
                                labelValueRow("Expected Conversions", truth.joined(separator: ", "))
                            }
                        }
                    }
                    .padding([.top, .horizontal])

                    Card("Model Reading") {
                        labelTextBlock(readingText)
                    }
                    .padding([.top, .horizontal])

                    Card("Photo Text") {
                        RowGroup(.divider) {
                            if result.photoText.isEmpty {
                                labelTextBlock("No text found")
                            }
                            ForEach(result.photoText, id: \.photo) { reading in
                                labelTextBlock("Photo \(reading.photo + 1)\(reading.isNutritionLabel ? " · label" : "")\n\n\(reading.text)")
                            }
                        }
                    }
                    .padding([.top, .horizontal])

                    Card("Prompt") {
                        labelTextBlock(result.prompt)
                    }
                    .padding([.top, .horizontal])

                    if let notes = [labelCase?.truth.notes, labelCase?.notes].compactMap(\.self).joined(separator: "\n\n").nilIfEmpty {
                        Card("Notes") {
                            labelTextBlock(notes)
                        }
                        .padding([.top, .horizontal])
                    }
                }
                .padding(.bottom)
            }
        }
        .navigationTitle(result.id)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct LabelEvalRunView: View {
    let run: LabelEvalRun
    let set: LabelEvalSet

    var body: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Card("Run") {
                        RowGroup(.divider) {
                            labelValueRow("Date", run.date.formatted(date: .abbreviated, time: .shortened))
                            labelValueRow("Model", run.model)
                            labelValueRow("Photos", run.attachesPhotos ? "Attached" : "Text Only")
                            labelValueRow("Locate Table", run.locatesTable ? "On" : "Off")
                            labelValueRow("Prompt Version", run.promptVersion)
                        }
                    }
                    .padding(.horizontal)

                    LabelEvalSummaryCard(results: run.results, savedURL: run.url)
                        .padding([.top, .horizontal])

                    if !run.results.isEmpty {
                        LabelEvalResultsCard(results: run.results, set: set)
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

struct LabelEvalView: View {
    @Bindable private var runner = LabelEvalRunner.shared

    private var setupCard: some View {
        Card("Setup") {
            RowGroup(.divider) {
                BaseRowLayout(title: "Model") {
                    Spacer()
                    Picker("Model", selection: $runner.model) {
                        Text("On-Device").tag(EstimatorModel.onDevice)
                        Text("PCC").tag(EstimatorModel.cloud)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }

                ToggleRow(title: "Attach Photos", isOn: $runner.attachesPhotos)

                ToggleRow(title: "Locate Label Table", isOn: $runner.locatesTable)

                labelValueRow("Prompt Version", EstimatorPrompts.labelVersion)

                if AIStatusRow(model: runner.model).hasStatus {
                    AIStatusRow(model: runner.model)
                }
            }

            ButtonRow(
                icon: .customSymbol(runner.isRunning ? "stop.fill" : "play.fill"),
                title: runner.isRunning ? "Cancel" : "Run All (\(runner.set.cases.count) Cases)"
            ) {
                if runner.isRunning {
                    runner.cancel()
                } else {
                    runner.run(runner.set.cases)
                }
            }
            .disabled(!runner.isRunning && runner.set.cases.isEmpty)
        }
        .padding(.horizontal)
    }

    private var labelsCard: some View {
        Card("Labels (\(runner.set.labels.count))") {
            RowGroup(.divider) {
                ForEach(runner.set.labels) { label in
                    BaseRowLayout(
                        title: label.id,
                        subtitle: "\(label.kind) · \(label.format) · \(label.cases.map(\.caseID).joined(separator: ", "))"
                    ) {
                        Spacer()
                        Button {
                            runner.run(label.cases)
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
                Label("Reload Labels", systemImage: "arrow.clockwise")
            }
        }
        .padding([.top, .horizontal])
    }

    private func runSubtitle(_ run: LabelEvalRun) -> String {
        let summary = LabelEvalSummary(run.results)
        let variant = (run.attachesPhotos ? "photos" : "text only") + (run.locatesTable ? " · locate" : "")
        return "\(run.promptVersion) · \(run.model) · \(variant)\n\(summary.perfectCount)/\(summary.caseCount) perfect · fields \(summary.fieldsPassed)/\(summary.fieldCount)"
    }

    private var pastRunsCard: some View {
        Card("Past Runs (\(runner.pastRuns.count))") {
            RowGroup(.divider) {
                ForEach(runner.pastRuns) { run in
                    NavigationLink {
                        LabelEvalRunView(run: run, set: runner.set)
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
                        LabelEvalSummaryCard(
                            results: runner.results,
                            progress: runner.progress,
                            savedURL: runner.savedRunURL
                        )
                        .padding([.top, .horizontal])

                        if !runner.results.isEmpty {
                            LabelEvalResultsCard(results: runner.results, set: runner.set)
                                .padding([.top, .horizontal])
                        }
                    }

                    labelsCard

                    if !runner.pastRuns.isEmpty {
                        pastRunsCard
                    }
                }
                .padding(.bottom)
            }
        }
        .navigationTitle("Label Evals")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
