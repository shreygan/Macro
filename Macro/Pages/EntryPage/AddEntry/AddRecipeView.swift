//
//  AddRecipeView.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-05-17.
//

import SwiftData
import SwiftUI

struct AddRecipeView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.rootDismiss) var rootDismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.toastCenter) private var toastCenter
    @Environment(\.volumeUnit) private var volumeUnit

    var offersLogNow: Bool
    var isPushedView: Bool = false
    var isDuplicate: Bool
    var onCreate: ((FoodItem) -> Void)?

    @Query(sort: \EntrySource.displayOrder) var savedSources: [EntrySource]
    @Query(sort: \CategorySource.displayOrder) var savedCategories:
        [CategorySource]
    @Query(sort: \ServingSizeUnit.displayOrder) var servingUnits:
        [ServingSizeUnit]

    @State private var name: String = ""
    @State private var source: String = ""
    @State private var defaultLocation: EntryLocation?
    @State private var category: String = ""

    @State private var servingSize: String = "1"
    @State private var servingSizeUnit: String = "serving"

    @State private var servingWeight: String = ""
    @State private var servingWeightUnit: String = "g"

    @State private var isCustomDefaultServing: Bool = false
    @State private var customServingSize: String = "1"

    @State private var draftIngredients: [DraftRecipeIngredient] = []
    @State private var showIngredientSelectionSheet = false

    @State private var stickyNote: String = ""
    @State private var isAIEstimated = false
    @State private var showsAIToggle = false
    @State private var aiDescription: String?
    @State private var aiAssumptions: [String] = []

    @State private var focusManager = SwipeFocusManager()

    @State private var draftID: UUID
    private let isResumedDraft: Bool
    @State private var didFinishAdding = false
    @State private var initialDraftState: AddRecipeDraftState?
    @State private var savePrompt: SavePromptStep?
    @State private var hasStartFromItems = false
    @State private var showsStartFrom = false
    @State private var filledDetails: AddRecipeDraftState
    @State private var copiedItem: AddRecipeDraftState?
    @State private var selectsNameAfterPick = false
    @State private var nameSelectRequest = 0
    @State private var filledFromID: UUID?
    @State private var pendingSuggestion: NameSuggestions.Match?
    @State private var nameCursorRequest = 0
    @State private var filledName: String?
    @State private var isNameFocused = false
    @State private var confirmsClear = false
    @State private var dismissedSuggestionName: String?
    @State private var nameMatches: [NameSuggestions.Match] = []

    init(
        offersLogNow: Bool = false,
        isPushedView: Bool = false,
        draft: EntryDraft? = nil,
        prefill: AddRecipePrefill? = nil,
        duplicateOf: UUID? = nil,
        onCreate: ((FoodItem) -> Void)? = nil
    ) {
        self.offersLogNow = offersLogNow
        self.isPushedView = isPushedView
        self.isDuplicate = duplicateOf != nil
        _filledFromID = State(initialValue: duplicateOf)
        _filledName = State(initialValue: duplicateOf != nil ? prefill?.state.name : nil)
        _dismissedSuggestionName = State(initialValue: duplicateOf != nil ? prefill?.state.name : nil)
        self.onCreate = onCreate

        _draftID = State(initialValue: draft?.id ?? UUID())
        self.isResumedDraft = draft != nil
        var filled = Self.details(of: prefill)
        if duplicateOf == nil { filled.source = "" }
        _filledDetails = State(initialValue: filled)
        _copiedItem = State(initialValue: duplicateOf != nil ? prefill.map(Self.fullState) : nil)

        if let prefill {
            let state = prefill.state
            _name = State(initialValue: state.name)
            _source = State(initialValue: state.source)
            _defaultLocation = State(initialValue: state.defaultLocation)
            _category = State(initialValue: state.category)
            _servingSize = State(initialValue: state.servingSize)
            _servingSizeUnit = State(initialValue: state.servingSizeUnit)
            _servingWeight = State(initialValue: state.servingWeight)
            _servingWeightUnit = State(initialValue: state.servingWeightUnit)
            _isCustomDefaultServing = State(
                initialValue: state.isCustomDefaultServing
            )
            _customServingSize = State(initialValue: state.customServingSize)
            _stickyNote = State(initialValue: state.stickyNote)
            _draftIngredients = State(initialValue: prefill.ingredients)
            _isAIEstimated = State(initialValue: prefill.isAIEstimated)
            _showsAIToggle = State(initialValue: prefill.isAIEstimated)
            _aiDescription = State(initialValue: prefill.aiDescription)
            _aiAssumptions = State(initialValue: prefill.aiAssumptions)
        } else if let draft, let state = draft.decodeState(AddRecipeDraftState.self) {
            _name = State(initialValue: state.name)
            _source = State(initialValue: state.source)
            _defaultLocation = State(initialValue: state.defaultLocation)
            _category = State(initialValue: state.category)
            _servingSize = State(initialValue: state.servingSize)
            _servingSizeUnit = State(initialValue: state.servingSizeUnit)
            _servingWeight = State(initialValue: state.servingWeight)
            _servingWeightUnit = State(initialValue: state.servingWeightUnit)
            _isCustomDefaultServing = State(
                initialValue: state.isCustomDefaultServing
            )
            _customServingSize = State(initialValue: state.customServingSize)
            _stickyNote = State(initialValue: state.stickyNote)
            _isAIEstimated = State(initialValue: state.isAIEstimated == true)
            _showsAIToggle = State(initialValue: state.isAIEstimated == true)
            _aiDescription = State(initialValue: state.aiDescription)
            _aiAssumptions = State(initialValue: state.aiAssumptions ?? [])

            let items = DraftStore.foodItems(
                for: state.ingredients,
                in: draft.modelContext
            )
            _draftIngredients = State(
                initialValue: state.ingredients.map { snapshot in
                    DraftRecipeIngredient(
                        snapshot: snapshot,
                        item: snapshot.foodItemID.flatMap { items[$0] }
                    )
                }
            )
        }
    }

    private var isDraftEnabled: Bool {
        onCreate == nil
    }

    private static func details(of state: AddRecipeDraftState) -> AddRecipeDraftState {
        var details = state
        details.name = ""
        details.stickyNote = ""
        return details
    }

    private static func fullState(of prefill: AddRecipePrefill) -> AddRecipeDraftState {
        var state = prefill.state
        state.ingredients = prefill.ingredients.map { DraftIngredientSnapshot($0) }
        return state.withAIDetails(
            isEstimated: prefill.isAIEstimated,
            description: prefill.aiDescription,
            assumptions: prefill.aiAssumptions
        )
    }

    private static func details(of prefill: AddRecipePrefill?) -> AddRecipeDraftState {
        guard let prefill else { return details(of: .empty) }
        return details(of: fullState(of: prefill))
    }

    private var canClearForm: Bool {
        draftState != .empty
    }

    private func clearForm() {
        let empty = AddRecipeDraftState.empty
        name = empty.name
        source = empty.source
        defaultLocation = nil
        category = empty.category
        servingSize = empty.servingSize
        servingSizeUnit = empty.servingSizeUnit
        servingWeight = empty.servingWeight
        servingWeightUnit = empty.servingWeightUnit
        isCustomDefaultServing = empty.isCustomDefaultServing
        customServingSize = empty.customServingSize
        draftIngredients = []
        stickyNote = empty.stickyNote
        isAIEstimated = false
        showsAIToggle = false
        aiDescription = nil
        aiAssumptions = []
        filledDetails = Self.details(of: empty)
        copiedItem = nil
        filledFromID = nil
        filledName = nil
        dismissedSuggestionName = nil
    }

    private func selectNameAfterPick() {
        guard selectsNameAfterPick else { return }
        selectsNameAfterPick = false
        nameSelectRequest += 1
    }

    private var hasTypedDetails: Bool {
        Self.details(of: draftState).fillingBlanks(from: filledDetails) != filledDetails
    }

    private func refreshNameMatches() {
        guard NameSuggestions.hasEnoughText(name) else {
            if !nameMatches.isEmpty { nameMatches = [] }
            return
        }
        let foods = (try? modelContext.fetch(FoodItem.descriptor(for: .recipe))) ?? []
        nameMatches = NameSuggestions.suggestions(for: name, type: .recipe, in: foods, excluding: filledFromID)
    }

    private var panelMatches: [NameSuggestions.Match] {
        guard isNameFocused, name != dismissedSuggestionName else { return [] }
        return nameMatches
    }

    private func applySuggestion(_ match: NameSuggestions.Match) {
        if hasTypedDetails {
            pendingSuggestion = match
        } else {
            fillFromSuggestion(match)
        }
    }

    private var keepsName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name != filledName
    }

    private var typedSource: String? {
        let isTyped = !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && source != filledDetails.source
        return isTyped ? source : nil
    }

    private func fillFromSuggestion(_ match: NameSuggestions.Match) {
        startFrom(match.food)
        selectsNameAfterPick = false
        if match.fillsName {
            name = match.food.name
            filledName = match.food.name
            nameCursorRequest += 1
        }
        dismissedSuggestionName = name
    }

    private func startFrom(_ recipe: FoodItem) {
        let prefill = recipe.duplicateRecipePrefill
        let state = prefill.state
        if !keepsName {
            name = state.name
            filledName = state.name
            selectsNameAfterPick = true
        }
        source = state.source
        defaultLocation = state.defaultLocation
        category = state.category
        servingSize = state.servingSize
        servingSizeUnit = state.servingSizeUnit
        servingWeight = state.servingWeight
        servingWeightUnit = state.servingWeightUnit
        isCustomDefaultServing = state.isCustomDefaultServing
        customServingSize = state.customServingSize
        draftIngredients = prefill.ingredients
        isAIEstimated = recipe.isAIEstimated
        showsAIToggle = recipe.isAIEstimated
        aiDescription = prefill.aiDescription
        aiAssumptions = prefill.aiAssumptions
        filledDetails = Self.details(of: prefill)
        copiedItem = Self.fullState(of: prefill)
        filledFromID = recipe.id
        dismissedSuggestionName = name
    }

    private var draftState: AddRecipeDraftState {
        AddRecipeDraftState(
            name: name,
            source: source,
            category: category,
            servingSize: servingSize,
            servingSizeUnit: servingSizeUnit,
            servingWeight: servingWeight,
            servingWeightUnit: servingWeightUnit,
            isCustomDefaultServing: isCustomDefaultServing,
            customServingSize: customServingSize,
            ingredients: draftIngredients.map { DraftIngredientSnapshot($0) },
            stickyNote: stickyNote,
            defaultLocation: defaultLocation
        )
        .withAIDetails(isEstimated: isAIEstimated, description: aiDescription, assumptions: aiAssumptions)
    }

    @discardableResult
    private func saveDraft() -> Bool {
        guard !isResumedDraft || DraftStore.exists(id: draftID, in: modelContext) else { return false }
        let state = draftState
        guard state != .empty else {
            DraftStore.delete(id: draftID, in: modelContext)
            return false
        }

        do {
            try DraftStore.upsert(
                id: draftID,
                kind: .addRecipe,
                type: .recipe,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                state: state,
                in: modelContext
            )
            return true
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Save Draft")))
            return false
        }
    }

    private func handleClose() {
        guard isDraftEnabled && !didFinishAdding else { return }
        didFinishAdding = true

        if isResumedDraft {
            saveDraft()
        } else {
            saveDraftOnClose()
        }
    }

    private func saveDraftOnClose() {
        guard let initialDraftState, draftState != initialDraftState, saveDraft() else {
            DraftStore.delete(id: draftID, in: modelContext)
            return
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        toastCenter?.show(
            .draftSaved(
                id: draftID,
                name: trimmedName.isEmpty ? String(localized: "New Recipe") : trimmedName,
                in: modelContext,
                presenter: toastCenter
            )
        )
    }

    var totalCalories: Double {
        draftIngredients.reduce(0) { $0 + $1.activeCalories }
    }
    var totalProtein: Double {
        draftIngredients.reduce(0) { $0 + $1.activeProtein }
    }
    var totalCarbs: Double {
        draftIngredients.reduce(0) { $0 + $1.activeCarbs }
    }
    var totalFat: Double { draftIngredients.reduce(0) { $0 + $1.activeFat } }
    var totalFiber: Double {
        draftIngredients.reduce(0) { $0 + $1.activeFiber }
    }

    var displayCalories: Double { totalCalories * recipeMacroMultiplier }
    var displayProtein: Double { totalProtein * recipeMacroMultiplier }
    var displayCarbs: Double { totalCarbs * recipeMacroMultiplier }
    var displayFat: Double { totalFat * recipeMacroMultiplier }
    var displayFiber: Double { totalFiber * recipeMacroMultiplier }

    var displayWeight: Double {
        return totalRecipeWeight * recipeMacroMultiplier
    }

    var defaultPortionSize: Double {
        guard isCustomDefaultServing,
            let custom = Double(customServingSize),
            custom > 0
        else { return 1.0 }
        return custom
    }

    var recipeMacroMultiplier: Double {
        return defaultPortionSize / (Double(servingSize) ?? 1.0)
    }

    var allIngredientsHaveWeight: Bool {
        !draftIngredients.isEmpty
            && draftIngredients.allSatisfy { $0.activeWeight != nil }
    }

    var availableWeightUnits: [String] {
        let units = Set(
            draftIngredients.compactMap {
                $0.baseServingWeightUnit.isEmpty
                    ? nil : $0.baseServingWeightUnit
            }
        )
        return units.isEmpty ? ["g", "ml"] : units.sorted()
    }

    var totalRecipeWeight: Double {
        if let manualWeight = Double(servingWeight) {
            return manualWeight
        }
        return calculatedTotalWeight
    }

    var calculatedTotalWeight: Double {
        draftIngredients.compactMap { $0.activeWeight }.reduce(0, +)
    }

    var shouldShowIngredientIcons: Bool {
        draftIngredients.contains { $0.displayType != .ingredient }
    }

    var isRecipeValid: Bool {
        let isNameValid = !name.trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        let hasIngredients = !draftIngredients.isEmpty
        let hasServingSize =
            (Double(servingSize.replacingOccurrences(of: ",", with: ".")) ?? 0)
            > 0

        return isNameValid && hasIngredients && hasServingSize
    }

    private func attemptAdd() {
        let issue = MacroSanityCheck.issue(
            for: MacroSanityCheck.Values(
                calories: displayCalories,
                protein: displayProtein,
                carbs: displayCarbs,
                fat: displayFat
            ),
            scope: .sizeOnly
        )
        if let issue {
            savePrompt = .macroCheck(issue, confirmTitle: "Save Anyway", onConfirm: addRecipe)
        } else {
            addRecipe()
        }
    }

    private func addRecipe() {
        guard isRecipeValid else {
            print(
                "Validation Error: Name and at least one ingredient are required."
            )
            return
        }

        // SOURCE
        var resolvedSource: EntrySource? = nil
        let trimmedSource = source.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !trimmedSource.isEmpty && trimmedSource != "-" {
            if let existing = savedSources.first(where: {
                $0.source == trimmedSource
            }) {
                resolvedSource = existing
            } else {
                let nextOrder =
                    (savedSources.map { $0.displayOrder }.max() ?? 0) + 1
                let newSource = EntrySource(
                    source: trimmedSource,
                    displayOrder: nextOrder
                )
                modelContext.insert(newSource)
                resolvedSource = newSource
            }
        }

        // CATEGORY
        var resolvedCategory: CategorySource? = nil
        let trimmedCategory = category.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !trimmedCategory.isEmpty && trimmedCategory != "-" {
            if let existing = savedCategories.first(where: {
                $0.category == trimmedCategory
            }) {
                resolvedCategory = existing
            } else {
                let nextOrder =
                    (savedCategories.map { $0.displayOrder }.max() ?? 0) + 1
                let newCategory = CategorySource(
                    category: trimmedCategory,
                    displayOrder: nextOrder
                )
                modelContext.insert(newCategory)
                resolvedCategory = newCategory
            }
        }

        // SERVING UNIT
        var resolvedUnit: ServingSizeUnit? = nil
        let trimmedUnit = servingSizeUnit.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !trimmedUnit.isEmpty {
            if let existing = servingUnits.first(where: {
                $0.unit == trimmedUnit
            }) {
                resolvedUnit = existing
            } else {
                let nextOrder =
                    (servingUnits.map { $0.displayOrder }.max() ?? 0) + 1
                let newUnit = ServingSizeUnit(
                    unit: trimmedUnit,
                    displayOrder: nextOrder
                )
                modelContext.insert(newUnit)
                resolvedUnit = newUnit
            }
        }

        func parseDouble(_ string: String) -> Double {
            let normalized = string.replacingOccurrences(of: ",", with: ".")
            return Double(normalized) ?? 0.0
        }

        func parseOptionalDouble(_ string: String) -> Double? {
            let normalized = string.replacingOccurrences(of: ",", with: ".")
            return string.isEmpty ? nil : Double(normalized)
        }

        let finalWeight =
            parseOptionalDouble(servingWeight)
            ?? (calculatedTotalWeight > 0 ? calculatedTotalWeight : nil)

        let trimmedNote = stickyNote.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let resolvedStickyNote =
            trimmedNote.isEmpty ? nil : Note(text: trimmedNote)

        let newRecipe = FoodItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            type: .recipe,
            source: resolvedSource,
            category: resolvedCategory,
            foodGroup: nil,
            servingSize: parseDouble(servingSize),
            servingUnit: resolvedUnit,
            servingWeight: finalWeight,
            servingWeightUnit: servingWeightUnit,
            isAIEstimated: isAIEstimated,
            calories: totalCalories,
            protein: totalProtein,
            carbs: totalCarbs,
            fat: totalFat,
            fiber: totalFiber,
            isCustomDefaultServing: isCustomDefaultServing,
            customServingSize: parseOptionalDouble(customServingSize),
            defaultLocation: defaultLocation,
            stickyNote: resolvedStickyNote
        )
        newRecipe.setAIDetails(description: aiDescription, assumptions: aiAssumptions)

        modelContext.insert(newRecipe)

        for (index, draft) in draftIngredients.enumerated() {
            let newIngredient = draft.makeRecipeIngredient(
                quantity: parseDouble(draft.quantity),
                displayOrder: index,
                parentRecipe: newRecipe
            )

            modelContext.insert(newIngredient)

            newRecipe.recipeIngredients?.append(newIngredient)
        }

        DraftStore.delete(id: draftID, in: modelContext, save: false)

        do {
            try modelContext.save()
            didFinishAdding = true

            if offersLogNow, let toastCenter {
                toastCenter.show(
                    .foodSaved(newRecipe, in: modelContext, presenter: toastCenter)
                )
            }
            onCreate?(newRecipe)
            if let rootDismiss, offersLogNow {
                rootDismiss()
            } else {
                dismiss()
            }
        } catch {
            toastCenter?.show(
                .failure(String(localized: "Couldn't Save Recipe"), message: newRecipe.name)
            )
            modelContext.rollback()
            savePrompt = nil
        }
    }

    private var form: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Text(
                        "recipe_description"
                    )
                    .font(.subtitle)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                    .multilineTextAlignment(.center)

                    Card {
                        RowGroup(.divider) {
                            FullWidthInputRow(
                                placeholder: "Name",
                                text: $name,
                                focusOnAppear: isDuplicate,
                                selectRequest: nameSelectRequest,
                                cursorToEndRequest: nameCursorRequest,
                                onFocusChange: { isNameFocused = $0 }
                            )
                            .nameSuggestionAnchor()
                            FullWidthDropdownRow(
                                placeholder: "Source",
                                options: [""]
                                    + savedSources.visibleNames(keeping: source).filter
                                {
                                    let trimmed = $0.trimmingCharacters(
                                        in: .whitespacesAndNewlines
                                    )
                                    return !trimmed.isEmpty
                                        && trimmed != "-"
                                },
                                selection: $source
                            )

                            DefaultLocationRow(
                                location: $defaultLocation,
                                sourceName: source
                            )

                            FullWidthDropdownRow(
                                placeholder: "Category",
                                options: [""]
                                    + savedCategories.visibleNames(keeping: category)
                                    .filter {
                                        let trimmed = $0.trimmingCharacters(
                                            in: .whitespacesAndNewlines
                                        )
                                        return !trimmed.isEmpty
                                            && trimmed != "-"
                                    },
                                selection: $category
                            )

                        }
                    }
                    .padding([.leading, .trailing])

                    Card {
                        WrappedInputRow(
                            placeholder: "Pinned Note",
                            text: $stickyNote,
                            isEditable: true,
                            characterLimit: 2000
                        )
                    }
                    .padding([.top, .leading, .trailing])

                    Card {
                        RowGroup(.divider) {
                            BaseRowLayout(title: "Recipe Makes") {
                                InputPill(
                                    text: $servingSize,
                                    keyboardType: .decimalPad
                                )
                                DropdownPill(
                                    options: servingUnits.map { $0.unit },
                                    selection: $servingSizeUnit
                                )
                            }

                            BaseRowLayout(title: "Total Weight") {
                                AmountUnitPills(
                                    amount: $servingWeight,
                                    unit: $servingWeightUnit,
                                    options: availableWeightUnits,
                                    placeholder: allIngredientsHaveWeight
                                        ? calculatedTotalWeight : nil
                                )
                            }
                        }
                    }
                    .padding([.top, .leading, .trailing])

                    Card("Ingredients") {
                        ReorderableRows(items: $draftIngredients) { $draft in

                            CustomSwipeRow {
                                MealRow(
                                    name: draft.name,
                                    source: draft.displaySource,
                                    isCustomDefaultServing: draft
                                        .isCustomDefaultServing,
                                    customServingSize:
                                        EntryHelper.format(
                                            draft.activeMultiplier
                                                * draft.baseServingSize
                                        ),
                                    servingSize: EntryHelper.format(
                                        draft.activeMultiplier
                                            * draft.baseServingSize
                                    ),
                                    servingSizeUnit: draft
                                        .servingUnitName,
                                    servingWeight: EntryHelper.format(
                                        draft.activeWeight
                                    ),
                                    servingWeightUnit: draft
                                        .baseServingWeightUnit,
                                    servingUnits: servingUnits,
                                    calorie: EntryHelper.format(
                                        draft.activeCalories
                                    ),
                                    protein: EntryHelper.format(
                                        draft.activeProtein
                                    ),
                                    carbs: EntryHelper.format(
                                        draft.activeCarbs
                                    ),
                                    fat: EntryHelper.format(
                                        draft.activeFat
                                    ),
                                    fiber: EntryHelper.format(
                                        draft.activeFiber
                                    ),
                                    icon: shouldShowIngredientIcons
                                        ? draft.displayType.appSymbol
                                        : nil
                                ) {
                                    HStack(spacing: 8) {
                                        InputPill(
                                            text: $draft.displayedQuantity(in: volumeUnit),
                                            keyboardType: .decimalPad
                                        )

                                        DropdownPill(
                                            options: draft.unitOptions(in: volumeUnit),
                                            displayCustomOption: false,
                                            selection: $draft.displayedUnit(in: volumeUnit)
                                        )
                                    }
                                }
                                .drink(draft.drinkRowInfo)
                            } onDelete: {
                                if let index =
                                    draftIngredients.firstIndex(where: {
                                        $0.id == draft.id
                                    })
                                {
                                    withAnimation(.snappy) {
                                        _ = draftIngredients.remove(
                                            at: index
                                        )
                                    }
                                }
                            }
                        }

                        ButtonRow(
                            icon: .customSymbol("plus.circle.fill"),
                            title: "Add Ingredient"
                        ) {
                            showIngredientSelectionSheet = true
                        }
                    }
                    .padding([.top, .leading, .trailing])

                    Card {
                        RowGroup(.divider) {
                            if showsAIToggle {
                                ToggleRow(
                                    title: "AI Estimated Macros",
                                    isOn: $isAIEstimated
                                )
                            }

                            ToggleRow(
                                title: "Set Custom Default Serving",
                                isOn: $isCustomDefaultServing
                            )

                            if isCustomDefaultServing {
                                BaseRowLayout(
                                    title: "Serving Size",
                                    titleExtension: "(\(servingSizeUnit))"
                                ) {
                                    InputPill(
                                        text: $customServingSize,
                                        keyboardType: .decimalPad
                                    )
                                }
                            }
                        }
                    }
                    .padding([.top, .leading, .trailing])

                    Spacer()
                }
                .nameSuggestionPanel(panelMatches, onSelect: applySuggestion)
            }
            .withCustomKeyboardToolbar()
            .navigationTitle("Add New Recipe")
            .toolbarTitleMenu {
                StartFromMenuItem(
                    type: .recipe,
                    hasItems: hasStartFromItems
                ) {
                    UIApplication.shared.dismissKeyboard()
                    showsStartFrom = true
                }
                ClearFormMenuItem(isEnabled: canClearForm) { confirmsClear = true }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isPushedView {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.primary)
                        }
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        attemptAdd()
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(.primary)
                    }
                    .disabled(!isRecipeValid || draftState == copiedItem)
                    .tint(Color.accentColor)
                    .buttonStyle(.glassProminent)
                    .savePromptPopover(
                        $savePrompt,
                        dismissesScreen: (offersLogNow && rootDismiss != nil) || !isPushedView
                    )
                }
            }
            .safeAreaBar(edge: .top) {
                Card {
                    MealRow(
                        name: name.isEmpty
                            ? "New Recipe"
                            : name,
                        source: source,
                        isCustomDefaultServing: isCustomDefaultServing,
                        customServingSize: customServingSize,
                        servingSize: "1",
                        servingSizeUnit: servingSizeUnit,
                        servingWeight: allIngredientsHaveWeight
                            ? String(
                                format: "%g",
                                totalRecipeWeight
                                    / (Double(servingSize) ?? 1.0)
                            ) : "",
                        servingWeightUnit: servingWeightUnit,
                        servingUnits: servingUnits,
                        calorie: EntryHelper.format(displayCalories),
                        protein: EntryHelper.format(displayProtein),
                        carbs: EntryHelper.format(displayCarbs),
                        fat: EntryHelper.format(displayFat),
                        fiber: EntryHelper.format(displayFiber)
                    )
                    .nameLineLimit(3)
                }
                .padding([.leading, .trailing])
                .padding(.bottom, 24)
            }

        }
        .environment(focusManager)
        .clearFormAlert(isPresented: $confirmsClear, onClear: clearForm)
        .alert(
            "Replace Details?",
            isPresented: Binding(
                get: { pendingSuggestion != nil },
                set: { if !$0 { pendingSuggestion = nil } }
            ),
            presenting: pendingSuggestion
        ) { match in
            Button("Replace", role: .destructive) { fillFromSuggestion(match) }
            Button("Cancel", role: .cancel) {}
        } message: { match in
            ReplaceDetailsMessage.text(
                from: match.food,
                keepsName: keepsName && !match.fillsName,
                replacesSource: ReplaceDetailsMessage.replaces(typedSource, with: match.food)
            )
        }
        .sheet(isPresented: $showIngredientSelectionSheet) {
            IngredientSelectionView(
                inRecipeIDs: Set(draftIngredients.compactMap(\.item?.id))
            ) { selectedItems in
                draftIngredients.append(
                    contentsOf: selectedItems.map {
                        DraftRecipeIngredient(item: $0)
                    }
                )
            }
        }
        .sheet(isPresented: $showsStartFrom, onDismiss: selectNameAfterPick) {
            StartFromPickerView(
                type: .recipe,
                name: name,
                confirmsReplace: hasTypedDetails,
                keepsName: keepsName,
                typedSource: typedSource,
                onSelect: startFrom
            )
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background && isDraftEnabled && !didFinishAdding {
                saveDraft()
            }
        }
        .onChange(of: name, initial: true) { refreshNameMatches() }
        .onChange(of: filledFromID) { refreshNameMatches() }
        .onAppear {
            hasStartFromItems = ((try? modelContext.fetchCount(FoodItem.descriptor(for: .recipe))) ?? 0) > 0
            if initialDraftState == nil {
                initialDraftState = draftState
            }
        }
        .onLeave { handleClose() }
        .onDisappear { handleClose() }
        .onDraftDeleted(id: draftID, isEnabled: isResumedDraft) {
            guard !didFinishAdding else { return }
            didFinishAdding = true
            dismiss()
        }
    }

    var body: some View {
        if isPushedView {
            form
        } else {
            NavigationStack {
                form
            }
        }
    }
}

#Preview {
    AddRecipeView()
}
