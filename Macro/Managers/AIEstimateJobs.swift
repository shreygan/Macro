//
//  AIEstimateJobs.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/27/26.
//

import SwiftData
import SwiftUI
import UIKit

@MainActor
@Observable
final class AIEstimateJobs {
    static let shared = AIEstimateJobs()

    enum Outcome: Equatable {
        case estimated(MealEstimate, promptVersion: String)
        case failed(
            title: String,
            message: String?,
            resetDate: Date? = nil,
            isPaused: Bool = false,
            isQuotaReached: Bool = false
        )
    }

    private struct Job {
        var id: UUID
        var task: Task<Void, Never>
    }

    private var jobs: [UUID: Job] = [:]
    private(set) var outcomes: [UUID: Outcome] = [:]

    @ObservationIgnored private var attached: Set<UUID> = []
    @ObservationIgnored private var readyToasts: [UUID: Toast] = [:]
    @ObservationIgnored private weak var presenter: ToastCenter?

    func isRunning(_ draftID: UUID) -> Bool {
        jobs[draftID] != nil
    }

    func attach(_ draftID: UUID) {
        attached.insert(draftID)
        withdrawReadyToast(for: draftID)
    }

    func detach(_ draftID: UUID) {
        attached.remove(draftID)
    }

    func open(_ draftID: UUID, in context: ModelContext, presenter: ToastCenter?) {
        readyToasts[draftID] = nil
        guard !attached.contains(draftID), let draft = DraftStore.fetch(id: draftID, in: context), draft.isAvailable
        else { return }
        presenter?.presentSheet(LogWithAIView(draft: draft), in: context)
    }

    private func withdrawReadyToast(for draftID: UUID) {
        guard let toast = readyToasts.removeValue(forKey: draftID) else { return }
        presenter?.withdraw(toast)
    }

    private func showReadyToast(for draftID: UUID, name: String, in context: ModelContext) {
        guard !attached.contains(draftID), let presenter else { return }
        let toast = Toast.estimateReady(
            draftID: draftID,
            name: name.isEmpty ? String(localized: "Log with AI") : name,
            in: context,
            presenter: presenter
        )
        readyToasts[draftID] = toast
        presenter.show(toast)
    }

    func start(
        draftID: UUID,
        request: MealEstimateRequest,
        input: AIEstimateInput,
        in context: ModelContext,
        estimator: NutritionEstimator = .shared,
        presenter: ToastCenter? = nil
    ) {
        guard jobs[draftID] == nil else { return }
        outcomes[draftID] = nil
        withdrawReadyToast(for: draftID)
        if let presenter { self.presenter = presenter }

        let jobID = UUID()
        let assertion = BackgroundAssertion(name: "AI Estimate")
        let task = Task {
            defer {
                assertion.end()
                if jobs[draftID]?.id == jobID {
                    withAnimation(.snappy) { jobs[draftID] = nil }
                }
            }
            async let photoText = PhotoTextReader.read(request.photos)
            async let route = estimator.route(request)
            var request = request
            request.photoText = await photoText
            let entryRoute = await route
            let prompt = MealPrompt(entryRoute.kind)
            print(
                "[Estimate] route \(entryRoute.kind.rawValue) → \(prompt.version) | \(entryRoute.duration) | \(entryRoute.fallback?.title ?? entryRoute.reason ?? "-")"
            )
            guard !Task.isCancelled else { return }
            do throws(EstimatorError) {
                let result = try await estimator.estimateMeal(request, prompt: prompt, using: .cloud, greedy: true)
                var estimate = result.estimate
                guard !Task.isCancelled else { return }
                if let source = estimate.source {
                    let sources = (try? context.fetch(FetchDescriptor<EntrySource>())) ?? []
                    estimate.source = EntrySource.matchingName(for: source, in: sources)
                }
                guard !estimate.notFood, !estimate.items.isEmpty else {
                    fail(
                        draftID,
                        with: .failed(
                            title: String(localized: "No Food Found"),
                            message: String(localized: "Try a photo of the meal or describe what you had.")
                        ),
                        in: context
                    )
                    return
                }
                guard save(estimate, promptVersion: result.promptVersion, for: input, toDraft: draftID, in: context)
                else { return }
                outcomes[draftID] = .estimated(estimate, promptVersion: result.promptVersion)
                showReadyToast(for: draftID, name: estimate.name, in: context)
            } catch {
                guard error != .cancelled, !Task.isCancelled else { return }
                let wasInBackground =
                    assertion.didEnterBackground || UIApplication.shared.applicationState != .active
                let pauseMessage: String? =
                    switch error {
                    case .rateLimited:
                        String(
                            localized: "Apple Intelligence limits requests while Macro is in the background. Tap Estimate to try again."
                        )
                    case .connectionLost:
                        String(
                            localized: "The connection dropped while Macro was in the background. Tap Estimate to try again."
                        )
                    default: nil
                    }
                if wasInBackground, let pauseMessage {
                    fail(
                        draftID,
                        with: .failed(
                            title: String(localized: "Estimate Paused"),
                            message: pauseMessage,
                            isPaused: true
                        ),
                        in: context
                    )
                    return
                }
                fail(
                    draftID,
                    with: .failed(
                        title: error.title,
                        message: error.message,
                        resetDate: error.quotaResetDate,
                        isQuotaReached: error.isQuotaReached
                    ),
                    in: context
                )
            }
        }
        withAnimation(.snappy) { jobs[draftID] = Job(id: jobID, task: task) }
    }

