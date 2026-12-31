//
//  CustomItemView.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/28/26.
//

import SwiftData
import SwiftUI

struct ItemVersion: Identifiable {
    let id = UUID()
    var label: LocalizedStringKey
    var item: LogRecipeIngredient
    var log: LoggedEntry?

    var source: String {
        (log?.timelineEntry.source ?? item.ingredientItem?.source)?.source ?? ""
    }

    static func history(of item: LogRecipeIngredient, in context: ModelContext) -> [ItemVersion]? {
        guard let replaced = item.replacedEstimate else { return nil }
        var estimate = LogRecipeIngredient(snapshot: replaced, item: nil)
        estimate.id = item.id
        let label: LocalizedStringKey =
            item.ingredientItem != nil
            ? "Library"
            : item.wasLibraryFood ? "Deleted Food" : item.isFromEarlierLog ? "Your Log" : "Your Numbers"
        return [
            ItemVersion(label: "AI Estimate", item: estimate),
            ItemVersion(label: label, item: item, log: earlierLog(of: item, in: context)),
        ]
    }

    private static func earlierLog(of item: LogRecipeIngredient, in context: ModelContext) -> LoggedEntry? {
        guard item.isFromEarlierLog, let id = item.earlierLogID else { return nil }
        var descriptor = FetchDescriptor<LoggedEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

extension LogRecipeIngredient {
    var drinkAmountsForEditing: DrinkAmounts? {
        guard let food = ingredientItem else { return activeDrink }
        guard food.type == .drink else { return nil }
        return DrinkAmounts(food: food, multiplier: activeMultiplier)
    }

    func withDrinkDetails(caffeine: Double, abv: Double) -> LogRecipeIngredient {
        guard ingredientItem == nil, let drink = activeDrink, activeMultiplier > 0 else { return self }
        var item = self
        let volume = unit == "ml" ? Double(quantity) ?? drink.volumeML : drink.volumeML
        let updated = DrinkAmounts(
            volumeML: volume,
            hydrationML: drink.volumeML > 0 ? drink.hydrationML * volume / drink.volumeML : volume,
            caffeineMg: caffeine,
            alcoholGrams: volume * abv / 100 * DrinkAmounts.ethanolDensity
        )
        item.baseDrink = updated.scaled(by: 1 / activeMultiplier)
        return item
    }

    static func libraryLine(for items: [LogRecipeIngredient]) -> String? {
        let names = items.filter { $0.replacedEstimate != nil && ($0.ingredientItem != nil || $0.wasLibraryFood) }
            .map(\.name)
        guard !names.isEmpty else { return nil }
        return String(localized: "From your Library: \(names.formatted(.list(type: .and)))")
    }
}

struct CustomItemView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.volumeUnit) private var environmentVolumeUnit
    @Query(sort: \ServingSizeUnit.displayOrder) private var portionUnitOptions: [ServingSizeUnit]

    private let isEditing: Bool
    private let volumeUnit: VolumeUnit
    private let onAdd: (LogRecipeIngredient) -> Void
    private let initialVersions: [ItemVersion]
    private let initialSelection: Int
    private let isUnanswered: Bool

    @State private var versions: [ItemVersion]
    @State private var selection: Int
    @State private var baseFields: Fields

    @State private var name: String
    @State private var quantity: String
    @State private var unit: String
    @State private var calories: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var fiber: String
    @State private var caffeine: String
    @State private var abv: String
    @State private var contentHeight: CGFloat?
    @State private var chromeHeight: CGFloat = 0
    @State private var savePrompt: SavePromptStep?
    @State private var viewedLog: LoggedEntry?
    @State private var viewedFood: FoodItem?

    private struct Fields: Equatable {
        var name = ""
        var quantity = "1"
        var unit = "serving"
        var calories = ""
        var protein = ""
        var carbs = ""
        var fat = ""
        var fiber = ""
        var caffeine = ""
        var abv = ""

        init() {}

