//
//  QuickLogView.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-26.
//

import PhotosUI
import SwiftData
import SwiftUI

enum QuickLogSaveOption: String, CaseIterable, Identifiable {
    case logOnly = "Log Only"
    case addToLibrary = "Log & Add to Library"
    var id: Self { self }
}

struct QuickLogEstimate {
    var estimate: MealEstimate
    var description = ""
    var source: String? = nil
    var photos: [LoggedPhoto] = []
    var capturedAt: Date? = nil
    var location: EntryLocation? = nil
    var savedState: LogEntryDraftState? = nil
    var note = ""
    var isDrink = false
}

private struct QuickLogVersion: Equatable {
    var name: String
    var source: String
    var quantity: String
    var unit: String
    var macros: DraftMacroValues
}

private struct LibraryHandoff: Identifiable, Hashable {
    let id = UUID()
    let food: FoodItem
    let prefill: LogPortionPrefill
    var subtitle: String? = nil

    static func == (lhs: LibraryHandoff, rhs: LibraryHandoff) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct QuickLogView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.rootDismiss) var rootDismiss
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.toastCenter) private var toastCenter
    @Environment(\.volumeUnit) private var volumeUnit

    @Query(sort: \EntrySource.displayOrder) var sourceOptions: [EntrySource]
    @Query(sort: \CategorySource.displayOrder) var categoryOptions: [CategorySource]
    @Query(sort: \ServingSizeUnit.displayOrder) var portionUnitOptions: [ServingSizeUnit]

    var isPushedView: Bool = false

    @State private var name: String
    @State private var sourceSelection: String
    @State private var categorySelection: String

    @State private var date: Date
    @State private var time: Date
    @State private var locationSelection: LocationSelection

    @State private var portionQuantity: String
    @State private var portionUnit: String

    @State private var calorie: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var fiber: String
    @State private var caffeine: String
    @State private var abv: String
    @State private var isDrink: Bool
    @State private var scaleBase: DraftScaleBase?

    @State private var newNote: String
    @State private var isAIEstimated: Bool
    @State private var estimateSummary: EstimateSummary?
    @State private var shownEstimateIssue: String?
    @State private var items: [LogRecipeIngredient]
    @State private var manualOverride: Bool
    @State private var focusManager = SwipeFocusManager()
    @State private var showsItemPicker = false
    @State private var libraryCandidates: [LibraryCandidate] = []
    @State private var libraryFoods: [UUID: FoodItem] = [:]
    @State private var logCandidates: [LibraryCandidate] = []
    @State private var candidateLogs: [UUID: LoggedEntry] = [:]
    @State private var estimateLogCandidates: [LibraryCandidate] = []
    @State private var hasLoadedCandidates = false
    @State private var earlierLogUnit: String?
    @State private var librarySuggestions: [LibrarySuggestion] = []
    @State private var allLibrarySuggestions: [LibrarySuggestion] = []
    @State private var dismissedLibraryMatches: Set<String>
    @State private var libraryHandoff: LibraryHandoff?
    @State private var editingItem: LogRecipeIngredient?
    @State private var mealMatch: LibraryMealMatch?
    @State private var viewedLog: LoggedEntry?
    private let estimate: MealEstimate?
    private let aiVersion: QuickLogVersion?
    private let showsAIToggle: Bool
    private let estimatedSinglePortion: EstimatedPortion?
    private let isItemsLog: Bool
    private let appliesLibraryMatches: Bool
    private let pendingItemIDs: [UUID?]
    private let pendingSeedKeys: [String?]

    @State private var selectedPhotos: [LoggedPhoto]
    @State private var isLoadingPhotos = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pendingCameraCapture: CameraCapture?
    @State private var isPhotoCoverShown = false

    @State private var saveOption: QuickLogSaveOption
    @State private var sourceLogID: UUID?
    @State private var linksEarlierLogs: Bool
    @State private var earlierLogs: [LoggedEntry] = []
    @State private var lastMatchOptions: String?

    @State private var draftID: UUID
    private let isResumedDraft: Bool
    private let parentDraftID: UUID?
    private let onLogged: (() -> Void)?
    private let onSave: ((LogEntryDraftState, [LoggedPhoto], LeaveKind?, Bool) -> Void)?
    private let previousMacros: MacroSanityCheck.Values?
    private let initialUnit: String
    @State private var didFinishLogging = false
    @State private var savePrompt: SavePromptStep?

    @State private var initialDraftState: LogEntryDraftState?
    @State private var initialPhotoData: [Data] = []
    @State private var initialLocation: LocationSelection?

    init(
        previousEntry: LoggedEntry? = nil,
        estimate: QuickLogEstimate? = nil,
        draft: EntryDraft? = nil,
        parentDraftID: UUID? = nil,
        isPushedView: Bool = false,
        onLogged: (() -> Void)? = nil,
        onSave: ((LogEntryDraftState, [LoggedPhoto], LeaveKind?, Bool) -> Void)? = nil
    ) {
        self.isPushedView = isPushedView
        self.parentDraftID = parentDraftID
        self.onLogged = onLogged
        self.onSave = onSave

        let now = Date()
        let macros = DraftMacroValues(
            calories: previousEntry.map { EntryHelper.format($0.calories) } ?? "",
            protein: previousEntry.map { EntryHelper.format($0.protein) } ?? "",
            carbs: previousEntry.map { EntryHelper.format($0.carbs) } ?? "",
            fat: previousEntry.map { EntryHelper.format($0.fat) } ?? "",
            fiber: previousEntry.map { EntryHelper.format($0.fiber) } ?? ""
        )
        let quantity =
            previousEntry.map { EntryHelper.format($0.loggedQuantity > 0 ? $0.loggedQuantity : 1) } ?? "1"
        let unit = previousEntry.map { $0.loggedUnit.isEmpty ? "serving" : $0.loggedUnit } ?? "serving"

        var state = LogEntryDraftState(
            name: previousEntry?.name ?? "",
            sourceSelection: previousEntry?.source?.source ?? "",
            categorySelection: previousEntry?.category?.category ?? "",
            foodGroupSelection: "",
            date: now,
            time: now,
            location: nil,
            portionQuantity: quantity,
            portionUnitSelection: unit,
            macros: macros,
            dynamicMacros: macros,
            manualOverrideToggle: false,
            notes: DraftNoteState(stickyNote: "", newNote: ""),
            saveOptionRawValue: QuickLogSaveOption.logOnly.rawValue,
            isAIEstimated: previousEntry?.isAIEstimated,
            sourceLogID: previousEntry.flatMap { EntryActions.canQuickLogAgain($0) ? $0.id : nil },
            scaleBase: previousEntry.map { _ in DraftScaleBase(macros: macros, quantity: quantity, unit: unit) }
        )
        if let previousEntry, previousEntry.entryType == .drink, previousEntry.volumeML > 0 {
            let amounts = previousEntry.drinkAmounts
            let quantity = EntryHelper.formatMacroField(amounts.volumeML)
            state.isDrink = true
            state.portionQuantity = quantity
            state.portionUnitSelection = VolumeUnit.milliliters.rawValue
            state.caffeine = amounts.caffeineMg > 0 ? EntryHelper.format(amounts.caffeineMg.rounded()) : ""
            state.abv = amounts.abv.map { EntryHelper.formatMacroField($0) } ?? ""
            state.scaleBase = DraftScaleBase(macros: macros, quantity: quantity, unit: VolumeUnit.milliliters.rawValue)
        }
        var location = LocationSelection.defaultForNewLog(food: nil, repeating: previousEntry)
        var aiVersion: QuickLogVersion?

        if let estimate {
            let totals = estimate.estimate.totals
            let portion = estimate.estimate.quickLogPortion
            let estimatedMacros = DraftMacroValues(
                calories: EntryHelper.format(totals.calories.rounded()),
                protein: EntryHelper.formatMacroField(totals.protein),
                carbs: EntryHelper.formatMacroField(totals.carbs),
                fat: EntryHelper.formatMacroField(totals.fat),
                fiber: EntryHelper.formatMacroField(totals.fiber)
            )
            let estimatedQuantity = EntryHelper.formatMacroField(portion.amount)
            let timestamp = estimate.capturedAt ?? now
            state.name = estimate.estimate.name
            state.date = timestamp
            state.time = timestamp
            state.portionQuantity = estimatedQuantity
            state.portionUnitSelection = portion.unit
            state.macros = estimatedMacros
            state.dynamicMacros = estimatedMacros
            state.isAIEstimated = true
            state.scaleBase = DraftScaleBase(macros: estimatedMacros, quantity: estimatedQuantity, unit: portion.unit)
            var summary = estimate.estimate.summary(description: estimate.description)
            summary.userDescription = estimate.description.isEmpty ? nil : estimate.description
            summary.photoCount = estimate.photos.count
            if let source = estimate.source, !source.isEmpty {
                state.sourceSelection = source
                summary.source = source
                summary.assumptions.append(String(localized: "Source: \(source)"))
            }
            state.estimateSummary = summary
            if estimate.isDrink, let item = estimate.estimate.items.first, estimate.estimate.items.count == 1 {
                let portion = item.estimatedPortion
                let volumeML = portion.unit == "ml" ? portion.amount : portion.weight
                let quantity = volumeML.map { EntryHelper.formatMacroField($0) } ?? ""
                state.isDrink = true
                state.portionQuantity = quantity
                state.portionUnitSelection = VolumeUnit.milliliters.rawValue
                state.caffeine = item.caffeineMg > 0 ? EntryHelper.format(item.caffeineMg.rounded()) : ""
                state.abv = item.abvPercent > 0 ? EntryHelper.formatMacroField(item.abvPercent) : ""
                state.scaleBase = DraftScaleBase(
                    macros: estimatedMacros,
                    quantity: quantity,
                    unit: VolumeUnit.milliliters.rawValue
                )
            }
            aiVersion = QuickLogVersion(
                name: state.name,
                source: state.sourceSelection,
                quantity: state.portionQuantity,
                unit: state.portionUnitSelection,
                macros: estimatedMacros
            )
            if let estimatedLocation = estimate.location {
                location = .place(estimatedLocation)
            }
            if let saved = estimate.savedState {
                state = saved
                location = LocationSelection(saved.location, usesCurrentLocation: saved.usesCurrentLocation ?? false)
            } else if !estimate.note.isEmpty {
                state.notes.newNote = estimate.note
            }
        }

        if let draft, let restored = draft.decodeState(LogEntryDraftState.self) {
            state = restored
            location = LocationSelection(
                restored.location,
                usesCurrentLocation: restored.usesCurrentLocation ?? false
            )
        }

        var initialItems: [LogRecipeIngredient] = []
        var appliesLibraryMatches = false
        if let snapshots = state.items {
            initialItems = snapshots.map { LogRecipeIngredient(snapshot: $0, item: nil) }
        } else if draft == nil, estimate == nil, let previousEntry, let children = previousEntry.childEntries,
            !children.isEmpty
        {
            let portion = previousEntry.portionCount
            initialItems = children.sorted { $0.displayOrder < $1.displayOrder }
                .map { LogRecipeIngredient(loggedEntry: $0, recipeMultiplier: portion) }
            state.items = initialItems.map(DraftIngredientSnapshot.init)
            state.manualOverrideToggle = previousEntry.isManualOverride
            state.portionQuantity = EntryHelper.format(portion)
            state.portionUnitSelection = "serving"
            state.scaleBase = nil
        } else if let estimate, estimate.estimate.items.count >= 2 {
            initialItems = estimate.estimate.items.map(LogRecipeIngredient.init(estimatedItem:))
            state.scaleBase = nil
            appliesLibraryMatches = true
        }
        self.appliesLibraryMatches = appliesLibraryMatches
        let isItemsLog = state.items != nil || initialItems.count >= 2
        self.isItemsLog = isItemsLog
        self.estimate = estimate?.estimate
        self.aiVersion = isItemsLog ? nil : aiVersion
        // Fixed at open so turning the flag off doesn't hide the row that turns it back on.
        self.showsAIToggle =
            !isItemsLog && (state.isAIEstimated == true || state.estimateSummary != nil || aiVersion != nil)
        self.pendingItemIDs = state.items?.map(\.foodItemID) ?? []
        self.pendingSeedKeys = state.items?.map(\.seedKey) ?? []
        _items = State(initialValue: initialItems)
        _manualOverride = State(initialValue: isItemsLog && state.manualOverrideToggle)
        _dismissedLibraryMatches = State(initialValue: Set(state.dismissedLibraryMatches ?? []))
        self.estimatedSinglePortion = isItemsLog ? nil : state.estimateSummary?.singlePortion

        _name = State(initialValue: state.name)
        _sourceSelection = State(initialValue: state.sourceSelection)
        _categorySelection = State(initialValue: state.categorySelection)
        _date = State(initialValue: state.date)
        _time = State(initialValue: state.time)
        _locationSelection = State(initialValue: location)
        _portionQuantity = State(initialValue: state.portionQuantity)
        _portionUnit = State(initialValue: state.portionUnitSelection)
        self.initialUnit = state.portionUnitSelection
        _calorie = State(initialValue: state.macros.calories)
        _protein = State(initialValue: state.macros.protein)
        _carbs = State(initialValue: state.macros.carbs)
        _fat = State(initialValue: state.macros.fat)
        _fiber = State(initialValue: state.macros.fiber)
        _scaleBase = State(initialValue: state.scaleBase)
        _isDrink = State(initialValue: !isItemsLog && state.isDrink == true)
        _caffeine = State(initialValue: state.caffeine ?? "")
        _abv = State(initialValue: state.abv ?? "")
        _newNote = State(initialValue: state.notes.newNote)
        _isAIEstimated = State(initialValue: state.isAIEstimated ?? false)
        _estimateSummary = State(initialValue: state.estimateSummary)
        _selectedPhotos = State(
            initialValue: draft == nil ? estimate?.photos ?? [] : EntryHelper.loggedPhotos(from: draft?.photos)
        )
        _saveOption = State(
            initialValue: QuickLogSaveOption(rawValue: state.saveOptionRawValue) ?? .logOnly
        )
        _sourceLogID = State(initialValue: state.sourceLogID)
        _linksEarlierLogs = State(initialValue: state.linksEarlierLogs ?? true)

        _draftID = State(initialValue: draft?.id ?? UUID())
        self.isResumedDraft = draft != nil
        self.previousMacros = previousEntry.map { MacroSanityCheck.Values($0) }
    }

    private static func parseDouble(_ string: String) -> Double {
        Double(string.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var resolvedUnit: String {
        let trimmed = portionUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "serving" : trimmed
    }

    private var isWeightUnit: Bool {
        ["g", "ml"].contains(resolvedUnit)
    }

    private var unitOptions: [String] {
        if isItemsLog { return ["serving"] }
        var options = portionUnitOptions.map(\.unit)
        for unit in ["g", "ml", estimatedSinglePortion?.unit ?? "", initialUnit, earlierLogUnit ?? ""]
        where !unit.isEmpty && !options.contains(unit) {
            options.append(unit)
        }
        return options
    }

    private var currentMacros: DraftMacroValues {
        DraftMacroValues(calories: calorie, protein: protein, carbs: carbs, fat: fat, fiber: fiber)
    }

    private func recomputeItemMacros() {
        guard isItemsLog, !manualOverride else { return }
        let multiplier = Self.parseDouble(portionQuantity)
        calorie = EntryHelper.format((items.reduce(0) { $0 + $1.activeCalories } * multiplier).rounded())
        protein = EntryHelper.formatMacroField(items.reduce(0) { $0 + $1.activeProtein } * multiplier)
        carbs = EntryHelper.formatMacroField(items.reduce(0) { $0 + $1.activeCarbs } * multiplier)
        fat = EntryHelper.formatMacroField(items.reduce(0) { $0 + $1.activeFat } * multiplier)
        fiber = EntryHelper.formatMacroField(items.reduce(0) { $0 + $1.activeFiber } * multiplier)
    }

    private func relinkLibraryItems() {
        for (index, id) in pendingItemIDs.enumerated() where index < items.count {
            guard let id, items[index].ingredientItem == nil else { continue }
            var descriptor = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            let seedKey = index < pendingSeedKeys.count ? pendingSeedKeys[index] : nil
            guard
                let food = (try? modelContext.fetch(descriptor).first)
                    ?? seedKey.flatMap({ BuiltInCatalog.item(forKey: $0, in: modelContext) })
            else { continue }
            items[index].ingredientItem = food
            items[index].icon = food.type.appSymbol.rawValue
        }
    }

    private var scaleMultiplier: Double? {
        guard !isItemsLog, let scaleBase, currentMacros == scaleBase.macros, resolvedUnit == scaleBase.unit else { return nil }
        let quantity = Self.parseDouble(portionQuantity)
        let baseQuantity = Self.parseDouble(scaleBase.quantity)
        guard quantity > 0, baseQuantity > 0, quantity != baseQuantity else { return nil }
        return quantity / baseQuantity
    }

    private func scaled(by multiplier: Double) -> DraftMacroValues {
        DraftMacroValues(
            calories: EntryHelper.scale(calorie, by: multiplier),
            protein: EntryHelper.scale(protein, by: multiplier),
            carbs: EntryHelper.scale(carbs, by: multiplier),
            fat: EntryHelper.scale(fat, by: multiplier),
            fiber: EntryHelper.scale(fiber, by: multiplier)
        )
    }

    private func scaleToPortion() {
        guard let multiplier = scaleMultiplier else { return }
        let macros = scaled(by: multiplier)
        withAnimation(.snappy) {
            calorie = macros.calories
            protein = macros.protein
            carbs = macros.carbs
            fat = macros.fat
            fiber = macros.fiber
            if isDrink, Self.parseDouble(caffeine) > 0 {
                caffeine = EntryHelper.format((Self.parseDouble(caffeine) * multiplier).rounded())
            }
            scaleBase = DraftScaleBase(macros: macros, quantity: portionQuantity, unit: resolvedUnit)
        }
    }

    private var drinkVolumeML: Double {
        let volumeUnit = VolumeUnit(rawValue: resolvedUnit) ?? .milliliters
        return volumeUnit.milliliters(from: Self.parseDouble(portionQuantity))
    }

    private var currentDrinkAmounts: DrinkAmounts {
        let volume = drinkVolumeML
        return DrinkAmounts(
            volumeML: volume,
            hydrationML: volume,
            caffeineMg: Self.parseDouble(caffeine),
            alcoholGrams: volume * Self.parseDouble(abv) / 100 * DrinkAmounts.ethanolDensity
        )
    }

    private var hasMacroValues: Bool {
        [calorie, protein, carbs, fat, fiber].contains { Self.parseDouble($0) > 0 }
    }

    private var headerDrinkInfo: DrinkRowInfo? {
        guard isDrink else { return nil }
        return DrinkRowInfo(
            symbol: DrinkFormState.defaultSymbol,
            tint: DrinkFormState.defaultTint,
            sizeName: nil,
            amounts: currentDrinkAmounts,
            hasMacros: hasMacroValues
        )
    }

    private func showVolume(inMilliliters milliliters: Double?) {
        let quantity = milliliters.map { volumeUnit.editableText(fromML: $0) } ?? ""
        if let scaleBase, scaleBase.macros == currentMacros, scaleBase.quantity == portionQuantity,
            scaleBase.unit == resolvedUnit
        {
            self.scaleBase = DraftScaleBase(macros: scaleBase.macros, quantity: quantity, unit: volumeUnit.rawValue)
        }
        portionQuantity = quantity
        portionUnit = volumeUnit.rawValue
    }

    private func showPreferredVolumeUnit() {
        guard isDrink, resolvedUnit != volumeUnit.rawValue else { return }
        showVolume(inMilliliters: drinkVolumeML)
    }

    private var drinkModeBinding: Binding<Bool> {
        Binding(get: { isDrink }, set: setDrinkMode)
    }

    private func setDrinkMode(_ drink: Bool) {
        guard drink != isDrink else { return }
        withAnimation(.snappy) {
            if drink {
                let current = Self.parseDouble(portionQuantity)
                let milliliters: Double? =
                    switch resolvedUnit {
                    case VolumeUnit.milliliters.rawValue: current
                    case VolumeUnit.fluidOunces.rawValue: VolumeUnit.fluidOunces.milliliters(from: current)
                    default: singlePortion.flatMap { $0.weightUnit == "ml" ? $0.weight : nil }
                    }
                isDrink = true
                showVolume(inMilliliters: milliliters.flatMap { $0 > 0 ? $0 : nil })
            } else {
                let milliliters = drinkVolumeML
                isDrink = false
                portionQuantity = milliliters > 0 ? EntryHelper.formatMacroField(milliliters) : ""
                portionUnit = VolumeUnit.milliliters.rawValue
                if scaleBase != nil {
                    scaleBase = DraftScaleBase(macros: currentMacros, quantity: portionQuantity, unit: portionUnit)
                }
            }
        }
        refreshLibrarySuggestions()
    }

    private var scaleButtonTitle: String {
        let portion = EntryHelper.portionText(
            quantity: Self.parseDouble(portionQuantity),
            unit: resolvedUnit,
            servingUnits: portionUnitOptions
        )
        let calories = scaleMultiplier.map { scaled(by: $0).calories } ?? calorie
        return calories.isEmpty
            ? String(localized: "Scale to \(portion)")
            : String(localized: "Scale to \(portion) · \(calories) kcal")
    }

    private var canLog: Bool {
        !trimmedName.isEmpty && Self.parseDouble(portionQuantity) > 0 && !isLoadingPhotos
            && (!isItemsLog || !items.isEmpty)
    }

    private func combinedTimestamp() -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: time)
        components.hour = timeComponents.hour
        components.minute = timeComponents.minute
        components.second = timeComponents.second
        return calendar.date(from: components) ?? Date()
    }

    private func usePhotoTime(_ capturedAt: Date) {
        withAnimation(.snappy(duration: 0.3)) {
            date = capturedAt
            time = capturedAt
        }
    }

    private func usePhotoLocation(_ location: EntryLocation) {
        withAnimation(.snappy(duration: 0.3)) {
            locationSelection = .place(location)
        }
    }

    private var estimateItemIssue: String? {
        guard isItemsLog, !manualOverride else { return nil }
        return items.lazy.compactMap { item in item.estimateIssue.map { "\(item.name): \($0)" } }.first
    }

    private var singleEstimateIssue: String? {
        guard !isItemsLog, estimateSummary != nil, isAIEstimated else { return nil }
        let portion = singlePortion
        return MacroSanityCheck.issue(
            for: MacroSanityCheck.Values(
                calories: calorie,
                protein: protein,
                carbs: carbs,
                fat: fat,
                fiber: fiber,
                weight: portion?.weight,
                weightUnit: portion?.weightUnit ?? "g"
            ),
            wording: .estimate
        )
    }

    private func attemptSave() {
        let values = MacroSanityCheck.Values(
            calories: calorie,
            protein: protein,
            carbs: carbs,
            fat: fat,
            fiber: fiber,
            weight: isDrink ? drinkVolumeML : isWeightUnit ? Self.parseDouble(portionQuantity) : nil,
            weightUnit: isDrink ? VolumeUnit.milliliters.rawValue : resolvedUnit
        )
        let issue: String?
        if values.hasSameMacros(as: previousMacros) {
            issue = nil
        } else if !isItemsLog, estimateSummary != nil, isAIEstimated {
            issue = singleEstimateIssue
        } else {
            issue = MacroSanityCheck.issue(for: values) ?? estimateItemIssue
        }
        if let issue {
            savePrompt = .macroCheck(issue, confirmTitle: "Log Anyway", onConfirm: saveEntry)
        } else {
            saveEntry()
        }
    }

    private func resolveSource(_ created: inout [any PersistentModel]) -> EntrySource? {
        let trimmed = sourceSelection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        if let existing = sourceOptions.first(where: { $0.source == trimmed }) {
            return existing
        }
        let source = EntrySource(
            source: trimmed,
            displayOrder: (sourceOptions.map(\.displayOrder).max() ?? 0) + 1
        )
        modelContext.insert(source)
        created.append(source)
        return source
    }

    private func resolveCategory(_ created: inout [any PersistentModel]) -> CategorySource? {
        let trimmed = categorySelection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        if let existing = categoryOptions.first(where: { $0.category == trimmed }) {
            return existing
        }
        let category = CategorySource(
            category: trimmed,
            displayOrder: (categoryOptions.map(\.displayOrder).max() ?? 0) + 1
        )
        modelContext.insert(category)
        created.append(category)
        return category
    }

    private func resolveServingUnit(
        _ unit: String,
        _ created: inout [any PersistentModel]
    ) -> ServingSizeUnit {
        if let existing = portionUnitOptions.first(where: { $0.unit == unit }) {
            return existing
        }
        let servingUnit = ServingSizeUnit(
            unit: unit,
            displayOrder: (portionUnitOptions.map(\.displayOrder).max() ?? 0) + 1
        )
        modelContext.insert(servingUnit)
        created.append(servingUnit)
        return servingUnit
    }

    private var savesAsAIEstimated: Bool {
        isAIEstimated && (!isItemsLog || items.contains { $0.ingredientItem == nil && !$0.isUserProvided })
    }

    private func makeLibraryFood(
        source: EntrySource?,
        category: CategorySource?,
        created: inout [any PersistentModel]
    ) -> FoodItem {
        let quantity = Self.parseDouble(portionQuantity)
        let unit = resolvedUnit
        let food = FoodItem(
            name: trimmedName,
            type: .food,
            source: source,
            category: category,
            servingSize: isWeightUnit ? 1 : quantity,
            servingUnit: resolveServingUnit(isWeightUnit ? "serving" : unit, &created),
            servingWeight: isWeightUnit ? quantity : nil,
            servingWeightUnit: isWeightUnit ? unit : "g",
            isAIEstimated: savesAsAIEstimated,
            calories: Self.parseDouble(calorie),
            protein: Self.parseDouble(protein),
            carbs: Self.parseDouble(carbs),
            fat: Self.parseDouble(fat),
            fiber: Self.parseDouble(fiber),
            isCustomDefaultServing: false
        )
        applyAIDetails(to: food)
        modelContext.insert(food)
        return food
    }

    private func applyAIDetails(to food: FoodItem) {
        food.setAIDetails(
            description: estimateSummary?.userDescription,
            assumptions: estimateSummary?.assumptions ?? []
        )
    }

    private func makeLibraryDrink(
        source: EntrySource?,
        category: CategorySource?,
        created: inout [any PersistentModel]
    ) -> FoodItem {
        let volume = drinkVolumeML
        let food = FoodItem(
            name: trimmedName,
            type: .drink,
            source: source,
            category: category,
            servingSize: 1,
            servingUnit: resolveServingUnit("serving", &created),
            servingWeight: volume,
            servingWeightUnit: VolumeUnit.milliliters.rawValue,
            isAIEstimated: savesAsAIEstimated,
            calories: Self.parseDouble(calorie),
            protein: Self.parseDouble(protein),
            carbs: Self.parseDouble(carbs),
            fat: Self.parseDouble(fat),
            fiber: Self.parseDouble(fiber),
            isCustomDefaultServing: false
        )
        applyAIDetails(to: food)
        modelContext.insert(food)
        var form = DrinkFormState(unit: .milliliters)
        form.volume = DrinkFormState.text(forML: volume, unit: .milliliters)
        form.exactVolumeML = volume
        if hasMacroValues { form.details.append(.nutrition) }
        if Self.parseDouble(caffeine) > 0 {
            form.details.append(.caffeine)
            form.caffeine = caffeine
        }
        if Self.parseDouble(abv) > 0 {
            form.details.append(.alcohol)
            form.abv = abv
            form.isCustomABV = AlcoholStrength.matching(Self.parseDouble(abv)) == nil
        }
        form.apply(to: food, in: modelContext)
        return food
    }

    private var savesAsRecipe: Bool {
        isItemsLog && saveOption == .addToLibrary && !manualOverride
    }

    private func makeLibraryRecipe(
        source: EntrySource?,
        category: CategorySource?,
        created: inout [any PersistentModel]
    ) -> FoodItem {
        let ingredients = items.map(DraftRecipeIngredient.init(logIngredient:))
        let weights = ingredients.compactMap(\.activeWeight)
        let weightUnits = Set(ingredients.map(\.baseServingWeightUnit))
        let totalWeight = weights.count == ingredients.count && weightUnits.count == 1 ? weights.reduce(0, +) : 0
        let recipe = FoodItem(
            name: trimmedName,
            type: .recipe,
            source: source,
            category: category,
            servingSize: 1,
            servingUnit: resolveServingUnit("serving", &created),
            servingWeight: totalWeight > 0 ? totalWeight : nil,
            servingWeightUnit: totalWeight > 0 ? weightUnits.first ?? "g" : "g",
            isAIEstimated: savesAsAIEstimated,
            calories: ingredients.reduce(0) { $0 + $1.activeCalories },
            protein: ingredients.reduce(0) { $0 + $1.activeProtein },
            carbs: ingredients.reduce(0) { $0 + $1.activeCarbs },
            fat: ingredients.reduce(0) { $0 + $1.activeFat },
            fiber: ingredients.reduce(0) { $0 + $1.activeFiber },
            isCustomDefaultServing: false
        )
        applyAIDetails(to: recipe)
        modelContext.insert(recipe)
        for (index, ingredient) in ingredients.enumerated() {
            let recipeIngredient = ingredient.makeRecipeIngredient(
                quantity: Self.parseDouble(ingredient.quantity),
                displayOrder: index,
                parentRecipe: recipe
            )
            modelContext.insert(recipeIngredient)
            recipe.recipeIngredients?.append(recipeIngredient)
        }
        return recipe
    }

    private var matchTarget: LibrarylessLogMatcher.Target {
        LibrarylessLogMatcher.Target(
            name: trimmedName,
            quantity: isDrink ? drinkVolumeML : Self.parseDouble(portionQuantity),
            unit: isDrink ? VolumeUnit.milliliters.rawValue : resolvedUnit,
            calories: Self.parseDouble(calorie),
            protein: Self.parseDouble(protein),
            carbs: Self.parseDouble(carbs),
            fat: Self.parseDouble(fat),
            fiber: Self.parseDouble(fiber)
        )
    }

    private var matchKey: String {
        [trimmedName, portionQuantity, resolvedUnit, calorie, protein, carbs, fat, fiber, saveOption.rawValue, "\(savesAsRecipe)"]
            .joined(separator: "|")
    }

    private func findEarlierLogs() -> [LoggedEntry] {
        guard saveOption == .addToLibrary, !savesAsRecipe, !trimmedName.isEmpty else { return [] }
        return LibrarylessLogMatcher.matches(
            for: matchTarget,
            excluding: Set([sourceLogID].compactMap(\.self)),
            in: modelContext
        )
    }

    private var saveSubtitle: String {
        guard saveOption == .addToLibrary else { return "" }
        if savesAsRecipe { return String(localized: "Adds Recipe to Library") }
        guard linksEarlierLogs, !earlierLogs.isEmpty else { return String(localized: "Adds to Library") }
        return earlierLogs.count == 1
            ? String(localized: "Adds to Library · Links 1 Log")
            : String(localized: "Adds to Library · Links \(earlierLogs.count) Logs")
    }

    private func logsToLink() -> [LoggedEntry] {
        var logs = linksEarlierLogs ? findEarlierLogs() : []
        if let sourceLogID {
            let descriptor = FetchDescriptor<LoggedEntry>(predicate: #Predicate { $0.id == sourceLogID })
            if let source = try? modelContext.fetch(descriptor).first, EntryActions.canQuickLogAgain(source),
                (source.childEntries ?? []).isEmpty
            {
                logs.append(source)
            }
        }
        return logs
    }

    private func saveEntry() {
        storeBuiltInItems()
        let timestamp = combinedTimestamp()
        let location = locationSelection.resolvedLocation
        let trimmedNote = newNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let linkedLogs = saveOption == .addToLibrary ? logsToLink() : []

        var createdListItems: [any PersistentModel] = []
        let source = resolveSource(&createdListItems)
        let category = resolveCategory(&createdListItems)
        let savesItems = isItemsLog && (saveOption == .logOnly || savesAsRecipe)

        let entryType: EntryType = savesItems ? .recipe : isDrink ? .drink : .food
        let newLog = LoggedEntry(
            name: trimmedName,
            typeRawValue: entryType.rawValue,
            source: source,
            category: category,
            timestamp: timestamp,
            location: location,
            savedLocation: SavedLocation.find(id: location?.savedLocationID, in: modelContext),
            loggedQuantity: isDrink ? drinkVolumeML : Self.parseDouble(portionQuantity),
            loggedUnit: isDrink ? VolumeUnit.milliliters.rawValue : resolvedUnit,
            calories: Self.parseDouble(calorie),
            protein: Self.parseDouble(protein),
            carbs: Self.parseDouble(carbs),
            fat: Self.parseDouble(fat),
            fiber: Self.parseDouble(fiber),
            logNote: trimmedNote.isEmpty ? nil : trimmedNote
        )
        newLog.isAIEstimated = savesAsAIEstimated
        if let estimateSummary {
            newLog.aiDescription = estimateSummary.userDescription
            newLog.aiAssumptions =
                estimateSummary.assumptions.isEmpty ? nil : estimateSummary.assumptions.joined(separator: "\n")
        }

        let parentDraft = DraftStore.fetch(id: parentDraftID, in: modelContext)
        let draft = DraftStore.fetch(id: draftID, in: modelContext) ?? parentDraft
        let draftRecord = draft.map(MacroBackup.draftRecord)
        newLog.photos = EntryHelper.applyPhotos(selectedPhotos, replacing: draft?.photos, in: modelContext)
        draft?.photos = []

        modelContext.insert(newLog)
        RecentLocationStore.record(location, in: modelContext)

        if savesItems {
            newLog.isManualOverride = manualOverride
            let multiplier = Self.parseDouble(portionQuantity)
            var itemLogs: [LoggedEntry] = []
            for (index, item) in items.enumerated() {
                let itemLog = LoggedEntry(
                    name: item.name,
                    typeRawValue: "ingredient",
                    originalFoodItem: item.ingredientItem,
                    parentEntry: newLog,
                    timestamp: timestamp,
                    location: location,
                    savedLocation: newLog.savedLocation,
                    loggedQuantity: Self.parseDouble(item.quantity) * multiplier,
                    loggedUnit: item.unit,
                    calories: item.activeCalories * multiplier,
                    protein: item.activeProtein * multiplier,
                    carbs: item.activeCarbs * multiplier,
                    fat: item.activeFat * multiplier,
                    fiber: item.activeFiber * multiplier,
                    isManualOverride: false,
                    logNote: nil,
                    displayOrder: index
                )
                itemLog.isAIEstimated = item.ingredientItem == nil && !item.isUserProvided
                itemLog.aiOriginal = item.aiOriginal
                if let drink = item.drinkAmounts(multiplier: multiplier) {
                    itemLog.drinkAmounts = drink
                }
                modelContext.insert(itemLog)
                itemLogs.append(itemLog)
            }
            newLog.snapshotDrinkAmounts(children: itemLogs)
        }

        var createdFood: FoodItem?
        if savesAsRecipe {
            let recipe = makeLibraryRecipe(source: source, category: category, created: &createdListItems)
            newLog.originalFoodItem = recipe
            createdFood = recipe
        } else if saveOption == .addToLibrary {
            let food =
                isDrink
                ? makeLibraryDrink(source: source, category: category, created: &createdListItems)
                : makeLibraryFood(source: source, category: category, created: &createdListItems)
            newLog.originalFoodItem = food
            LibrarylessLogMatcher.link(linkedLogs, to: food)
            createdFood = food
        }
        if isDrink {
            newLog.drinkAmounts = currentDrinkAmounts
            if let food = newLog.originalFoodItem {
                newLog.sizeName = HydrationLogger.sizeName(for: food, volumeML: newLog.volumeML)
            }
        }

        DraftStore.delete(id: draftID, in: modelContext, save: false)
        if let parentDraftID {
            DraftStore.delete(id: parentDraftID, in: modelContext, save: false)
        }

        do {
            try modelContext.save()
            didFinishLogging = true
            onLogged?()
            QuickLogger.finishLocation(
                of: newLog,
                awaitingCurrent: locationSelection.isCurrent && location == nil,
                in: modelContext
            )

            if let toastCenter {
                toastCenter.show(
                    .entryLogged(
                        LogUndoRecord(
                            entry: newLog,
                            createdFood: createdFood,
                            createdListItems: createdListItems,
                            draft: draftRecord
                        ),
                        in: modelContext,
                        presenter: toastCenter
                    )
                )
            }

            if let rootDismiss {
                rootDismiss()
            } else {
                dismiss()
            }
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Log Entry"), message: trimmedName))
            modelContext.rollback()
            savePrompt = nil
        }
    }

    private var draftState: LogEntryDraftState {
        let draftLocation = locationSelection.draftLocation
        return LogEntryDraftState(
            name: name,
            sourceSelection: sourceSelection,
            categorySelection: categorySelection,
            foodGroupSelection: "",
            date: date,
            time: time,
            location: draftLocation.location,
            usesCurrentLocation: draftLocation.usesCurrentLocation,
            portionQuantity: portionQuantity,
            portionUnitSelection: portionUnit,
            macros: currentMacros,
            dynamicMacros: currentMacros,
            manualOverrideToggle: manualOverride,
            caffeine: isDrink ? caffeine : nil,
            abv: isDrink ? abv : nil,
            notes: DraftNoteState(stickyNote: "", newNote: newNote),
            saveOptionRawValue: saveOption.rawValue,
            isAIEstimated: isAIEstimated ? true : nil,
            sourceLogID: sourceLogID,
            linksEarlierLogs: linksEarlierLogs ? nil : false,
            scaleBase: scaleBase,
            estimateSummary: estimateSummary,
            items: isItemsLog ? items.map(DraftIngredientSnapshot.init) : nil,
            dismissedLibraryMatches: dismissedLibraryMatches.isEmpty ? nil : dismissedLibraryMatches.sorted(),
            isDrink: isDrink ? true : nil
        )
    }

    private var draftName: String {
        trimmedName.isEmpty ? String(localized: "New Food") : trimmedName
    }

    @discardableResult
    private func saveDraft() -> Bool {
        guard !isResumedDraft || DraftStore.exists(id: draftID, in: modelContext) else { return false }
        do {
            let draft = try DraftStore.upsert(
                id: draftID,
                kind: .quickLog,
                type: isDrink ? .drink : .food,
                name: trimmedName,
                timestamp: combinedTimestamp(),
                state: draftState,
                photos: selectedPhotos,
                in: modelContext
            )
            EntryHelper.linkPhotos(&selectedPhotos, to: draft.photos)
            return true
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Save Draft")))
            return false
        }
    }

    private func finishLoadingDraftPhotos() {
        guard isLoadingPhotos else { return }

        let id = draftID
        let items = pickerItems
        let loadedPhotos = selectedPhotos
        let cameraCapture = pendingCameraCapture
        let context = modelContext
        let toastCenter = toastCenter

        Task {
            guard
                let photos = await PhotoPickerCard.loadPhotos(
                    for: items,
                    keeping: loadedPhotos,
                    adding: cameraCapture
                )
            else { return }

            do {
                try DraftStore.replacePhotos(ofDraft: id, with: photos, in: context)
            } catch {
                toastCenter?.show(.failure(String(localized: "Couldn't Save Draft Photos")))
            }
        }
    }

    private var hasDraftChanges: Bool {
        guard let initialDraftState, let initialLocation else { return false }
        var state = draftState
        state.location = initialDraftState.location
        state.usesCurrentLocation = initialDraftState.usesCurrentLocation
        return state != initialDraftState
            || locationSelection.isChosenDifferently(from: initialLocation)
            || selectedPhotos.map(\.originalData) != initialPhotoData
    }

    private func handleClose(_ kind: LeaveKind = .back, force: Bool = false) {
        guard !didFinishLogging, !isPhotoCoverShown, force || libraryHandoff == nil else { return }
        didFinishLogging = true

        if let onSave {
            onSave(draftState, selectedPhotos, kind, hasDraftChanges)
            return
        }
        if isResumedDraft {
            if saveDraft() { finishLoadingDraftPhotos() }
            return
        }
        let keepsEstimate = parentDraftID != nil && kind == .dismiss
        guard hasDraftChanges || isLoadingPhotos || keepsEstimate, saveDraft() else {
            DraftStore.delete(id: draftID, in: modelContext)
            return
        }
        if keepsEstimate, let parentDraftID {
            DraftStore.delete(id: parentDraftID, in: modelContext)
        }
        finishLoadingDraftPhotos()
        toastCenter?.show(
            .draftSaved(id: draftID, name: draftName, in: modelContext, presenter: toastCenter)
        )
    }

    private func autoSaveDraft() {
        if let onSave {
            onSave(draftState, selectedPhotos, nil, hasDraftChanges)
        } else if isResumedDraft || hasDraftChanges {
            saveDraft()
        } else {
            DraftStore.delete(id: draftID, in: modelContext)
        }
    }

    private var nameAndPortionCard: some View {
        Card {
            RowGroup(.divider) {
                FullWidthInputRow(placeholder: "Name", text: $name)

                if isDrink {
                    BaseRowLayout(title: "Amount") {
                        InputPill(text: $portionQuantity, unit: resolvedUnit, keyboardType: .decimalPad)
                    }
                } else {
                    BaseRowLayout(title: "Portion") {
                        HStack(spacing: 8) {
                            InputPill(text: $portionQuantity, keyboardType: .decimalPad)
                            DropdownPill(options: unitOptions, selection: $portionUnit)
                        }
                    }
                }
            }
        }
        .padding([.leading, .trailing])
    }

    private var macrosCard: some View {
        Card {
            RowGroup(.divider) {
                TextInputRow(
                    icon: .calorie,
                    title: "Calories",
                    titleExtension: "(kcal)",
                    text: $calorie,
                    keyboardType: .decimalPad,
                    isEnabled: !isItemsLog || manualOverride
                )
                TextInputRow(
                    icon: .protein,
                    title: "Protein",
                    titleExtension: "(g)",
                    text: $protein,
                    keyboardType: .decimalPad,
                    isEnabled: !isItemsLog || manualOverride
                )
                TextInputRow(
                    icon: .carbs,
                    title: "Carbohydrates",
                    titleExtension: "(g)",
                    text: $carbs,
                    keyboardType: .decimalPad,
                    isEnabled: !isItemsLog || manualOverride
                )
                TextInputRow(
                    icon: .fat,
                    title: "Fat",
                    titleExtension: "(g)",
                    text: $fat,
                    keyboardType: .decimalPad,
                    isEnabled: !isItemsLog || manualOverride
                )
                TextInputRow(
                    icon: .fiber,
                    title: "Fiber",
                    titleExtension: "(g)",
                    text: $fiber,
                    keyboardType: .decimalPad,
                    isEnabled: !isItemsLog || manualOverride
                )

                if isDrink {
                    TextInputRow(
                        icon: .caffeine,
                        title: "Caffeine",
                        titleExtension: "(mg)",
                        text: $caffeine,
                        keyboardType: .decimalPad
                    )
                    TextInputRow(
                        icon: .alcohol,
                        title: "Alcohol",
                        titleExtension: "(% ABV)",
                        text: $abv,
                        keyboardType: .decimalPad
                    )
                }

                if isItemsLog {
                    ToggleRow(title: "Manual Override", isOn: $manualOverride)
                } else if showsAIToggle {
                    ToggleRow(title: "AI Estimated Macros", isOn: $isAIEstimated)
                }
            }

            if scaleMultiplier != nil {
                ButtonRow(
                    icon: .customSymbol("arrow.up.left.and.arrow.down.right"),
                    title: scaleButtonTitle,
                    action: scaleToPortion
                )
                .transition(.opacity)
            }
        }
        .padding([.top, .leading, .trailing])
    }

    private var librarySuggestionInputs: [LibrarySuggestionInput] {
        if isItemsLog {
            guard isAIEstimated else { return [] }
            return items.filter { $0.ingredientItem == nil && !$0.isUserProvided }.map { item in
                LibrarySuggestionInput(
                    itemID: item.id,
                    portion: EstimatedPortion(
                        name: item.name,
                        amount: Self.parseDouble(item.quantity),
                        unit: item.unit,
                        weight: item.activeWeight,
                        weightUnit: item.baseServingWeightUnit
                    ),
                    macros: MacroTotals(
                        calories: item.activeCalories,
                        protein: item.activeProtein,
                        carbs: item.activeCarbs,
                        fat: item.activeFat,
                        fiber: item.activeFiber
                    )
                )
            }
        }
        guard let aiVersion, let portion = estimatedSinglePortion else { return [] }
        let macros = MacroTotals(
            calories: Self.parseDouble(aiVersion.macros.calories),
            protein: Self.parseDouble(aiVersion.macros.protein),
            carbs: Self.parseDouble(aiVersion.macros.carbs),
            fat: Self.parseDouble(aiVersion.macros.fat),
            fiber: Self.parseDouble(aiVersion.macros.fiber)
        )
        return [LibrarySuggestionInput(itemID: nil, portion: portion, macros: macros)]
    }

    private var singlePortion: EstimatedPortion? {
        let quantity = Self.parseDouble(portionQuantity)
        guard quantity > 0 else { return nil }
        var portion = EstimatedPortion(
            name: estimatedSinglePortion?.name ?? trimmedName,
            amount: quantity,
            unit: resolvedUnit,
            weight: isWeightUnit ? quantity : nil,
            weightUnit: resolvedUnit == "ml" ? "ml" : "g"
        )
        if let base = estimatedSinglePortion, base.unit == resolvedUnit, base.amount > 0 {
            portion.weight = base.weight.map { $0 * quantity / base.amount }
            portion.weightUnit = base.weightUnit
        }
        return portion
    }

    private func loadLibraryCandidates() {
        guard isAIEstimated || aiVersion != nil, !hasLoadedCandidates else { return }
        hasLoadedCandidates = true
        let foods = BuiltInCatalog.matchCandidates(in: modelContext)
        if let estimate {
            mealMatch = AIEstimateRouter.mealMatch(for: estimate, in: foods)
        }
        libraryCandidates = foods.map(LibraryCandidate.init)
        libraryFoods = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let logs = LibrarySuggester.userLogs(in: modelContext)
        logCandidates = logs.map(LibraryCandidate.init(log:))
        let estimateLogs = aiVersion == nil ? [] : LibrarySuggester.earlierEstimates(in: modelContext)
        estimateLogCandidates = estimateLogs.map(LibraryCandidate.init(log:))
        candidateLogs = Dictionary((logs + estimateLogs).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        refreshLibrarySuggestions()
        if appliesLibraryMatches {
            applyMatchingLibraryFoods()
        }
    }

    private func applyMatchingLibraryFoods() {
        let applicable = librarySuggestions.filter { $0.itemID != nil && $0.appliesAutomatically }
        guard !applicable.isEmpty else { return }
        for suggestion in applicable {
            guard let id = suggestion.itemID, let index = items.firstIndex(where: { $0.id == id }) else { continue }
            items[index] = swappedItem(for: suggestion, replacing: items[index])
        }
        recomputeItemMacros()
        refreshLibrarySuggestions()
    }

    private func refreshLibrarySuggestions() {
        let trimmedSource = (aiVersion?.source ?? sourceSelection).trimmingCharacters(in: .whitespacesAndNewlines)
        let source = trimmedSource.isEmpty ? nil : trimmedSource
        let inputs = librarySuggestionInputs
        let candidates = isDrink ? libraryCandidates.filter { $0.type == .drink } : libraryCandidates
        let earlierLogs = isDrink ? logCandidates.filter { $0.type == .drink } : logCandidates
        librarySuggestions = LibrarySuggester.suggestions(
            for: inputs,
            source: source,
            candidates: candidates,
            foods: libraryFoods,
            logCandidates: earlierLogs,
            logs: candidateLogs,
            dismissed: dismissedLibraryMatches
        )
        allLibrarySuggestions =
            dismissedLibraryMatches.isEmpty
            ? librarySuggestions
            : LibrarySuggester.suggestions(
                for: inputs,
                source: source,
                candidates: candidates,
                foods: libraryFoods,
                logCandidates: earlierLogs,
                logs: candidateLogs,
                dismissed: []
            )
        if aiVersion != nil, librarySuggestions.isEmpty {
            let estimateLogs = isDrink ? estimateLogCandidates.filter { $0.type == .drink } : estimateLogCandidates
            librarySuggestions = LibrarySuggester.suggestions(
                for: inputs,
                source: source,
                candidates: [],
                foods: [:],
                logCandidates: estimateLogs,
                logs: candidateLogs,
                dismissed: []
            ).filter { !LibrarylessLogMatcher.macrosAgree($0.match.macros, $0.itemMacros) }
            allLibrarySuggestions = librarySuggestions
        }
        markDrinkItems()
    }

    private func markDrinkItems() {
        guard isItemsLog else { return }
        for suggestion in allLibrarySuggestions where suggestion.isDrink {
            guard let id = suggestion.itemID, let food = suggestion.food,
                let index = items.firstIndex(where: { $0.id == id }), items[index].baseDrink == nil
            else { continue }
            let multiplier = items[index].activeMultiplier
            guard multiplier > 0 else { continue }
            items[index].baseDrink = DrinkAmounts(food: food, multiplier: suggestion.match.servings)
                .scaled(by: 1 / multiplier)
        }
    }

    private func storeBuiltInItems() {
        for index in items.indices {
            guard let food = items[index].ingredientItem, !BuiltInCatalog.isStored(food),
                let stored = try? BuiltInCatalog.stored(food, in: modelContext)
            else { continue }
            items[index].ingredientItem = stored
        }
    }

    private func swappedItem(for suggestion: LibrarySuggestion, replacing original: LogRecipeIngredient) -> LogRecipeIngredient {
        var item: LogRecipeIngredient
        switch suggestion.target {
        case .food(let food):
            item = LogRecipeIngredient(item: food)
        case .log(let log):
            item = LogRecipeIngredient(
                customName: log.name,
                quantity: log.loggedQuantity,
                unit: log.loggedUnit,
                macros: MacroTotals(
                    calories: log.calories,
                    protein: log.protein,
                    carbs: log.carbs,
                    fat: log.fat,
                    fiber: log.fiber
                )
            )
        }
        item.quantity = EntryHelper.formatMacroField(suggestion.match.quantity)
        item.unit = suggestion.match.unit
        if let food = suggestion.food {
            let isStated =
                original.unit == original.baseServingWeightUnit && original.servingUnitName != original.baseServingWeightUnit
            if let choice = DrinkSizePicker.choice(
                for: food,
                estimatedML: suggestion.match.servings * (food.servingVolumeML ?? 0),
                servingWord: original.unit == original.servingUnitName ? original.servingUnitName : nil,
                count: Self.parseDouble(original.quantity),
                isStated: isStated
            ) {
                item.quantity = EntryHelper.formatMacroField(choice.volumeML)
                item.unit = VolumeUnit.milliliters.rawValue
            }
        }
        item.isFromEarlierLog = suggestion.log != nil
        item.earlierLogID = suggestion.log?.id
        item.replacedEstimate = DraftIngredientSnapshot(original)
        return item
    }

    private var libraryItemsLine: String? {
        LogRecipeIngredient.libraryLine(for: items)
    }

    private var singleSuggestion: LibrarySuggestion? {
        isItemsLog ? nil : librarySuggestions.first
    }

    private var currentVersion: QuickLogVersion {
        QuickLogVersion(
            name: trimmedName,
            source: sourceSelection,
            quantity: portionQuantity,
            unit: resolvedUnit,
            macros: currentMacros
        )
    }

    private func earlierLogVersion(_ suggestion: LibrarySuggestion) -> QuickLogVersion? {
        guard let log = suggestion.log else { return nil }
        let match = suggestion.match
        let source = log.timelineEntry.source?.source ?? ""
        return QuickLogVersion(
            name: log.name,
            source: source.isEmpty ? aiVersion?.source ?? "" : source,
            quantity: EntryHelper.formatMacroField(match.quantity),
            unit: match.unit,
            macros: DraftMacroValues(
                calories: EntryHelper.format(match.macros.calories.rounded()),
                protein: EntryHelper.formatMacroField(match.macros.protein),
                carbs: EntryHelper.formatMacroField(match.macros.carbs),
                fat: EntryHelper.formatMacroField(match.macros.fat),
                fiber: EntryHelper.formatMacroField(match.macros.fiber)
            )
        )
    }

    private static func milliliters(_ quantity: String, unit: String) -> Double? {
        VolumeUnit(rawValue: unit).map { $0.milliliters(from: parseDouble(quantity)) }
    }

    private func isShowing(_ version: QuickLogVersion?) -> Bool {
        guard let version else { return false }
        let current = currentVersion
        let samePortion: Bool
        if let currentML = Self.milliliters(current.quantity, unit: current.unit),
            let versionML = Self.milliliters(version.quantity, unit: version.unit)
        {
            samePortion = abs(currentML - versionML) < 0.5
        } else {
            samePortion = current.quantity == version.quantity && current.unit == version.unit
        }
        return current.name == version.name.trimmingCharacters(in: .whitespacesAndNewlines)
            && samePortion && current.macros == version.macros
    }

    private func apply(_ version: QuickLogVersion, isAIEstimate: Bool) {
        withAnimation(.snappy) {
            name = version.name
            sourceSelection = version.source
            if version != aiVersion, !isDrink {
                earlierLogUnit = version.unit
            }
            if isDrink, let versionML = Self.milliliters(version.quantity, unit: version.unit) {
                let quantity = volumeUnit.editableText(fromML: versionML)
                portionQuantity = quantity
                portionUnit = volumeUnit.rawValue
                scaleBase = DraftScaleBase(macros: version.macros, quantity: quantity, unit: volumeUnit.rawValue)
            } else {
                if !isDrink {
                    portionQuantity = version.quantity
                    portionUnit = version.unit
                }
                scaleBase = DraftScaleBase(macros: version.macros, quantity: version.quantity, unit: version.unit)
            }
            calorie = version.macros.calories
            protein = version.macros.protein
            carbs = version.macros.carbs
            fat = version.macros.fat
            fiber = version.macros.fiber
            isAIEstimated = isAIEstimate
        }
    }

    private func openLibraryMatch(_ food: FoodItem, match: LibraryMatch) {
        guard let stored = try? BuiltInCatalog.stored(food, in: modelContext) else {
            toastCenter?.show(.failure(String(localized: "Couldn't Open \(food.name)")))
            return
        }
        var match = match
        var subtitle: String?
        if mealMatch == nil, let item = estimate?.items.first, estimate?.items.count == 1,
            let choice = AIEstimateRouter.sizeChoice(for: item, food: stored, match: match)
        {
            match = DrinkSizePicker.adjusted(match, to: choice, food: stored)
            subtitle = DrinkSizePicker.subtitle(name: choice.name, reason: choice.reason)
        }
        libraryHandoff = LibraryHandoff(
            food: stored,
            prefill: LogPortionPrefill(
                quantity: match.quantity,
                unit: match.unit,
                servings: match.servings,
                timestamp: combinedTimestamp(),
                location: locationSelection,
                note: newNote,
                photos: selectedPhotos
            ),
            subtitle: subtitle
        )
    }

    private var libraryTarget: (food: FoodItem, match: LibraryMatch)? {
        if let mealMatch { return (mealMatch.recipe, mealMatch.match) }
        guard let suggestion = singleSuggestion, let food = suggestion.food else { return nil }
        return (food, suggestion.match)
    }

    private var showsMacrosFrom: Bool {
        libraryTarget != nil || (aiVersion != nil && singleSuggestion?.log != nil)
    }

    @ViewBuilder
    private var macrosFromCard: some View {
        if showsMacrosFrom {
            let log = libraryTarget == nil ? singleSuggestion?.log : nil
            Card("Macros From") {
                RowGroup(.divider) {
                    aiVersionRow
                    if let target = libraryTarget {
                        libraryRow(target.food, match: target.match)
                    } else if let suggestion = singleSuggestion, let version = earlierLogVersion(suggestion) {
                        versionRow(
                            version,
                            label: suggestion.isEarlierEstimate ? "Earlier Estimate" : "Your Log",
                            isSelected: isShowing(version)
                        ) { apply(version, isAIEstimate: suggestion.isEarlierEstimate) }
                    }
                }
            } headerAccessory: {
                if let log = log?.timelineEntry {
                    HeaderCapsuleButton(title: log.loggedDateText, systemImage: "list.bullet.rectangle") {
                        viewedLog = log
                    }
                    .accessibilityLabel("View Log")
                    .accessibilityValue(log.loggedDateText)
                }
            }
            .padding([.top, .leading, .trailing])
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var aiVersionRow: some View {
        if let aiVersion {
            versionRow(aiVersion, label: "AI Estimate", isSelected: isShowing(aiVersion)) {
                apply(aiVersion, isAIEstimate: true)
            }
        } else {
            versionRow(currentVersion, label: "AI Estimate", isSelected: true) {}
        }
    }

    private func versionRow(
        _ version: QuickLogVersion,
        label: LocalizedStringKey,
        isSelected: Bool,
        onSelect: @escaping () -> Void
    ) -> some View {
        let volumeML = isDrink ? Self.milliliters(version.quantity, unit: version.unit) : nil
        return MealRow(
            name: version.name,
            source: version.source,
            isCustomDefaultServing: false,
            customServingSize: "",
            servingSize: volumeML.map { volumeUnit.editableText(fromML: $0) } ?? version.quantity,
            servingSizeUnit: volumeML != nil ? volumeUnit.rawValue : version.unit,
            servingWeight: "",
            servingWeightUnit: "",
            servingUnits: portionUnitOptions,
            calorie: version.macros.calories,
            protein: version.macros.protein,
            carbs: version.macros.carbs,
            fat: version.macros.fat,
            fiber: version.macros.fiber
        ) {
            Image(systemName: "checkmark")
                .font(.chevron)
                .foregroundStyle(Color.accentColor)
                .opacity(isSelected ? 1 : 0)
                .accessibilityHidden(true)
        }
        .nameTag(label)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .combine)
        .accessibilityAction { onSelect() }
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func libraryRow(_ food: FoodItem, match: LibraryMatch) -> some View {
        MealRow(
            name: food.name,
            source: food.source?.source ?? "",
            isCustomDefaultServing: false,
            customServingSize: "",
            servingSize: EntryHelper.formatMacroField(match.quantity),
            servingSizeUnit: match.unit,
            servingWeight: "",
            servingWeightUnit: "",
            servingUnits: portionUnitOptions,
            calorie: EntryHelper.format(match.macros.calories.rounded()),
            protein: EntryHelper.formatMacroField(match.macros.protein),
            carbs: EntryHelper.formatMacroField(match.macros.carbs),
            fat: EntryHelper.formatMacroField(match.macros.fat),
            fiber: EntryHelper.formatMacroField(match.macros.fiber)
        ) {
            Image(systemName: "chevron.right")
                .font(.chevron)
                .foregroundStyle(Color.tertiaryText)
                .accessibilityHidden(true)
        }
        .nameTag("Library")
        .contentShape(Rectangle())
        .onTapGesture { openLibraryMatch(food, match: match) }
        .accessibilityElement(children: .combine)
        .accessibilityAction { openLibraryMatch(food, match: match) }
        .accessibilityAddTraits(.isButton)
    }

    private func suggestion(for itemID: UUID) -> LibrarySuggestion? {
        librarySuggestions.first { $0.itemID == itemID }
    }

    private func versions(for item: LogRecipeIngredient) -> (versions: [ItemVersion], selection: Int, isUnanswered: Bool) {
        if let history = ItemVersion.history(of: item, in: modelContext) {
            return (history, 1, false)
        }
        if item.ingredientItem == nil, !item.isUserProvided,
            let suggestion = allLibrarySuggestions.first(where: { $0.itemID == item.id })
        {
            var swapped = swappedItem(for: suggestion, replacing: item)
            swapped.id = item.id
            let label: LocalizedStringKey = suggestion.log == nil ? "Library" : "Your Log"
            let versions = [
                ItemVersion(label: "AI Estimate", item: item),
                ItemVersion(label: label, item: swapped, log: suggestion.log),
            ]
            return (versions, 0, self.suggestion(for: item.id) != nil)
        }
        return ([], 0, false)
    }

    private func saveEditedItem(_ item: LogRecipeIngredient) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) {
            items[index] = item
            refreshLibrarySuggestions()
            if item.ingredientItem == nil, !item.isUserProvided, let kept = suggestion(for: item.id) {
                dismissedLibraryMatches.insert(kept.id)
                refreshLibrarySuggestions()
            }
        }
    }

    private func removeItem(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { _ = items.remove(at: index) }
    }

    @ViewBuilder
    private var itemsCard: some View {
        if isItemsLog {
            Card("Items") {
                ReorderableRows(items: $items) { $item in
                    IngredientRowView(
                        draft: $item,
                        portionUnitOptions: portionUnitOptions,
                        shouldShowIngredientIcons: items.contains { $0.icon != nil },
                        onDelete: { removeItem(item.id) },
                        onTap: { if editingItem == nil { editingItem = item } },
                        suggestionTag: suggestion(for: item.id)?.tagTitle
                    )
                }

                Divider()
                    .padding(.horizontal, 16)

                ButtonRow(
                    icon: .customSymbol("book.pages"),
                    title: String(localized: "Add Item"),
                    topPadding: 16
                ) {
                    if editingItem == nil {
                        showsItemPicker = true
                    }
                }
            }
            .padding([.top, .leading, .trailing])
        }
    }

    @ViewBuilder
    private var estimateCard: some View {
        if let estimateSummary {
            Card("AI Estimate") {
                EstimateDetails(
                    userDescription: estimateSummary.userDescription,
                    photoCount: estimateSummary.photoCount,
                    issue: shownEstimateIssue,
                    assumptions: estimateSummary.assumptions + [libraryItemsLine].compactMap { $0 }
                )
            } headerAccessory: {
                if !isItemsLog, estimateSummary.isLowConfidence {
                    Text(EstimateTag.lowConfidence.title).tagStyle()
                }
            }
            .padding([.top, .leading, .trailing])
            .onChange(of: singleEstimateIssue, initial: true) { oldIssue, newIssue in
                if (oldIssue == nil) == (newIssue == nil) {
                    shownEstimateIssue = newIssue
                } else {
                    withAnimation(.snappy) { shownEstimateIssue = newIssue }
                }
            }
        }
    }

    private var sourceMenuOptions: [String] {
        var options = [""]
            + sourceOptions.visibleNames(keeping: sourceSelection).filter {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        if let estimated = estimateSummary?.source?.trimmingCharacters(in: .whitespacesAndNewlines),
            !estimated.isEmpty, !options.contains(estimated)
        {
            options.append(estimated)
        }
        return options
    }

    private var detailsCard: some View {
        Card {
            RowGroup(.divider) {
                DropdownPillRow(
                    title: "Source",
                    options: sourceMenuOptions,
                    selection: $sourceSelection
                )

                DropdownPillRow(
                    title: "Category",
                    options: [""]
                        + categoryOptions.visibleNames(keeping: categorySelection).filter {
                            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        },
                    selection: $categorySelection
                )

                DateTimePillRow(
                    title: "Date & Time",
                    dateSelection: $date,
                    timeSelection: $time
                )

                LocationRow(
                    selection: $locationSelection,
                    photos: selectedPhotos,
                    logDate: date
                )
            }
        }
        .padding([.top, .leading, .trailing])
    }

    private var formContent: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Text("quick_log_description")
                        .font(.subtitle)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                        .padding(.bottom, 4)
                        .multilineTextAlignment(.center)

                    nameAndPortionCard

                    macrosFromCard

                    itemsCard

                    macrosCard

                    estimateCard

                    detailsCard

                    NotesCard(
                        pinnedNote: .constant(""),
                        logNote: $newNote,
                        allowsPinning: false
                    )
                    .padding([.top, .leading, .trailing])

                    PhotoPickerCard(
                        images: $selectedPhotos,
                        isLoading: $isLoadingPhotos,
                        onUseTime: usePhotoTime,
                        onUseLocation: usePhotoLocation,
                        entryDate: date,
                        entryTime: time,
                        entryLocation: locationSelection.resolvedLocation,
                        onPickerItemsChange: { pickerItems = $0 },
                        onCameraCaptureChange: { pendingCameraCapture = $0 },
                        onCoverChange: { isPhotoCoverShown = $0 }
                    )

                    Spacer()
                }
                .animation(.snappy, value: scaleMultiplier != nil)
            }
            .safeAreaBar(edge: .top) {
                Card {
                    MealRow(
                        name: trimmedName.isEmpty ? String(localized: "New Food") : name,
                        source: sourceSelection,
                        isCustomDefaultServing: false,
                        customServingSize: "",
                        servingSize: portionQuantity,
                        servingSizeUnit: resolvedUnit,
                        servingWeight: "",
                        servingWeightUnit: "",
                        servingUnits: portionUnitOptions,
                        calorie: calorie,
                        protein: protein,
                        carbs: carbs,
                        fat: fat,
                        fiber: fiber
                    )
                    .drink(headerDrinkInfo)
                    .nameLineLimit(3)
                }
                .padding([.leading, .trailing])
                .padding(.bottom, 24)
            }
            .withCustomKeyboardToolbar()
            .navigationTitle("Quick Log")
            .navigationSubtitle(saveSubtitle)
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

                ToolbarItemGroup(placement: .automatic) {
                    Menu {
                        Section {
                            ForEach(QuickLogSaveOption.allCases) { option in
                                Toggle(isOn: $saveOption.selects(option)) {
                                    Text(option.rawValue)
                                    if isItemsLog, option == .addToLibrary {
                                        Text(manualOverride ? "Saves the meal as one food" : "Adds the meal as a recipe")
                                    }
                                }
                            }
                        }

                        if !isItemsLog {
                            Section {
                                Toggle(isOn: drinkModeBinding.selects(false)) {
                                    Text("Log as Food")
                                }
                                Toggle(isOn: drinkModeBinding.selects(true)) {
                                    Text("Log as Drink")
                                }
                            }
                        }

                        if saveOption == .addToLibrary, !earlierLogs.isEmpty {
                            Section {
                                Toggle(isOn: $linksEarlierLogs) {
                                    Text("Link Other Logs")
                                    Text(LibrarylessLogMatcher.matchCountText(earlierLogs.count))
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.primary)
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        attemptSave()
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(.primary)
                    }
                    .tint(Color.accentColor)
                    .buttonStyle(.glassProminent)
                    .disabled(!canLog)
                    .savePromptPopover(
                        $savePrompt,
                        dismissesScreen: rootDismiss != nil || !isPushedView
                    )
                }
            }
        }
    }

    private var form: some View {
        formContent
            .task(id: matchKey) {
                let options = "\(saveOption.rawValue)|\(savesAsRecipe)"
                if options == lastMatchOptions {
                    guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                }
                earlierLogs = findEarlierLogs()
                lastMatchOptions = options
            }
            .environment(focusManager)
            .sheet(isPresented: $showsItemPicker) {
                IngredientSelectionView(
                    inRecipeIDs: Set(items.compactMap(\.ingredientItem?.id)),
                    title: String(localized: "Add Item"),
                    onAddCustomItem: { item in
                        withAnimation(.snappy) { items.append(item) }
                    }
                ) { foods in
                    withAnimation(.snappy) {
                        items.append(contentsOf: foods.map(LogRecipeIngredient.init(item:)))
                    }
                }
            }
            .navigationDestination(item: $libraryHandoff) { handoff in
                let flow = LogEntryFlow(
                    parentDraftID: parentDraftID ?? draftID,
                    subtitle: handoff.subtitle,
                    onLogged: {
                        didFinishLogging = true
                        onLogged?()
                    },
                    onLeave: { shared, kind in
                        date = shared.timestamp
                        time = shared.timestamp
                        locationSelection = shared.location
                        newNote = shared.note
                        selectedPhotos = shared.photos
                        BuiltInCatalog.discardIfUnused(handoff.food, in: modelContext)
                        if kind == .dismiss {
                            handleClose(.dismiss, force: true)
                        }
                    }
                )
                if handoff.food.type == .recipe {
                    LogRecipeView(recipe: handoff.food, isPushedView: true, prefill: handoff.prefill, flow: flow)
                } else {
                    LogEntryView(food: handoff.food, isPushedView: true, prefill: handoff.prefill, flow: flow)
                }
            }
            .sheet(item: $viewedLog) { log in
                NavigationStack {
                    LoggedEntryDetailView(
                        entry: log,
                        isPushedView: false,
                        allowsEditing: false,
                        showsActionsAndLinks: false
                    )
                }
                .environment(\.tabBarHeight, 0)
            }
            .sheet(item: $editingItem) { item in
                let choice = versions(for: item)
                CustomItemView(
                    editing: item,
                    volumeUnit: volumeUnit,
                    versions: choice.versions,
                    selection: choice.selection,
                    isUnanswered: choice.isUnanswered,
                    onSave: saveEditedItem
                )
            }
            .onChange(of: librarySuggestionInputs) { refreshLibrarySuggestions() }
            .onChange(of: sourceSelection) { refreshLibrarySuggestions() }
            .onChange(of: items) { recomputeItemMacros() }
            .onChange(of: portionQuantity) { recomputeItemMacros() }
            .onChange(of: manualOverride) { recomputeItemMacros() }
            .onAppear {
                if initialDraftState == nil {
                    showPreferredVolumeUnit()
                    relinkLibraryItems()
                    loadLibraryCandidates()
                    initialDraftState = draftState
                    initialPhotoData = selectedPhotos.map(\.originalData)
                    initialLocation = locationSelection
                }
                loadLibraryCandidates()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background && !didFinishLogging {
                    autoSaveDraft()
                }
            }
            .onLeave(withKind: { handleClose($0) })
            .onDisappear { handleClose() }
            .onDraftDeleted(id: draftID, isEnabled: isResumedDraft) {
                guard !didFinishLogging else { return }
                didFinishLogging = true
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
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: LoggedEntry.self,
            EntrySource.self,
            CategorySource.self,
            ServingSizeUnit.self,
            EntryDraft.self,
            configurations: config
        )
        container.mainContext.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 1))
        container.mainContext.insert(ServingSizeUnit(unit: "bowl", displayOrder: 2))

        return QuickLogView()
            .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}

