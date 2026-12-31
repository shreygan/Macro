//
//  EstimateMacrosRow.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/10/26.
//

import SwiftUI

struct EstimateMacrosRow: View {
    var name: String
    var estimator: MacroEstimator
    var topPadding: CGFloat = 8
    var bottomPadding: CGFloat = 16
    var action: () -> Void

    @State private var showsAIOffAlert = false

    private enum DisplayState: Equatable {
        case idle
        case estimating
        case disabled(String)
    }

    private var displayState: DisplayState {
        if estimator.isEstimating { return .estimating }
        if case .unavailable(let reason) = NutritionEstimator.shared.availability(for: .cloud) {
            return .disabled(reason)
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled(String(localized: "Enter a Name"))
        }
        return .idle
    }

    var body: some View {
        let state = displayState
        Button(action: action) {
            rowLabel(state)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(state == .idle)
        .overlay(alignment: .trailing) {
            if state == .estimating {
                Button {
                    estimator.cancel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.buttonIcon)
                        .foregroundStyle(.secondary)
                        .frame(width: 15)
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .overlay {
            if case .disabled = state, NutritionEstimator.shared.isAppleIntelligenceOff {
                Button {
                    showsAIOffAlert = true
                } label: {
                    Color.clear.contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Apple Intelligence Is Off"))
                .appleIntelligenceOffAlert(isPresented: $showsAIOffAlert)
            }
        }
        .animation(.snappy, value: state)
        .padding(.horizontal, 20)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
    }

    private func rowLabel(_ state: DisplayState) -> some View {
        let title: String
        switch state {
        case .idle: title = String(localized: "Estimate Macros")
        case .estimating: title = String(localized: "Estimating Macros…")
        case .disabled(let reason): title = reason
        }
        let isDisabled = state != .idle && state != .estimating

        return ZStack {
            Text(title)
                .font(.rowButton)
                .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .center)

            HStack {
                ZStack {
                    if state == .estimating {
                        ProgressView()
                            .controlSize(.small)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    } else {
                        Image(systemName: "sparkles")
                            .font(.buttonIcon)
                            .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .frame(width: 15)
                Spacer()
            }
            .padding(.leading, 12)
        }
        .frame(height: 20)
        .padding(.vertical, 8)
        .background(Color.controlFill, in: Capsule())
        .contentShape(Capsule())
    }
}