        init(_ item: LogRecipeIngredient, volumeUnit: VolumeUnit) {
            name = item.name
            quantity = item.displayedQuantity(in: volumeUnit)
            unit = item.displayedUnit(in: volumeUnit)
            calories = EntryHelper.format(item.activeCalories.rounded())
            protein = EntryHelper.formatMacroField(item.activeProtein)
            carbs = EntryHelper.formatMacroField(item.activeCarbs)
            fat = EntryHelper.formatMacroField(item.activeFat)
            fiber = EntryHelper.formatMacroField(item.activeFiber)
            if let drink = item.drinkAmountsForEditing {
                caffeine = drink.caffeineMg > 0 ? EntryHelper.format(drink.caffeineMg.rounded()) : ""
                abv = drink.abv.map { EntryHelper.formatMacroField($0) } ?? ""
            }
        }
    }

    init(onAdd: @escaping (LogRecipeIngredient) -> Void) {
        self.init(versions: [], selection: 0, isUnanswered: false, volumeUnit: .milliliters, onAdd: onAdd)
    }

    init(
        editing item: LogRecipeIngredient,
        volumeUnit: VolumeUnit,
        versions: [ItemVersion] = [],
        selection: Int = 0,
        isUnanswered: Bool = false,
        onSave: @escaping (LogRecipeIngredient) -> Void
    ) {
        let versions = versions.isEmpty ? [ItemVersion(label: "", item: item)] : versions
        self.init(
            versions: versions,
            selection: min(max(selection, 0), versions.count - 1),
            isUnanswered: isUnanswered && versions.count > 1,
            volumeUnit: volumeUnit,
            onAdd: onSave
        )
    }

    private init(
        versions: [ItemVersion],
        selection: Int,
        isUnanswered: Bool,
        volumeUnit: VolumeUnit,
        onAdd: @escaping (LogRecipeIngredient) -> Void
    ) {
        let fields = versions.isEmpty ? Fields() : Fields(versions[selection].item, volumeUnit: volumeUnit)
        self.isEditing = !versions.isEmpty
        self.volumeUnit = volumeUnit
        self.onAdd = onAdd
        self.initialVersions = versions
        self.initialSelection = selection
        self.isUnanswered = isUnanswered
        _versions = State(initialValue: versions)
        _selection = State(initialValue: selection)
        _baseFields = State(initialValue: fields)
        _name = State(initialValue: fields.name)
        _quantity = State(initialValue: fields.quantity)
        _unit = State(initialValue: fields.unit)
        _calories = State(initialValue: fields.calories)
        _protein = State(initialValue: fields.protein)
        _carbs = State(initialValue: fields.carbs)
        _fat = State(initialValue: fields.fat)
        _fiber = State(initialValue: fields.fiber)
        _caffeine = State(initialValue: fields.caffeine)
        _abv = State(initialValue: fields.abv)
    }

    private var editingItem: LogRecipeIngredient? {
        isEditing ? versions[selection].item : nil
    }

    private var isLibrarySelected: Bool {
        editingItem?.ingredientItem != nil
    }

    private func select(_ index: Int) {
        guard index != selection else { return }
        selection = index
        guard versions[index].item.ingredientItem == nil else { return }
        let fields = Fields(versions[index].item, volumeUnit: volumeUnit)
        baseFields = fields
        name = fields.name
        quantity = fields.quantity
        unit = fields.unit
        calories = fields.calories
        protein = fields.protein
        carbs = fields.carbs
        fat = fields.fat
        fiber = fields.fiber
        caffeine = fields.caffeine
        abv = fields.abv
    }

    private var currentFields: Fields {
        var fields = Fields()
        fields.name = name
        fields.quantity = quantity
        fields.unit = unit
        fields.calories = calories
        fields.protein = protein
        fields.carbs = carbs
        fields.fat = fat
        fields.fiber = fiber
        fields.caffeine = caffeine
        fields.abv = abv
        return fields
    }

