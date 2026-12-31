//
//  EntryDraftState.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-09-28.
//

import Foundation


struct DraftMacroValues: Codable, Equatable {
    var calories: String
    var protein: String
    var carbs: String
    var fat: String
    var fiber: String
}

struct DraftScaleBase: Codable, Equatable {
    var macros: DraftMacroValues
    var quantity: String
    var unit: String
}

// Logs keep these for good, as AIOriginal. A new field has to be optional, or older ones stop decoding and
// their AI version silently disappears.
struct DraftIngredientSnapshot: Codable, Equatable {
    var foodItemID: UUID?
    var name: String

    var quantity: String
    var unit: String

    var baseServingSize: Double
    var baseServingUnitName: String?
    var baseServingWeight: Double?
    var baseServingWeightUnit: String

    var baseCalories: Double
    var baseProtein: Double
    var baseCarbs: Double
    var baseFat: Double
    var baseFiber: Double

    var estimateTag: EstimateTag? = nil
    var replacedEstimate: [DraftIngredientSnapshot]? = nil
    var isUserProvided: Bool? = nil
    var isFromEarlierLog: Bool? = nil
    var earlierLogID: UUID? = nil
    var wasLibraryFood: Bool? = nil
    var drink: DrinkAmounts? = nil
    var seedKey: String? = nil
}

struct AIOriginal: Codable, Equatable, Sendable {
    var estimate: DraftIngredientSnapshot
    var isFromEarlierLog: Bool? = nil
    var earlierLogID: UUID? = nil
    var isFromLibrary: Bool? = nil

    func scaled(by factor: Double) -> AIOriginal {
        var original = self
        original.estimate = estimate.scaled(by: factor)
        return original
    }
}

extension DraftIngredientSnapshot {
    func scaled(by factor: Double) -> DraftIngredientSnapshot {
        guard !EntryHelper.isUnscaled(factor), let amount = Double(quantity) else { return self }
        var snapshot = self
        snapshot.quantity = EntryHelper.format(amount * factor)
        return snapshot
    }

    init(_ ingredient: LogRecipeIngredient) {
        self.foodItemID = ingredient.ingredientItem?.id
        self.name = ingredient.name
        self.quantity = ingredient.quantity
        self.unit = ingredient.unit
        self.baseServingSize = ingredient.baseServingSize
        self.baseServingUnitName = ingredient.baseServingUnitName
        self.baseServingWeight = ingredient.baseServingWeight
        self.baseServingWeightUnit = ingredient.baseServingWeightUnit
        self.baseCalories = ingredient.baseCalories
        self.baseProtein = ingredient.baseProtein
        self.baseCarbs = ingredient.baseCarbs
        self.baseFat = ingredient.baseFat
        self.baseFiber = ingredient.baseFiber
        self.estimateTag = ingredient.estimateTag
        self.replacedEstimate = ingredient.replacedEstimate.map { [$0] }
        self.isUserProvided = ingredient.isUserProvided ? true : nil
        self.isFromEarlierLog = ingredient.isFromEarlierLog ? true : nil
        self.earlierLogID = ingredient.earlierLogID
        self.wasLibraryFood = ingredient.wasLibraryFood ? true : nil
        self.drink = ingredient.baseDrink
        self.seedKey = ingredient.ingredientItem?.seedKey
    }

    init(_ ingredient: DraftRecipeIngredient) {
        self.foodItemID = ingredient.item?.id
        self.name = ingredient.name
        self.quantity = ingredient.quantity
        self.unit = ingredient.unit
        self.baseServingSize = ingredient.baseServingSize
        self.baseServingUnitName = ingredient.baseServingUnitName
        self.baseServingWeight = ingredient.baseServingWeight
        self.baseServingWeightUnit = ingredient.baseServingWeightUnit
        self.baseCalories = ingredient.baseCalories
        self.baseProtein = ingredient.baseProtein
        self.baseCarbs = ingredient.baseCarbs
        self.baseFat = ingredient.baseFat
        self.baseFiber = ingredient.baseFiber
        self.drink = ingredient.baseDrink
    }
}