#Preview("Macros From") {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: LoggedEntry.self,
            FoodItem.self,
            EntrySource.self,
            CategorySource.self,
            ServingSizeUnit.self,
            EntryDraft.self,
            configurations: config
        )
        let context = container.mainContext
        let packet = ServingSizeUnit(unit: "packet", pluralVariant: "packets", displayOrder: 1)
        context.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 0))
        context.insert(packet)
        let maggi = FoodItem(
            name: "Maggi Masala Noodles",
            servingSize: 1,
            servingUnit: packet,
            servingWeight: 70,
            servingWeightUnit: "g",
            isAIEstimated: false,
            calories: 310,
            protein: 7,
            carbs: 44,
            fat: 12,
            fiber: 2,
            isCustomDefaultServing: false
        )
        context.insert(maggi)

        let estimate = MealEstimate(
            notFood: false,
            name: "Maggi Noodles",
            items: [
                EstimatedItem(
                    name: "Maggi noodles", isDrink: false, containerMl: 0, fillFraction: 0, iceFraction: 0,
                    serving: "1 packet (70 g)", servingGrams: 70, eatenGrams: nil, servings: 2,
                    caloriesPerServing: 350, proteinPerServing: 8, carbsPerServing: 48, fatPerServing: 14,
                    fiberPerServing: 2, caffeineMgPerServing: 0, abvPercent: 0, confidence: .medium
                ),
            ],
            assumptions: ["Two packets, as described."]
        )

        return QuickLogView(
            estimate: QuickLogEstimate(estimate: estimate, description: "2 packets of maggi")
        )
        .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}

