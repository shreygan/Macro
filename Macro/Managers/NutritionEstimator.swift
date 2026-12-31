//
//  NutritionEstimator.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/26/26.
//

import Foundation
import FoundationModels
import Observation

enum EstimatorModel: String, CaseIterable, Identifiable, Sendable {
    case cloud
    case onDevice

    var id: Self { self }

    var title: String {
        switch self {
        case .cloud: String(localized: "Private Cloud Compute")
        case .onDevice: String(localized: "On-Device")
        }
    }

    var labelTextCheck: LabelTextCheck {
        switch self {
        case .cloud: .words
        case .onDevice: .numbers
        }
    }
}

enum EstimatorAvailability: Equatable {
    case available
    case unavailable(String)

    var isAvailable: Bool { self == .available }
}

enum EstimatorError: Error, Equatable {
    case unavailable(String)
    case offline
    case serviceUnavailable
    case quotaReached(resetDate: Date?)
    case rateLimited(resetDate: Date?)
    case blocked
    case refused
    case tooLarge
    case timedOut
    case connectionLost
    case cancelled
    case failed(String)

    var title: String {
        switch self {
        case .unavailable(let reason): reason
        case .offline: String(localized: "You're Offline")
        case .serviceUnavailable: String(localized: "AI Is Unavailable Right Now")
        case .quotaReached: String(localized: "Daily AI Limit Reached")
        case .rateLimited: String(localized: "Too Many Requests")
        case .blocked, .refused: String(localized: "Couldn't Estimate This")
        case .tooLarge: String(localized: "Too Much to Estimate")
        case .timedOut: String(localized: "Estimate Took Too Long")
        case .connectionLost: String(localized: "Connection Lost")
        case .cancelled: String(localized: "Estimate Cancelled")
        case .failed: String(localized: "Couldn't Estimate")
        }
    }

    var quotaResetDate: Date? {
        guard case .quotaReached(let resetDate) = self else { return nil }
        return resetDate
    }

    var isQuotaReached: Bool {
        guard case .quotaReached = self else { return false }
        return true
    }

    var message: String? {
        switch self {
        case .unavailable, .cancelled: nil
        case .offline: String(localized: "AI estimates need an internet connection.")
        case .serviceUnavailable, .timedOut: String(localized: "Try again in a little while.")
        case .quotaReached(let resetDate):
            resetDate.map {
                String(localized: "Resets \($0.formatted(.relative(presentation: .named)))")
            }
        case .rateLimited: String(localized: "Try again in a moment.")
        case .blocked, .refused: String(localized: "Try different photos or a different description.")
        case .tooLarge: String(localized: "Try fewer photos or a shorter description.")
        case .connectionLost: String(localized: "Check your connection and try again.")
        case .failed: String(localized: "Something went wrong. Try again.")
        }
    }

    var detail: String? {
        guard case .failed(let detail) = self else { return nil }
        return detail
    }
}

enum MealPrompt: String, Codable, Sendable {
    case meal
    case drink

    init(_ kind: EntryKind) {
        self = kind == .drinksOnly ? .drink : .meal
    }

    var version: String {
        switch self {
        case .meal: EstimatorPrompts.version
        case .drink: EstimatorPrompts.drinkVersion
        }
    }
}

struct MealEstimateResult: Sendable {
    var estimate: MealEstimate
    var model: EstimatorModel
    var duration: Duration
    var promptVersion: String
    var reasoning: String?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var reasoningEntries = 0
}

struct FoodEstimateResult: Sendable {
    var estimate: FoodEstimate
    var model: EstimatorModel
    var duration: Duration
    var promptVersion: String
    var outputTokens: Int?
    var reasoningEntries = 0
}

struct LabelReadingResult: Sendable {
    var reading: LabelReading
    var model: EstimatorModel
    var duration: Duration
    var promptVersion: String
    var fallbackReason: EstimatorError? = nil
}