    private var showsDrinkRows: Bool {
        editingItem?.drinkAmountsForEditing != nil
    }

    private var activeVolumeUnit: VolumeUnit {
        isEditing ? volumeUnit : environmentVolumeUnit
    }

    private var usesFluidOunces: Bool {
        activeVolumeUnit == .fluidOunces
    }

    private var unitOptions: [String] {
        var options = editingItem?.unitOptions(in: activeVolumeUnit) ?? []
        let volumeOption = usesFluidOunces ? VolumeUnit.fluidOunces.rawValue : VolumeUnit.milliliters.rawValue
        for extra in portionUnitOptions.map(\.unit) + ["g", volumeOption]
        where !options.contains(extra) && !(usesFluidOunces && extra == VolumeUnit.milliliters.rawValue) {
            options.append(extra)
        }
        return options
    }

    private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasUnchangedFields: Bool {
        isLibrarySelected || currentFields == baseFields
    }

    private var canAdd: Bool {
        guard isEditing else { return !trimmedName.isEmpty && Self.number(quantity) > 0 }
        if isLibrarySelected {
            return isUnanswered || selection != initialSelection
                || versions[selection].item != initialVersions[selection].item
        }
        guard !trimmedName.isEmpty, Self.number(quantity) > 0 else { return false }
        return isUnanswered || selection != initialSelection || currentFields != baseFields
    }

    private var isFluidOuncesSelected: Bool {
        usesFluidOunces && unit == VolumeUnit.fluidOunces.rawValue
    }

    private var millilitersText: String {
        EntryHelper.format(VolumeUnit.fluidOunces.milliliters(from: Self.number(quantity)))
    }

    private func finish(_ item: LogRecipeIngredient) {
        onAdd(item)
        if isEditing {
            dismiss()
        }
    }

    private func attemptAdd() {
        let item = makeItem()
        if isEditing, hasUnchangedFields {
            finish(item)
            return
        }
        let values = MacroSanityCheck.Values(
            calories: item.activeCalories,
            protein: item.activeProtein,
            carbs: item.activeCarbs,
            fat: item.activeFat,
            fiber: item.activeFiber,
            weight: item.activeWeight,
            weightUnit: item.baseServingWeightUnit
        )
        if let issue = MacroSanityCheck.issue(for: values) {
            savePrompt = .macroCheck(
                issue,
                confirmTitle: isEditing ? "Save Anyway" : "Add Anyway",
                onConfirm: { finish(item) }
            )
        } else {
            finish(item)
        }
    }

    private func makeItem() -> LogRecipeIngredient {
        let resolvedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "serving" : unit
        let macros = MacroTotals(
            calories: Self.number(calories),
            protein: Self.number(protein),
            carbs: Self.number(carbs),
            fat: Self.number(fat),
            fiber: Self.number(fiber)
        )
        if let editingItem {
            if hasUnchangedFields { return editingItem }
            let edited = edit(editingItem, unit: resolvedUnit, macros: macros)
            guard showsDrinkRows else { return edited }
            return edited.withDrinkDetails(caffeine: Self.number(caffeine), abv: Self.number(abv))
        }
        guard isFluidOuncesSelected else {
            return LogRecipeIngredient(
                customName: trimmedName,
                quantity: Self.number(quantity),
                unit: resolvedUnit,
                macros: macros
            )
        }
        let milliliters = millilitersText
        var item = LogRecipeIngredient(
            customName: trimmedName,
            quantity: Double(milliliters) ?? 0,
            unit: VolumeUnit.milliliters.rawValue,
            macros: macros
        )
        item.quantity = milliliters
        item.fluidOuncesText = quantity
        return item
    }