#Preview("Drink Mode") {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: LoggedEntry.self,
            FoodItem.self,
            EntrySource.self,
            CategorySource.self,
            ServingSizeUnit.self,
            EntryDraft.self,
            configurations: config
        )
        container.mainContext.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 0))

        let estimate = MealEstimate(
            notFood: false,
            name: "Margarita",
            items: [
                EstimatedItem(
                    name: "Margarita", isDrink: false, containerMl: 0, fillFraction: 0, iceFraction: 0,
                    serving: "1 margarita (150 ml)", servingGrams: 150, eatenGrams: nil, servings: 1,
                    caloriesPerServing: 210, proteinPerServing: 0, carbsPerServing: 16, fatPerServing: 0,
                    fiberPerServing: 0, caffeineMgPerServing: 0, abvPercent: 0, confidence: .medium
                ),
            ],
            assumptions: ["Classic margarita on the rocks."]
        )

        return QuickLogView(
            estimate: QuickLogEstimate(estimate: estimate, description: "margarita", isDrink: true)
        )
        .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}

#Preview("AI Estimate") {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: LoggedEntry.self,
            FoodItem.self,
            EntrySource.self,
            CategorySource.self,
            ServingSizeUnit.self,
            EntryDraft.self,
            configurations: config
        )
        container.mainContext.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 1))

        let estimate = MealEstimate(
            notFood: false,
            name: "Chicken Burrito Bowl",
            items: [
                EstimatedItem(
                    name: "Double Chipotle Adobo Chicken", isDrink: false, containerMl: 0, fillFraction: 0, iceFraction: 0,
                    serving: "4 oz (113 g)", servingGrams: 113, eatenGrams: nil, servings: 2,
                    caloriesPerServing: 180, proteinPerServing: 32, carbsPerServing: 0, fatPerServing: 7,
                    fiberPerServing: 0, caffeineMgPerServing: 0, abvPercent: 0, confidence: .medium
                ),
                EstimatedItem(
                    name: "White rice", isDrink: false, containerMl: 0, fillFraction: 0, iceFraction: 0,
                    serving: "4 oz (113 g)", servingGrams: 113, eatenGrams: nil, servings: 1,
                    caloriesPerServing: 210, proteinPerServing: 4, carbsPerServing: 40, fatPerServing: 4,
                    fiberPerServing: 1, caffeineMgPerServing: 0, abvPercent: 0, confidence: .low
                ),
                EstimatedItem(
                    name: "Black beans", isDrink: false, containerMl: 0, fillFraction: 0, iceFraction: 0,
                    serving: "4 oz (113 g)", servingGrams: 113, eatenGrams: nil, servings: 1,
                    caloriesPerServing: 130, proteinPerServing: 8, carbsPerServing: 22, fatPerServing: 1.5,
                    fiberPerServing: 7, caffeineMgPerServing: 0, abvPercent: 0, confidence: .medium
                ),
            ],
            assumptions: [
                "Double chicken, as described.",
                "Standard Chipotle portions for rice and beans.",
            ]
        )

        return QuickLogView(
            estimate: QuickLogEstimate(
                estimate: estimate,
                description: "Chipotle bowl with double chicken, white rice, black beans"
            )
        )
            .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}
