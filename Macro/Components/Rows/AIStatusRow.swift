//
//  AIStatusRow.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-26.
//

import FoundationModels
import SwiftUI

// Leaves out quotaUsage on purpose: iOS 27.3.1 reports the limit as reached while requests still work.
struct AIStatusRow: View {
    var model: EstimatorModel = .cloud
    var estimator: NutritionEstimator = .shared

    private var unavailableReason: String? {
        guard case .unavailable(let reason) = estimator.availability(for: model) else { return nil }
        return reason
    }

    var hasStatus: Bool { unavailableReason != nil }

    var body: some View {
        if let unavailableReason {
            BaseRowLayout(
                icon: .customSymbol("exclamationmark.circle", tint: .secondary),
                title: unavailableReason
            ) {
                Spacer()
            }
        }
    }
}

struct AILimitOptionsButton: View {
    var body: some View {
        if let suggestion = NutritionEstimator.shared.lastQuotaRefusal?.limitIncreaseSuggestion {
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