    private func edit(_ item: LogRecipeIngredient, unit: String, macros: MacroTotals) -> LogRecipeIngredient {
        let edit = { (quantity: String, unit: String, fluidOuncesText: String?) in
            item.edited(
                name: trimmedName,
                quantity: quantity,
                unit: unit,
                macros: macros,
                fluidOuncesText: fluidOuncesText
            )
        }
        if quantity == baseFields.quantity, unit == baseFields.unit {
            return edit(item.quantity, item.unit, item.fluidOuncesText)
        }
        if isFluidOuncesSelected {
            let storedUnit =
                item.showsFluidOunces(in: volumeUnit) ? item.baseServingWeightUnit : VolumeUnit.milliliters.rawValue
            return edit(millilitersText, storedUnit, quantity)
        }
        return edit(EntryHelper.formatMacroField(Self.number(quantity)), unit, nil)
    }

    var body: some View {
        if isEditing {
            NavigationStack {
                form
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
            .sheet(item: $viewedFood) { food in
                NavigationStack {
                    FoodDetailView(food: food, isPushedView: false, isReadOnly: true)
                }
                .environment(\.tabBarHeight, 0)
            }
        } else {
            form
        }
    }

    private var form: some View {
        content
            .withCustomKeyboardToolbar()
            .navigationTitle(isEditing ? "Edit Item" : "Custom Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: attemptAdd) {
                        Image(systemName: "checkmark")
                    }
                    .accessibilityLabel(isEditing ? "Save Item" : "Add Item")
                    .disabled(!canAdd)
                    .tint(Color.accentColor)
                    .buttonStyle(.glassProminent)
                    .savePromptPopover($savePrompt, dismissesScreen: true)
                }
            }
    }

    private var libraryItem: LogRecipeIngredient? {
        isLibrarySelected ? editingItem : nil
    }

    private func value(_ text: Binding<String>, library: (LogRecipeIngredient) -> String) -> Binding<String> {
        guard let libraryItem else { return text }
        return .constant(library(libraryItem))
    }

    private var versionsCard: some View {
        Card("Macros From") {
            RowGroup(.divider) {
                ForEach(versions.indices, id: \.self) { index in
                    versionRow(versions[index], isSelected: index == selection)
                        .contentShape(Rectangle())
                        .onTapGesture { select(index) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAction { select(index) }
                        .accessibilityAddTraits(index == selection ? [.isButton, .isSelected] : .isButton)
                }
            }
        } headerAccessory: {
            if let log = versions.compactMap(\.log).first?.timelineEntry {
                HeaderCapsuleButton(title: log.loggedDateText, systemImage: "list.bullet.rectangle") {
                    viewedLog = log
                }
                .accessibilityLabel("View Log")
                .accessibilityValue(log.loggedDateText)
            } else if let food = versions.compactMap(\.item.ingredientItem).first {
                HeaderCapsuleButton(title: food.viewActionTitle, systemImage: "book.pages") {
                    viewedFood = food
                }
            }
        }
    }

    private func versionRow(_ version: ItemVersion, isSelected: Bool) -> some View {
        let item = version.item
        return MealRow(
            name: item.name,
            source: version.source,
            isCustomDefaultServing: false,
            customServingSize: "",
            servingSize: EntryHelper.format(item.activeMultiplier * item.baseServingSize),
            servingSizeUnit: item.servingUnitName,
            servingWeight: EntryHelper.format(item.activeWeight),
            servingWeightUnit: item.baseServingWeightUnit,
            servingUnits: portionUnitOptions,
            calorie: EntryHelper.format(item.activeCalories.rounded()),
            protein: EntryHelper.format(item.activeProtein),
            carbs: EntryHelper.format(item.activeCarbs),
            fat: EntryHelper.format(item.activeFat),
            fiber: EntryHelper.format(item.activeFiber)
        ) {
            Image(systemName: "checkmark")
                .font(.chevron)
                .foregroundStyle(Color.accentColor)
                .opacity(isSelected ? 1 : 0)
                .accessibilityHidden(true)
        }
        .nameTag(version.label)
    }

    @ViewBuilder
    private var portionPills: some View {
        if isLibrarySelected {
            InputPill(text: $versions[selection].item.displayedQuantity(in: volumeUnit), keyboardType: .decimalPad)
            DropdownPill(
                options: versions[selection].item.unitOptions(in: volumeUnit),
                displayCustomOption: false,
                selection: $versions[selection].item.displayedUnit(in: volumeUnit)
            )
        } else {
            InputPill(text: $quantity, keyboardType: .decimalPad)
            DropdownPill(options: unitOptions, selection: $unit)
        }
    }

    private var content: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    if !isEditing {
                        Text("Custom items are only added to this log, not saved to your Library.")
                            .font(.subtitle)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                            .padding(.bottom, 4)
                            .multilineTextAlignment(.center)
                    }

                    if versions.count > 1 {
                        versionsCard
                            .padding(.horizontal)
                    }

                    Card {
                        RowGroup(.divider) {
                            FullWidthInputRow(placeholder: "Name", text: value($name) { $0.name })
                                .foregroundStyle(Color(uiColor: isLibrarySelected ? .secondaryLabel : .label))
                                .disabled(isLibrarySelected)

                            BaseRowLayout(title: "Portion") {
                                HStack(spacing: 8) {
                                    portionPills
                                }
                            }
                        }
                    }
                    .padding(versions.count > 1 ? [.top, .horizontal] : .horizontal)

                    Card {
                        RowGroup(.divider) {
                            TextInputRow(
                                icon: .calorie,
                                title: "Calories",
                                titleExtension: "(kcal)",
                                text: value($calories) { EntryHelper.format($0.activeCalories.rounded()) },
                                keyboardType: .decimalPad,
                                isEnabled: !isLibrarySelected
                            )
                            TextInputRow(
                                icon: .protein,
                                title: "Protein",
                                titleExtension: "(g)",
                                text: value($protein) { EntryHelper.formatMacroField($0.activeProtein) },
                                keyboardType: .decimalPad,
                                isEnabled: !isLibrarySelected
                            )
                            TextInputRow(
                                icon: .carbs,
                                title: "Carbohydrates",
                                titleExtension: "(g)",
                                text: value($carbs) { EntryHelper.formatMacroField($0.activeCarbs) },
                                keyboardType: .decimalPad,
                                isEnabled: !isLibrarySelected
                            )
                            TextInputRow(
                                icon: .fat,
                                title: "Fat",
                                titleExtension: "(g)",
                                text: value($fat) { EntryHelper.formatMacroField($0.activeFat) },
                                keyboardType: .decimalPad,
                                isEnabled: !isLibrarySelected
                            )
                            TextInputRow(
                                icon: .fiber,
                                title: "Fiber",
                                titleExtension: "(g)",
                                text: value($fiber) { EntryHelper.formatMacroField($0.activeFiber) },
                                keyboardType: .decimalPad,
                                isEnabled: !isLibrarySelected
                            )
                            if showsDrinkRows {
                                TextInputRow(
                                    icon: .caffeine,
                                    title: "Caffeine",
                                    titleExtension: "(mg)",
                                    text: value($caffeine) { Fields($0, volumeUnit: volumeUnit).caffeine },
                                    keyboardType: .decimalPad,
                                    isEnabled: !isLibrarySelected
                                )
                                TextInputRow(
                                    icon: .alcohol,
                                    title: "Alcohol",
                                    titleExtension: "(% ABV)",
                                    text: value($abv) { Fields($0, volumeUnit: volumeUnit).abv },
                                    keyboardType: .decimalPad,
                                    isEnabled: !isLibrarySelected
                                )
                            }
                        }
                    }
                    .padding([.top, .horizontal])
                }
                .padding(.bottom, isEditing ? 26 : 16)
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    guard size.width >= 300 else { return }
                    contentHeight = size.height
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .fittedSheetScrollBottom(isEditing)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.top
            } action: { inset in
                chromeHeight = inset
            }
        }
    }
}

