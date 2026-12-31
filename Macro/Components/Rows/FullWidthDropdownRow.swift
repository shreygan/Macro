//
//  FullWidthDropdownRow.swift
//  Macro
//
//  Created by Shrey Gangwar on 5/8/26.
//

import SwiftUI

struct FullWidthDropdownRow: View {
    var placeholder: String
    var options: [String]

    @Binding var selection: String

    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {

            TextField(placeholder, text: $selection)
                .font(.rowValue)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focused($isTextFieldFocused)
                .autoFloatingToolbar(for: .default)

            Menu {
                Picker("Options", selection: $selection) {
                    ForEach(options, id: \.self) { option in
                        Text(option.isEmpty ? "-" : option).tag(option)
                    }
                }
                .pickerStyle(.inline)

                Divider()

                Button("Custom...") {
                    selection = ""

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        isTextFieldFocused = true
                    }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.chevron)
                    .foregroundColor(.tertiaryText)
                    .frame(width: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
        }
        .frame(minHeight: RowMetrics.controlHeight)
        .padding(.horizontal, 16)
        .padding(.vertical, RowMetrics.verticalPadding)
    }
}

#Preview {
    struct FullWidthDropdownPreview: View {
        @State private var foodSearch = ""
        @State private var mealType = ""

        var body: some View {
            ZStack {
                Color.background.ignoresSafeArea()

                Card("QUICK ADD") {

                    RowGroup(.divider) {
                        FullWidthInputRow(
                            placeholder: "Search for food...",
                            text: $foodSearch
                        )

                        FullWidthDropdownRow(
                            placeholder: "Select Meal Time...",
                            options: ["Breakfast", "Lunch", "Dinner", "Snack"],
                            selection: $mealType
                        )
                    }

                }
                .padding()
            }
        }
    }

    return FullWidthDropdownPreview()
}