extension LogRecipeIngredient {
    init(snapshot: DraftIngredientSnapshot, item: FoodItem?) {
        self.name = snapshot.name
        self.quantity = snapshot.quantity
        self.unit = snapshot.unit
        self.baseServingSize = snapshot.baseServingSize
        self.baseServingUnitName = snapshot.baseServingUnitName
        self.baseServingWeight = snapshot.baseServingWeight
        self.baseServingWeightUnit = snapshot.baseServingWeightUnit
        self.baseCalories = snapshot.baseCalories
        self.baseProtein = snapshot.baseProtein
        self.baseCarbs = snapshot.baseCarbs
        self.baseFat = snapshot.baseFat
        self.baseFiber = snapshot.baseFiber
        self.icon = item?.type.appSymbol.rawValue
        self.ingredientItem = item
        self.estimateTag = snapshot.estimateTag
        self.replacedEstimate = snapshot.replacedEstimate?.first
        self.isUserProvided = snapshot.isUserProvided ?? false
        self.isFromEarlierLog = snapshot.isFromEarlierLog ?? false
        self.earlierLogID = snapshot.earlierLogID
        self.wasLibraryFood = snapshot.wasLibraryFood ?? false
        self.baseDrink = snapshot.drink
    }
}

struct DraftNoteState: Codable, Equatable {
    var stickyNote: String
    var newNote: String
    var pinnedBase: String? = nil
}

struct LogEntryDraftState: Codable, Equatable {
    var name: String

    var sourceSelection: String
    var categorySelection: String
    var foodGroupSelection: String

    var date: Date
    var time: Date
    var location: EntryLocation?
    var usesCurrentLocation: Bool?

    var portionQuantity: String
    var portionUnitSelection: String

    var macros: DraftMacroValues
    var dynamicMacros: DraftMacroValues
    var manualOverrideToggle: Bool
    var caffeine: String? = nil
    var abv: String? = nil
    var pendingSizes: [PendingDrinkSize]? = nil

    var notes: DraftNoteState

    var saveOptionRawValue: String
    var isAIEstimated: Bool? = nil
    var sourceLogID: UUID? = nil
    var linksEarlierLogs: Bool? = nil
    var scaleBase: DraftScaleBase? = nil
    var estimateSummary: EstimateSummary? = nil
    var items: [DraftIngredientSnapshot]? = nil
    var dismissedLibraryMatches: [String]? = nil
    var isDrink: Bool? = nil
}

struct AIEstimateDraftState: Codable, Equatable {
    var description: String
    var startedAt: Date
    var estimate: MealEstimate?
    var location: EntryLocation?
    var estimateInput: AIEstimateInput?
    var quickLog: LogEntryDraftState?
    var carriedNote: String?
    var previous: AIEstimatePrevious? = nil
    var route: AIEstimateRoute? = nil
    var routedState: Data? = nil
    var isDrink: Bool? = nil
    var promptVersion: String? = nil
}

struct AIEstimatePrevious: Codable, Equatable {
    var estimate: MealEstimate
    var estimateInput: AIEstimateInput
    var quickLog: LogEntryDraftState?
    var route: AIEstimateRoute? = nil
    var routedState: Data? = nil
    var isDrink: Bool? = nil
    var promptVersion: String? = nil
}

extension AIEstimateDraftState {
    mutating func restorePrevious() {
        guard let previous else { return }
        estimate = previous.estimate
        estimateInput = previous.estimateInput
        quickLog = previous.quickLog
        route = previous.route
        routedState = previous.routedState
        isDrink = previous.isDrink
        promptVersion = previous.promptVersion
        self.previous = nil
    }

    var displayName: String {
        struct RoutedName: Decodable { var name: String }
        let routedName = routedState
            .flatMap { try? JSONDecoder().decode(RoutedName.self, from: $0) }?
            .name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let editedName = quickLog?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = route == nil ? editedName : routedName
        return name.isEmpty ? estimate?.name ?? "" : name
    }
}

struct AIEstimateInput: Codable, Equatable {
    var description: String
    var photoKeys: [Int]

    static func == (lhs: AIEstimateInput, rhs: AIEstimateInput) -> Bool {
        lhs.photoKeys == rhs.photoKeys && lhs.matchKey == rhs.matchKey
    }

    private var matchKey: String {
        description
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }
}