#Preview {
    let container = try! ModelContainer(
        for: ServingSizeUnit.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    container.mainContext.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 1))
    return NavigationStack {
        CustomItemView { _ in }
    }
    .modelContainer(container)
}

#Preview("Edit Item: Macros From") {
    let container = try! ModelContainer(
        for: FoodItem.self, ServingSizeUnit.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    let serving = ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 1)
    let breast = ServingSizeUnit(unit: "breast", pluralVariant: "breasts", displayOrder: 2)
    context.insert(serving)
    context.insert(breast)
    let food = FoodItem(
        name: "Chicken Breast",
        source: nil,
        servingSize: 1,
        servingUnit: breast,
        servingWeight: 120,
        servingWeightUnit: "g",
        isAIEstimated: false,
        calories: 198,
        protein: 37,
        carbs: 0,
        fat: 4.3,
        fiber: 0,
        isCustomDefaultServing: false
    )
    context.insert(food)

    var estimate = LogRecipeIngredient(
        customName: "Grilled chicken",
        quantity: 150,
        unit: "g",
        macros: MacroTotals(calories: 280, protein: 42, carbs: 0, fat: 11, fiber: 0)
    )
    estimate.isUserProvided = false
    estimate.estimateTag = .lowConfidence
    var library = LogRecipeIngredient(item: food)
    library.id = estimate.id
    library.quantity = "1.25"
    library.replacedEstimate = DraftIngredientSnapshot(estimate)

    return CustomItemView(
        editing: estimate,
        volumeUnit: .milliliters,
        versions: [
            ItemVersion(label: "AI Estimate", item: estimate),
            ItemVersion(label: "Library", item: library),
        ],
        selection: 1,
        isUnanswered: true
    ) { _ in }
    .modelContainer(container)
}

