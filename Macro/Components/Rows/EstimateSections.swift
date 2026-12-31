//
//  EstimateSections.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/28/26.
//

import SwiftUI

struct EstimateDetails: View {
    let userDescription: String?
    var photoCount = 0
    var issue: String? = nil
    let assumptions: [String]
    var tip: String? = nil

    private var photoCountLabel: String {
        String(AttributedString(localized: "^[\(photoCount) photo](inflect: true)").characters)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if userDescription != nil || photoCount > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    if let userDescription {
                        inputLine(icon: "quote.opening", text: userDescription)
                    }
                    if photoCount > 0 {
                        inputLine(icon: "photo", text: photoCountLabel)
                    }
                }
            }

            if issue != nil || !assumptions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let issue {
                        EstimateLine {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.smallIcon)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Warning")
                        } content: {
                            Text(issue)
                                .font(.compactValue)
                        }
                    }

                    ForEach(assumptions.indices, id: \.self) { index in
                        EstimateLine {
                            Text("•")
                                .font(.bullet)
                                .foregroundStyle(Color.tertiaryText)
                                .accessibilityHidden(true)
                        } content: {
                            Text(assumptions[index])
                                .font(.compactValue)
                        }
                    }
                }
            }

            if let tip {
                inputLine(icon: "text.viewfinder", text: tip)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inputLine(icon: String, text: String) -> some View {
        EstimateLine {
            Image(systemName: icon)
                .font(.smallIcon)
                .foregroundStyle(Color.tertiaryText)
                .accessibilityHidden(true)
        } content: {
            Text(text)
                .font(.subtitle)
                .foregroundStyle(.secondary)
        }
    }
}

private struct EstimateLine<Leading: View, Content: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            leading
                .frame(width: 14)
            content
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScrollView {
        Card("AI Estimate") {
            EstimateDetails(
                userDescription: "Large iced oat latte from Starbucks",
                photoCount: 2,
                assumptions: ["Venti size, as \"large\" was described.", "Standard Oatly oat milk, no added syrup."]
            )
        } headerAccessory: {
            Text(EstimateTag.lowConfidence.title).tagStyle()
        }
        .padding([.top, .leading, .trailing])

        Card("AI Estimate") {
            EstimateDetails(
                userDescription: nil,
                photoCount: 2,
                issue: MacroSanityCheck.issue(
                    for: MacroSanityCheck.Values(calories: 300, protein: 30, carbs: 60, fat: 20),
                    wording: .estimate
                ),
                assumptions: ["14-inch pizza cut into 8 slices."]
            )
        }
        .padding([.top, .leading, .trailing])
    }
    .background(Color.background)
}