extension AIEstimateDraftState {
    var descriptionPreview: String {
        description
            .split(whereSeparator: \.isNewline)
            .map { line in
                line.replacing(/^\s*(?:[-*•–]|\d+[.)])\s*/, with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
            .replacing(#/([:;,.]), /#, with: { "\($0.1) " })
            .replacing(/\s+/, with: " ")
    }
}

struct LogRecipeDraftState: Codable, Equatable {
    var name: String

    var sourceSelection: String
    var categorySelection: String

    var date: Date
    var time: Date
    var location: EntryLocation?
    var usesCurrentLocation: Bool?

    var portionQuantity: String
    var portionUnitSelection: String

    var ingredients: [DraftIngredientSnapshot]

    var notes: DraftNoteState

    var saveOptionRawValue: String
}

struct AddEntryDraftState: Codable, Equatable {
    var name: String
    var source: String
    var category: String
    var foodGroup: String

    var servingSize: String
    var servingSizeUnit: String
    var servingWeight: String
    var servingWeightUnit: String

    var isAIEstimated: Bool

    var macros: DraftMacroValues

    var isCustomDefaultServing: Bool
    var customServingSize: String

    var stickyNote: String

    var defaultLocation: EntryLocation? = nil

    var drink: DrinkFormState? = nil

    var aiDescription: String? = nil
    var aiAssumptions: [String]? = nil

    var labelScanNotes: [String]? = nil
    var labelScanFellBack: Bool? = nil

    var labelScanUnitPlurals: [String: String]? = nil

    static let empty = AddEntryDraftState(
        name: "",
        source: "",
        category: "",
        foodGroup: "",
        servingSize: "1",
        servingSizeUnit: "serving",
        servingWeight: "",
        servingWeightUnit: "g",
        isAIEstimated: false,
        macros: DraftMacroValues(
            calories: "",
            protein: "",
            carbs: "",
            fat: "",
            fiber: ""
        ),
        isCustomDefaultServing: false,
        customServingSize: "1",
        stickyNote: ""
    )
}

struct AddRecipeDraftState: Codable, Equatable {
    var name: String
    var source: String
    var category: String

    var servingSize: String
    var servingSizeUnit: String
    var servingWeight: String
    var servingWeightUnit: String

    var isCustomDefaultServing: Bool
    var customServingSize: String

    var ingredients: [DraftIngredientSnapshot]

    var stickyNote: String

    var defaultLocation: EntryLocation? = nil

    var isAIEstimated: Bool? = nil
    var aiDescription: String? = nil
    var aiAssumptions: [String]? = nil

    func withAIDetails(isEstimated: Bool, description: String?, assumptions: [String]) -> AddRecipeDraftState {
        var state = self
        state.isAIEstimated = isEstimated ? true : nil
        state.aiDescription = isEstimated ? description : nil
        state.aiAssumptions = isEstimated && !assumptions.isEmpty ? assumptions : nil
        return state
    }

    static let empty = AddRecipeDraftState(
        name: "",
        source: "",
        category: "",
        servingSize: "1",
        servingSizeUnit: "serving",
        servingWeight: "",
        servingWeightUnit: "g",
        isCustomDefaultServing: false,
        customServingSize: "1",
        ingredients: [],
        stickyNote: ""
    )
}

// Blanks take the filled-in value, so clearing a copied field doesn't count as typing one.
extension AddEntryDraftState {
    func fillingBlanks(from filled: AddEntryDraftState) -> AddEntryDraftState {
        var state = self
        let fields: [WritableKeyPath<AddEntryDraftState, String>] = [
            \.source, \.category, \.foodGroup, \.servingSize, \.servingWeight, \.customServingSize,
            \.macros.calories, \.macros.protein, \.macros.carbs, \.macros.fat, \.macros.fiber,
        ]
        for field in fields where state[keyPath: field].isBlank {
            state[keyPath: field] = filled[keyPath: field]
        }
        guard let filledDrink = filled.drink else { return state }
        guard var drink = state.drink else {
            state.drink = filledDrink
            return state
        }
        if drink.volume.isBlank { drink.exactVolumeML = filledDrink.exactVolumeML }
        if drink.abv.isBlank { drink.isCustomABV = filledDrink.isCustomABV }
        for field in [\DrinkFormState.volume, \.servingName, \.caffeine, \.abv, \.hydrationPercent]
        where drink[keyPath: field].isBlank {
            drink[keyPath: field] = filledDrink[keyPath: field]
        }
        state.drink = drink
        return state
    }
}

extension AddRecipeDraftState {
    func fillingBlanks(from filled: AddRecipeDraftState) -> AddRecipeDraftState {
        var state = self
        for field in [\AddRecipeDraftState.source, \.category, \.servingSize, \.servingWeight, \.customServingSize]
        where state[keyPath: field].isBlank {
            state[keyPath: field] = filled[keyPath: field]
        }
        if state.ingredients.isEmpty { state.ingredients = filled.ingredients }
        return state
    }
}

extension String {
    fileprivate var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