    func cancel(_ draftID: UUID) {
        jobs[draftID]?.task.cancel()
        withAnimation(.snappy) { jobs[draftID] = nil }
    }

    func rowStatus(for draftID: UUID, hasEstimate: Bool) -> String? {
        if isRunning(draftID) { return hasEstimate ? nil : String(localized: "Estimating…") }
        guard case .failed(_, _, _, let isPaused, _) = outcomes[draftID] else { return nil }
        return isPaused ? String(localized: "Estimate Paused") : String(localized: "Estimate Failed")
    }

    func restoreStrandedDrafts(in context: ModelContext) {
        let kind = DraftKind.aiEstimate.rawValue
        let drafts = (try? context.fetch(FetchDescriptor<EntryDraft>(predicate: #Predicate { $0.kindRawValue == kind }))) ?? []
        var restoredAny = false
        for draft in drafts where !isRunning(draft.id) {
            guard var state = draft.decodeState(AIEstimateDraftState.self), state.previous != nil else { continue }
            state.restorePrevious()
            draft.name = state.displayName
            draft.encodeState(state)
            restoredAny = true
        }
        if restoredAny { try? context.save() }
    }

    func discard(_ draftID: UUID) {
        cancel(draftID)
        outcomes[draftID] = nil
        withdrawReadyToast(for: draftID)
    }

    func takeOutcome(for draftID: UUID) -> Outcome? {
        outcomes.removeValue(forKey: draftID)
    }

    private func save(
        _ estimate: MealEstimate,
        promptVersion: String,
        for input: AIEstimateInput,
        toDraft draftID: UUID,
        in context: ModelContext
    ) -> Bool {
        guard let draft = DraftStore.fetch(id: draftID, in: context), draft.isAvailable,
            var state = draft.decodeState(AIEstimateDraftState.self)
        else { return false }
        state.estimate = estimate
        state.promptVersion = promptVersion
        state.estimateInput = input
        state.quickLog = nil
        state.route = AIEstimateRouter.route(for: estimate, in: context)
        state.routedState = nil
        state.isDrink = AIEstimateRouter.isDrinkOnly(estimate, in: context) ? true : nil
        state.previous = nil
        withAnimation(.snappy) {
            draft.name = estimate.name
            draft.encodeState(state)
        }
        try? context.save()
        return true
    }

    private func fail(_ draftID: UUID, with outcome: Outcome, in context: ModelContext) {
        if let draft = DraftStore.fetch(id: draftID, in: context), draft.isAvailable,
            var state = draft.decodeState(AIEstimateDraftState.self), state.previous != nil
        {
            state.restorePrevious()
            withAnimation(.snappy) {
                draft.name = state.displayName
                draft.encodeState(state)
            }
            try? context.save()
        }
        outcomes[draftID] = outcome
    }
}

@MainActor
private final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid
    private var observer: (any NSObjectProtocol)?
    private(set) var didEnterBackground = false

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didEnterBackground = true }
        }
    }

    func end() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
