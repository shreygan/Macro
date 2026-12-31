//
//  EntryList.swift
//  Macro
//
//  Created by Shrey Gangwar on 5/31/26.
//

import SwiftData
import SwiftUI

struct EntryList<Item: Identifiable & Equatable, RowContent: View>: View {
    @Environment(\.modelContext) private var modelContext

    @Environment(SwipeFocusManager.self) private var screenFocusManager: SwipeFocusManager?
    @State private var ownFocusManager = SwipeFocusManager()

    private var focusManager: SwipeFocusManager {
        screenFocusManager ?? ownFocusManager
    }

    var title: String? = nil

    var items: [Item]
    var allowSwipeActions: Bool = true
    var showCard: Bool = true
    var isLazy: Bool = true

    @ViewBuilder var rowContent: (Item) -> RowContent

    var onDelete: ((Item) -> Void)? = nil
    var onEdit: ((Item) -> Void)? = nil
    var editTitle: LocalizedStringKey = "Edit"
    var onFavorite: ((Item) -> Void)? = nil
    var isFavorited: ((Item) -> Bool)? = nil
    var onHide: ((Item) -> Void)? = nil
    var isHidden: ((Item) -> Bool)? = nil
    var onRemove: ((Item) -> Void)? = nil
    var allowsLibraryActions: ((Item) -> Bool)? = nil

    var body: some View {
        let content = RowGroup(.divider, isLazy: isLazy) {
            ForEach(items) { item in
                if allowSwipeActions {
                    let libraryActions = allowsLibraryActions?(item) ?? true
                    let deleteAction: (() -> Void)? =
                        onDelete != nil && libraryActions ? { onDelete?(item) } : nil
                    let editAction: (() -> Void)? =
                        onEdit != nil && libraryActions ? { onEdit?(item) } : nil
                    let favoriteAction: (() -> Void)? =
                        onFavorite != nil && libraryActions ? { onFavorite?(item) } : nil
                    let hideAction: (() -> Void)? =
                        onHide != nil && libraryActions ? { onHide?(item) } : nil
                    let removeAction: (() -> Void)? =
                        onRemove != nil ? { onRemove?(item) } : nil

                    CustomSwipeRow(
                        content: { rowContent(item) },
                        onDelete: deleteAction,
                        onEdit: editAction,
                        editTitle: editTitle,
                        onFavorite: favoriteAction,
                        isFavorited: isFavorited?(item) ?? false,
                        onHide: hideAction,
                        isHidden: isHidden?(item) ?? false,
                        onRemove: removeAction
                    )
                    .transition(
                        .asymmetric(
                            insertion: .identity,
                            removal: .opacity.combined(
                                with: .scale(scale: 0.9)
                            )
                        )
                    )
                } else {
                    rowContent(item)
                }
            }
        }

        if showCard {
            Card(title) {
                content
            }
            .environment(focusManager)
            .animation(
                .spring(response: 0.4, dampingFraction: 0.8),
                value: items
            )
        } else {
            content
                .environment(focusManager)
                .animation(
                    .spring(response: 0.4, dampingFraction: 0.8),
                    value: items
                )
        }

    }
}

#Preview {
    struct EntryListPreviewWrapper: View {
        @State private var mockItems = [
            DraftFoodItem(
                name: "Double Chicken Bowl",
                source: "Chipotle",
                category: "Meals",
                foodGroup: "",
                servingSize: 1.0,
                servingUnit: "bowl",
                servingWeight: nil,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 1050,
                protein: 85.0,
                carbs: 80.0,
                fat: 42.0,
                fiber: 15.0,
                isCustomDefaultServing: false,
                customServingSize: nil,
                isFavorite: true
            ),
            DraftFoodItem(
                name: "Paneer Paratha",
                source: "Mom's Cooking",
                category: "Meals",
                foodGroup: "",
                servingSize: 1.0,
                servingUnit: "paratha",
                servingWeight: 150.0,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 350,
                protein: 12.0,
                carbs: 40.0,
                fat: 15.0,
                fiber: 4.0,
                isCustomDefaultServing: false,
                customServingSize: nil
            ),
            DraftFoodItem(
                name: "Protein Shake",
                source: "Optimum Nutrition",
                category: "Supplements",
                foodGroup: "",
                servingSize: 1.0,
                servingUnit: "scoop",
                servingWeight: 31.0,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 160,
                protein: 30.0,
                carbs: 4.0,
                fat: 2.0,
                fiber: 1.0,
                isCustomDefaultServing: false,
                customServingSize: nil
            ),
        ]

        var body: some View {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    EntryList(
                        title: "Testing",
                        items: mockItems,
                        allowSwipeActions: true,
                        rowContent: { item in
                            MealRow(
                                name: item.name,
                                source: item.source,
                                isCustomDefaultServing: false,
                                customServingSize: "",
                                servingSize: "1",
                                servingSizeUnit: "serving",
                                servingWeight: "",
                                servingWeightUnit: "",
                                servingUnits: [],
                                calorie: String(format: "%.0f", item.calories),
                                protein: String(format: "%.1f", item.protein),
                                carbs: String(format: "%.1f", item.carbs),
                                fat: String(format: "%.1f", item.fat),
                                fiber: String(format: "%.1f", item.fiber)
                            ) {
                                print("Tapped row for \(item.name)")
                            }
                        },
                        onDelete: { item in
                            withAnimation {
                                mockItems.removeAll(where: { $0.id == item.id })
                            }
                        },
                        onEdit: { item in
                            print("Triggered edit for \(item.name)")
                        },
                        onFavorite: { item in
                            if let index = mockItems.firstIndex(where: {
                                $0.id == item.id
                            }) {
                                mockItems[index].isFavorite.toggle()
                            }
                        }
                    )
                    .padding()
                }
            }
            .withGlobalSwipeDismissal()
        }
    }

    return EntryListPreviewWrapper()
}
