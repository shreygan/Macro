//
//  AIStatusRow.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/26/26.
//

import FoundationModels
import SwiftUI

struct AIStatusRow: View {
    var model: EstimatorModel = .cloud
    var estimator: NutritionEstimator = .shared

    private enum Status {
        case unavailable(String)
        case approaching
        case reached(Date?, PrivateCloudComputeLanguageModel.QuotaUsage.LimitIncreaseSuggestion?)
    }

    private var status: Status? {
        if case .unavailable(let reason) = estimator.availability(for: model) {
            return .unavailable(reason)
        }
        guard model == .cloud else { return nil }
        let quota = estimator.quotaUsage
        switch quota.status {
        case .limitReached:
            return .reached(quota.resetDate, quota.limitIncreaseSuggestion)
        case .belowLimit(let info):
            return info.isApproachingLimit ? .approaching : nil
        @unknown default:
            return nil
        }
    }

    var hasStatus: Bool { status != nil }

    var body: some View {
        switch status {
        case .unavailable(let reason):
            BaseRowLayout(
                icon: .customSymbol("exclamationmark.circle", tint: .secondary),
                title: reason
            ) {
                Spacer()
            }
        case .approaching:
            BaseRowLayout(
                icon: .customSymbol("exclamationmark.circle", tint: .orange),
                title: String(localized: "Nearing Daily AI Limit")
            ) {
                Spacer()
            }
        case .reached(let resetDate, let suggestion):
            TimelineView(.everyMinute) { _ in
                BaseRowLayout(
                    icon: .customSymbol("exclamationmark.circle", tint: .orange),
                    title: String(localized: "Daily AI Limit Reached"),
                    subtitle: resetDate.flatMap { $0 > .now ? Self.resetText($0) : nil }
                ) {
                    Spacer()
                    optionsButton(suggestion)
                }
            }
        case nil:
            EmptyView()
        }
    }

    static func resetText(_ date: Date) -> String {
        String(localized: "Resets \(date.formatted(.relative(presentation: .named)))")
    }

    @ViewBuilder
    private func optionsButton(
        _ suggestion: PrivateCloudComputeLanguageModel.QuotaUsage.LimitIncreaseSuggestion?
    ) -> some View {
        if let suggestion {
            Button {
                suggestion.show()
            } label: {
                Text("Options")
                    .font(.rowButton)
                    .padding(.horizontal, 14)
                    .frame(height: RowMetrics.controlHeight)
                    .background(Color.controlFill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

extension View {
    func appleIntelligenceOffAlert(isPresented: Binding<Bool>) -> some View {
        alert("Apple Intelligence Is Off", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("To use AI features, turn on Apple Intelligence in Settings.")
        }
    }
}