@MainActor
@Observable
final class NutritionEstimator {
    static let shared = NutritionEstimator()

    let cloudModel = PrivateCloudComputeLanguageModel()

    var showsAIFeatures: Bool {
        if case .unavailable(.deviceNotEligible) = cloudModel.availability { return false }
        return true
    }

    var isAppleIntelligenceOff: Bool {
        SystemLanguageModel.default.availability == .unavailable(.appleIntelligenceNotEnabled)
    }

    func availability(for model: EstimatorModel) -> EstimatorAvailability {
        switch model {
        case .cloud:
            switch cloudModel.availability {
            case .available:
                return .available
            case .unavailable(.deviceNotEligible):
                return .unavailable(String(localized: "Needs an Apple Intelligence Device"))
            case .unavailable where SystemLanguageModel.default.availability
                == .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable(String(localized: "Apple Intelligence Is Off"))
            case .unavailable(.systemNotReady):
                return .unavailable(String(localized: "Apple Intelligence Is Setting Up"))
            case .unavailable:
                return .unavailable(String(localized: "AI Is Unavailable"))
            }
        case .onDevice:
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.deviceNotEligible):
                return .unavailable(String(localized: "Needs an Apple Intelligence Device"))
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable(String(localized: "Apple Intelligence Is Off"))
            case .unavailable(.modelNotReady):
                return .unavailable(String(localized: "Apple Intelligence Is Setting Up"))
            case .unavailable:
                return .unavailable(String(localized: "AI Is Unavailable"))
            }
        }
    }

    var quotaUsage: PrivateCloudComputeLanguageModel.QuotaUsage {
        cloudModel.quotaUsage
    }

    func estimateMeal(
        _ request: MealEstimateRequest,
        prompt: MealPrompt = .meal,
        using model: EstimatorModel = .cloud,
        reasoning: ContextOptions.ReasoningLevel? = .moderate,
        greedy: Bool = false
    ) async throws(EstimatorError) -> MealEstimateResult {
        let estimate: MealEstimate
        let response: (duration: Duration, reasoning: String?, usage: LanguageModelSession.Usage, reasoningEntries: Int)
        switch prompt {
        case .meal:
            let output = try await respond(
                to: EstimatorPrompts.mealPrompt(for: request),
                generating: MealEstimateOutput.self,
                instructions: EstimatorPrompts.mealInstructions,
                using: model,
                reasoning: reasoning,
                greedy: greedy
            )
            estimate = output.content.mealEstimate
            response = (output.duration, output.reasoning, output.usage, output.reasoningEntries)
        case .drink:
            let output = try await respond(
                to: EstimatorPrompts.mealPrompt(for: request),
                generating: MealEstimate.self,
                instructions: EstimatorPrompts.drinkPromptInstructions,
                using: model,
                reasoning: reasoning,
                greedy: greedy
            )
            estimate = output.content
            response = (output.duration, output.reasoning, output.usage, output.reasoningEntries)
        }
        return MealEstimateResult(
            estimate: estimate,
            model: model,
            duration: response.duration,
            promptVersion: prompt.version,
            reasoning: response.reasoning,
            outputTokens: response.usage.output.totalTokenCount,
            reasoningTokens: response.usage.output.reasoningTokenCount,
            reasoningEntries: response.reasoningEntries
        )
    }

    static let requestTimeout: Duration = .seconds(60)
    // Good PCC label reads take ≤ 6 s; past 12 s it's the connection, and on-device reads in ~4 s.
    static let cloudLabelTimeout: Duration = .seconds(12)
    static let onDeviceLabelTimeout: Duration = .seconds(30)
    nonisolated static let routeTimeout: Duration = .seconds(3)

    private var routerSession: LanguageModelSession?

    func prewarmRouter() {
        guard routerSession == nil, availability(for: .onDevice).isAvailable else { return }
        let session = LanguageModelSession(instructions: EstimatorPrompts.routeInstructions)
        session.prewarm()
        routerSession = session
    }

    func route(_ request: MealEstimateRequest, timeout: Duration = routeTimeout) async -> EntryRouteResult {
        let clock = ContinuousClock()
        let start = clock.now
        if case .unavailable(let reason) = availability(for: .onDevice) {
            return EntryRouteResult(kind: .hasFood, duration: .zero, fallback: .unavailable(reason))
        }
        let session = routerSession ?? LanguageModelSession(instructions: EstimatorPrompts.routeInstructions)
        routerSession = nil
        let prompt = EstimatorPrompts.routePrompt(for: request)
        do throws(EstimatorError) {
            let answer = try await withTimeout(timeout) {
                try await session.respond(
                    to: prompt,
                    generating: EntryKindAnswer.self,
                    options: GenerationOptions(samplingMode: .greedy)
                ).content
            }
            return EntryRouteResult(kind: answer.kind, reason: answer.reason, duration: clock.now - start)
        } catch {
            return EntryRouteResult(kind: .hasFood, duration: clock.now - start, fallback: error)
        }
    }

    func estimateFood(
        _ request: FoodEstimateRequest,
        using model: EstimatorModel = .cloud,
        reasoning: ContextOptions.ReasoningLevel? = .moderate,
        greedy: Bool = true
    ) async throws(EstimatorError) -> FoodEstimateResult {
        let output = try await respond(
            to: Prompt { EstimatorPrompts.foodPrompt(for: request) },
            generating: FoodEstimate.self,
            instructions: EstimatorPrompts.foodInstructions,
            using: model,
            reasoning: reasoning,
            greedy: greedy
        )
        return FoodEstimateResult(
            estimate: output.content,
            model: model,
            duration: output.duration,
            promptVersion: EstimatorPrompts.foodVersion,
            outputTokens: output.usage.output.totalTokenCount,
            reasoningEntries: output.reasoningEntries
        )
    }

    func respond<Content: Generable & Sendable>(
        to prompt: Prompt,
        generating type: Content.Type,
        instructions: String,
        using model: EstimatorModel,
        reasoning: ContextOptions.ReasoningLevel?,
        greedy: Bool
    ) async throws(EstimatorError) -> (
        content: Content, duration: Duration, reasoning: String?, usage: LanguageModelSession.Usage, reasoningEntries: Int
    ) {
        if case .unavailable(let reason) = availability(for: model) {
            throw .unavailable(reason)
        }

        let session: LanguageModelSession
        switch model {
        case .cloud:
            session = LanguageModelSession(model: cloudModel, instructions: instructions)
        case .onDevice:
            session = LanguageModelSession(instructions: instructions)
        }
        let contextOptions = ContextOptions(reasoningLevel: model == .cloud ? reasoning : nil)
        let options = GenerationOptions(samplingMode: greedy ? .greedy : nil)

        let clock = ContinuousClock()
        let start = clock.now
        let (content, usage) = try await withTimeout(Self.requestTimeout) {
            let response = try await session.respond(
                to: prompt,
                generating: type,
                options: options,
                contextOptions: contextOptions
            )
            return (response.content, response.usage)
        }
        let reasoningEntries = session.transcript.filter {
            if case .reasoning = $0 { true } else { false }
        }.count
        return (
            content, clock.now - start, Self.reasoningText(in: session.transcript), usage,
            reasoningEntries
        )
    }

    func withTimeout<Value: Sendable>(
        _ timeout: Duration,
        _ operation: @escaping @MainActor () async throws -> Value
    ) async throws(EstimatorError) -> Value {
        let work = Task { try await operation() }
        let timer = Task {
            try await Task.sleep(for: timeout, clock: .suspending)
            work.cancel()
        }
        defer { timer.cancel() }
        do {
            return try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
        } catch {
            if work.isCancelled, !Task.isCancelled { throw .timedOut }
            throw Self.mapped(error)
        }
    }

    func scanLabel(_ request: LabelReadRequest) async throws(EstimatorError) -> LabelReadingResult {
        do {
            return try await readLabel(request, using: .cloud)
        } catch {
            switch error {
            case .unavailable, .offline, .serviceUnavailable, .quotaReached, .rateLimited, .connectionLost, .timedOut:
                var result = try await readLabel(request, using: .onDevice)
                result.fallbackReason = error
                return result
            default:
                throw error
            }
        }
    }

    func readLabel(
        _ request: LabelReadRequest,
        using model: EstimatorModel
    ) async throws(EstimatorError) -> LabelReadingResult {
        if case .unavailable(let reason) = availability(for: model) {
            throw .unavailable(reason)
        }

        let session: LanguageModelSession
        switch model {
        case .cloud:
            session = LanguageModelSession(model: cloudModel, instructions: EstimatorPrompts.labelInstructions)
        case .onDevice:
            session = LanguageModelSession(instructions: EstimatorPrompts.labelInstructions)
        }

        let clock = ContinuousClock()
        let start = clock.now
        let prompt = EstimatorPrompts.labelPrompt(for: request)
        let timeout = model == .cloud ? Self.cloudLabelTimeout : Self.onDeviceLabelTimeout
        let reading = try await withTimeout(timeout) {
            try await session.respond(
                to: prompt,
                generating: LabelReading.self,
                options: GenerationOptions(samplingMode: .greedy)
            ).content
        }
        return LabelReadingResult(
            reading: reading,
            model: model,
            duration: clock.now - start,
            promptVersion: EstimatorPrompts.labelVersion
        )
    }

    private static func reasoningText(in transcript: Transcript) -> String? {
        let entries = transcript.compactMap { entry -> String? in
            guard case .reasoning(let reasoning) = entry else { return nil }
            let text = reasoning.segments.compactMap { segment -> String? in
                guard case .text(let text) = segment else { return nil }
                return text.content
            }
            return text.isEmpty ? nil : text.joined(separator: "\n")
        }
        return entries.isEmpty ? nil : entries.joined(separator: "\n\n")
    }

    private static func mapped(_ error: any Error) -> EstimatorError {
        if error is CancellationError { return .cancelled }
        if let error = error as? PrivateCloudComputeLanguageModel.Error {
            switch error {
            case .networkFailure: return .offline
            case .quotaLimitReached(let info): return .quotaReached(resetDate: info.resetDate)
            case .serviceUnavailable: return .serviceUnavailable
            @unknown default: return .failed(String(describing: error))
            }
        }
        if let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation: return .blocked
            case .refusal: return .refused
            case .contextSizeExceeded: return .tooLarge
            case .rateLimited(let info): return .rateLimited(resetDate: info.resetDate)
            case .timeout: return .timedOut
            default:
                print("[Estimator] Unhandled LanguageModelError: \(error)")
                return .failed(String(describing: error))
            }
        }
        let nsError = error as NSError
        print("[Estimator] Unhandled error: \(nsError.domain) \(nsError.code) \(nsError.userInfo)")
        if nsError.domain.hasPrefix("FoundationModels"), isNetworkFault(nsError) { return .connectionLost }
        return .failed("\(nsError.domain) \(nsError.code): \(nsError.localizedDescription)")
    }

    private static let connectionPOSIXCodes: Set<Int> = [
        Int(ECONNRESET), Int(ECONNABORTED), Int(ENETDOWN), Int(ENETUNREACH),
        Int(ENETRESET), Int(EHOSTUNREACH), Int(ETIMEDOUT), Int(ENOTCONN), Int(EPIPE),
    ]

    private static func isNetworkFault(_ error: NSError) -> Bool {
        var current: NSError? = error
        while let error = current {
            if error.domain == NSURLErrorDomain || error.domain == (kCFErrorDomainCFNetwork as String) { return true }
            if error.domain == NSPOSIXErrorDomain, connectionPOSIXCodes.contains(error.code) { return true }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