#Preview("Edit Item: Your Log") {
    let container = try! ModelContainer(
        for: LoggedEntry.self, ServingSizeUnit.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
    let context = container.mainContext
    let taco = ServingSizeUnit(unit: "taco", pluralVariant: "tacos", displayOrder: 1)
    let chipotle = EntrySource(source: "Chipotle", displayOrder: 0)
    context.insert(taco)
    context.insert(chipotle)
    let timestamp = Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now
    let meal = LoggedEntry(
        name: "Chipotle Tacos & Chips",
        typeRawValue: EntryType.recipe.rawValue,
        source: chipotle,
        timestamp: timestamp,
        loggedQuantity: 1,
        loggedUnit: "serving",
        calories: 735,
        protein: 44,
        carbs: 61,
        fat: 36,
        fiber: 7
    )
    context.insert(meal)
    let tacosLog = LoggedEntry(
        name: "Crispy Chicken Tacos",
        typeRawValue: EntryType.food.rawValue,
        parentEntry: meal,
        timestamp: timestamp,
        loggedQuantity: 3,
        loggedUnit: "taco",
        calories: 495,
        protein: 41,
        carbs: 31,
        fat: 24,
        fiber: 4
    )
    context.insert(tacosLog)

    var estimate = LogRecipeIngredient(
        customName: "Crispy chicken taco",
        quantity: 0.75,
        unit: "taco",
        macros: MacroTotals(calories: 240, protein: 15, carbs: 14, fat: 13, fiber: 2)
    )
    estimate.isUserProvided = false
    var earlier = LogRecipeIngredient(
        customName: tacosLog.name,
        quantity: 3,
        unit: "taco",
        macros: MacroTotals(calories: 495, protein: 41, carbs: 31, fat: 24, fiber: 4)
    )
    earlier.id = estimate.id
    earlier.quantity = "0.75"
    earlier.isFromEarlierLog = true
    earlier.earlierLogID = tacosLog.id
    earlier.replacedEstimate = DraftIngredientSnapshot(estimate)

    return CustomItemView(
        editing: estimate,
        volumeUnit: .milliliters,
        versions: ItemVersion.history(of: earlier, in: context) ?? [],
        selection: 1
    ) { _ in }
    .modelContainer(container)
}
