//
//  EstimateMacrosSheet.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/10/26.
//

import FoundationModels
import SwiftUI

struct EstimateMacrosSheet: View {
    @Environment(\.dismiss) private var dismiss

    let request: FoodEstimateRequest
    let servingText: String
    var estimator: MacroEstimator
    var onEstimate: (FoodEstimate, String) -> Void

    @State private var details: String
    @State private var contentHeight: CGFloat?
    @State private var chromeHeight: CGFloat = 0

    init(
        request: FoodEstimateRequest,
        servingText: String,
        estimator: MacroEstimator,
        onEstimate: @escaping (FoodEstimate, String) -> Void
    ) {
        self.request = request
        self.servingText = servingText
        self.estimator = estimator
        self.onEstimate = onEstimate
        _details = State(initialValue: request.details)
    }

    private var isEstimating: Bool { estimator.isEstimating }

    private var canEstimate: Bool {
        guard NutritionEstimator.shared.availability(for: .cloud).isAvailable else { return false }
        switch NutritionEstimator.shared.quotaUsage.status {
        case .limitReached: return false
        default: return true
        }
    }

    var body: some View {
        NavigationStack {
            content
                .withCustomKeyboardToolbar()
                .navigationTitle("Estimate Macros")
                .navigationSubtitle("Sent privately to Apple")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.primary)
                        }
                        .accessibilityLabel("Close")
                    }
                }
        }
        .presentationDetents([.medium])
        .fittedSheetHeight(contentHeight.map { $0 + chromeHeight })
    }

    private var content: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Card {
                        RowGroup(.divider) {
                            valueRow(String(localized: "Name"), request.name)
                            if let source = request.source, !source.isEmpty {
                                valueRow(String(localized: "Source"), source)
                            }
                            valueRow(String(localized: "Serving"), servingText)
                        }
                    }
                    .padding(.horizontal)

                    Card {
                        RowGroup(.divider) {
                            WrappedInputRow(
                                placeholder: "Details (Optional)",
                                text: $details,
                                isEditable: !isEstimating,
                                characterLimit: 500
                            )
                            if AIStatusRow().hasStatus {
                                AIStatusRow()
                            }
                            if let error = estimator.error {
                                BaseRowLayout(
                                    icon: .customSymbol("exclamationmark.circle", tint: .secondary),
                                    title: error.title,
                                    subtitle: error.message
                                ) {
                                    Spacer()
                                }
                                .transition(.opacity)
                            }
                        }

                        estimateButton
                    }
                    .padding([.top, .horizontal])
                }
                .padding(.bottom, 16)
                .animation(.snappy, value: estimator.error)
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    guard size.width >= 300 else { return }
                    contentHeight = size.height.rounded()
                }
            }
            .cancelsPressesOnScroll()
            .scrollBounceBehavior(.basedOnSize)
            .fittedSheetScrollBottom()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.top
            } action: { inset in
                chromeHeight = inset
            }
        }
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        BaseRowLayout(title: title, fitsRightContent: true) {
            Text(value)
                .font(.rowValue)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }

    private var estimateButton: some View {
        let isDisabled = !isEstimating && !canEstimate
        return Button {
            estimate()
        } label: {
            ZStack {
                Text(isEstimating ? String(localized: "Estimating…") : String(localized: "Estimate"))
                    .font(.rowButton)
                    .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .center)

                HStack {
                    ZStack {
                        if isEstimating {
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
        .buttonStyle(.plain)
        .allowsHitTesting(!isEstimating && !isDisabled)
        .overlay(alignment: .trailing) {
            if isEstimating {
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
        .animation(.snappy, value: isEstimating)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private func estimate() {
        UIApplication.shared.dismissKeyboard()
        var request = request
        request.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        estimator.estimate(request, onResult: onEstimate)
    }
}

private struct EstimateMacrosPresentation: ViewModifier {
    @Binding var isPresented: Bool
    var estimator: MacroEstimator
    var request: FoodEstimateRequest
    var servingText: String
    var onEstimate: (FoodEstimate, String) -> Void

    private var sentInputs: FoodEstimateRequest {
        var inputs = request
        inputs.details = ""
        return inputs
    }

    func body(content: Content) -> some View {
        content
            .sheet(
                isPresented: Binding(
                    get: { isPresented },
                    set: { shows in
                        isPresented = shows
                        // An error shown in the sheet would otherwise reappear as an alert once it closes.
                        if !shows, !estimator.isEstimating { estimator.error = nil }
                    }
                )
            ) {
                EstimateMacrosSheet(
                    request: request,
                    servingText: servingText,
                    estimator: estimator,
                    onEstimate: { estimate, details in
                        isPresented = false
                        onEstimate(estimate, details)
                    }
                )
            }
            .alert(
                estimator.error?.title ?? "",
                isPresented: Binding(
                    get: { estimator.error != nil && !isPresented },
                    set: { if !$0 { estimator.error = nil } }
                ),
                presenting: estimator.error
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                if let message = error.message {
                    Text(message)
                }
            }
            // A result for a name or serving that's since changed would describe a different food.
            .onChange(of: sentInputs) { estimator.cancel() }
    }
}

extension View {
    func estimateMacrosSheet(
        isPresented: Binding<Bool>,
        estimator: MacroEstimator,
        request: FoodEstimateRequest,
        servingText: String,
        onEstimate: @escaping (FoodEstimate, String) -> Void
    ) -> some View {
        modifier(
            EstimateMacrosPresentation(
                isPresented: isPresented,
                estimator: estimator,
                request: request,
                servingText: servingText,
                onEstimate: onEstimate
            )
        )
    }
}
