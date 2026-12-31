//
//  LibraryView.swift
//  Macro
//
//  Created by Shrey Gangwar on 5/12/26.
//

import SwiftData
import SwiftUI

enum FoodSortOption: String {
    case name
    case dateAdded
    case lastLogged
    case mostLogged
    case lastUsedInRecipe
    case mostUsedInRecipes
    case calories
    case protein
    case carbs
    case fat
    case fiber
}

enum LibraryChip: Hashable {
    case all
    case favorites
    case type(EntryType)

    static let allChips: [LibraryChip] =
        [.all, .favorites]
        + [EntryType.ingredient, .food, .recipe, .drink].map { .type($0) }

    var title: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favorites"
        case .type(let type): return "\(type.rawValue.capitalized)s"
        }
    }

    var symbol: String {
        switch self {
        case .all: return AppSymbols.all.rawValue
        case .favorites: return "star.fill"
        case .type(let type): return type.appSymbol.rawValue
        }
    }
}

nonisolated enum SwipeAction: Hashable, Sendable {
    case edit, delete, favorite
}

struct LibraryView<Header: View>: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.toastCenter) private var toastCenter

    var title: String
    var searchPrompt: String
    var swipeActions: Set<SwipeAction>
    var onSelect: ((FoodItem) -> Void)? = nil
    var selection: IngredientSelection?
    var defaultType: LibraryFilterType
    var isTabRoot: Bool
    var fallbackEntryType: EntryType
    var popToRootTrigger: Int
    let headerContent: Header

    @Query(
        filter: #Predicate<FoodItem> { $0.isInLibrary },
        sort: \FoodItem.dateAdded,
        order: .reverse
    ) var savedMeals: [FoodItem]
    @Query(filter: #Predicate<FoodItem> { $0.seedKey != nil }) private var storedBuiltIns: [FoodItem]
    @Query(sort: \ServingSizeUnit.displayOrder) var portionUnitOptions:
        [ServingSizeUnit]
    @Query private var sourceOptions: [EntrySource]
    @Query private var categoryOptions: [CategorySource]

    @State private var selectedChip: LibraryChip = .all
    @State private var listToManage: LibraryListKind? = nil
    @State private var isManagingSavedLocations = false
    @State private var showsBuiltInDrinks = false

    @State private var foodToLog: FoodItem? = nil
    @State private var storedBuiltInIDs: Set<UUID> = []

    @State private var selectedFood: FoodItem?
    @State private var searchText = ""

    @AppStorage private var sortOption: FoodSortOption
    @AppStorage private var sortDescending: Bool
    @State private var logStats: [UUID: FoodLogStats] = [:]
    @State private var recipeStats: [UUID: FoodRecipeStats] = [:]

    @State private var showFilterSheet = false
    @State private var selectedTypes: Set<String>
    @State private var selectedSources: Set<String> = []
    @State private var selectedCategories: Set<String> = []
    @State private var foodToDelete: FoodItem?

    @State private var foodToEdit: FoodItem?

    @State private var entryTypeToAdd: EntryType?
    @State private var newEntryName = ""
    @State private var newEntrySource = ""

    private var addableEntryType: EntryType {
        guard selectedTypes.count == 1,
            let singleType = selectedTypes.first,
            let type = EntryType(rawValue: singleType.lowercased())
        else {
            return fallbackEntryType
        }
        return type
    }

    private var defaultTypes: Set<String> {
        defaultType == .all ? [] : [defaultType.displayName]
    }

    private var usesLogStats: Bool {
        sortOption == .lastLogged || sortOption == .mostLogged
            || sortOption == .lastUsedInRecipe
    }

    private var countsHydrationLogs: Bool {
        selectedTypes == [EntryType.drink.rawValue.capitalized]
    }

    private var usesRecipeStats: Bool {
        sortOption == .lastUsedInRecipe || sortOption == .mostUsedInRecipes
    }

    private var selectionSubtitle: String {
        guard let count = selection?.items.count else { return "" }
        return count > 0
            ? String(localized: "\(count) Selected")
            : String(localized: "None Selected")
    }

    private var hasListFilters: Bool {
        !selectedSources.isEmpty || !selectedCategories.isEmpty
    }

    private var filterPool: [FoodItem] {
        var result = savedMeals

        // 1. Type filter
        if !selectedTypes.isEmpty {
            result = result.filter { food in
                return selectedTypes.contains(food.type.rawValue.capitalized)
            }
        }

        // 2. Source filter
        if !selectedSources.isEmpty {
            result = result.filter { food in
                guard let sourceName = food.source?.source else { return false }
                return selectedSources.contains(sourceName)
            }
        }

        // 3. Category filter
        if !selectedCategories.isEmpty {
            result = result.filter { food in
                guard let categoryName = food.category?.category else {
                    return false
                }
                return selectedCategories.contains(categoryName)
            }
        }

        if selectedChip == .favorites {
            result = result.filter { $0.favoriteEntry != nil }
        }

        return result
    }

    private var builtInFoods: [FoodItem] {
        guard !searchText.isEmpty, !hasListFilters, selectedChip != .favorites else { return [] }
        return BuiltInCatalog.matches(searchText, stored: storedBuiltIns).filter {
            selectedTypes.isEmpty || selectedTypes.contains($0.type.rawValue.capitalized)
        }
    }

    var filteredFoods: [FoodItem] {
        // 4. Search text filter
        let pool = filterPool
        let search = FoodSearch(searchText)
        var relevance: [UUID: FoodSearch.Relevance] = [:]
        if !searchText.isEmpty {
            for food in pool {
                relevance[food.id] = search.relevance(of: food)
            }
        }
        let result =
            searchText.isEmpty ? pool : pool.filter { relevance[$0.id] != nil }
        let aliases = DrinkAliasSearch(searchText)
        let aliased = pool.filter { relevance[$0.id] == nil && aliases.includes($0) }

        // 5. Sort filtered results
        let stats = logStats
        let usage = recipeStats

        func ordered<Value: Comparable>(
            _ lhs: FoodItem,
            _ rhs: FoodItem,
            by value: (FoodItem) -> Value
        ) -> Bool {
            let lhsValue = value(lhs)
            let rhsValue = value(rhs)
            if lhsValue != rhsValue {
                return sortDescending ? lhsValue > rhsValue : lhsValue < rhsValue
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        func lastLogged(_ food: FoodItem) -> Date {
            stats[food.id]?.lastLogged ?? food.dateAdded
        }

        let sorted = result.sorted { lhs, rhs in
            if let lhsRelevance = relevance[lhs.id],
                let rhsRelevance = relevance[rhs.id]
            {
                if lhsRelevance < rhsRelevance { return true }
                if rhsRelevance < lhsRelevance { return false }
            }
            switch sortOption {
            case .name:
                return lhs.name.localizedStandardCompare(rhs.name)
                    == .orderedAscending
            case .dateAdded:
                return ordered(lhs, rhs) { $0.dateAdded }
            case .lastLogged:
                return ordered(lhs, rhs, by: lastLogged)
            case .mostLogged:
                return ordered(lhs, rhs) { stats[$0.id]?.count ?? 0 }
            case .lastUsedInRecipe:
                let lhsUsed = usage[lhs.id]?.lastUsed ?? .distantPast
                let rhsUsed = usage[rhs.id]?.lastUsed ?? .distantPast
                if lhsUsed != rhsUsed {
                    return sortDescending ? lhsUsed > rhsUsed : lhsUsed < rhsUsed
                }
                return ordered(lhs, rhs, by: lastLogged)
            case .mostUsedInRecipes:
                return ordered(lhs, rhs) { usage[$0.id]?.count ?? 0 }
            case .calories:
                return ordered(lhs, rhs) { $0.calories }
            case .protein:
                return ordered(lhs, rhs) { $0.protein }
            case .carbs:
                return ordered(lhs, rhs) { $0.carbs }
            case .fat:
                return ordered(lhs, rhs) { $0.fat }
            case .fiber:
                return ordered(lhs, rhs) { $0.fiber }
            }
        }
        return sorted + aliased
    }

    init(
        title: String = "Library",
        searchPrompt: String = "What did you eat today?",
        defaultType: LibraryFilterType = .all,
        swipeActions: Set<SwipeAction> = [.edit, .delete, .favorite],
        isTabRoot: Bool = false,
        fallbackEntryType: EntryType = .food,
        popToRootTrigger: Int = 0,
        onSelect: ((FoodItem) -> Void)? = nil,
        selection: IngredientSelection? = nil,
        @ViewBuilder headerContent: () -> Header = { EmptyView() }
    ) {
        self.title = title
        self.searchPrompt = searchPrompt
        self.defaultType = defaultType
        self.isTabRoot = isTabRoot
        self.fallbackEntryType = fallbackEntryType
        self.popToRootTrigger = popToRootTrigger
        self.swipeActions = swipeActions
        self.onSelect = onSelect
        self.selection = selection
        self.headerContent = headerContent()

        let initialTypes: Set<String> =
            defaultType == .all ? [] : [defaultType.displayName]
        self._selectedTypes = State(initialValue: initialTypes)
        let sortKey = isTabRoot ? SortPreferences.library : SortPreferences.ingredientPicker
        self._sortOption = AppStorage(
            wrappedValue: isTabRoot ? .lastLogged : .lastUsedInRecipe,
            sortKey
        )
        self._sortDescending = AppStorage(
            wrappedValue: true,
            SortPreferences.descendingKey(for: sortKey)
        )
    }

    private func foodList(_ foods: [FoodItem], showCard: Bool) -> some View {
        EntryList(
            items: foods,
            allowSwipeActions: !swipeActions.isEmpty,
            showCard: showCard,
            rowContent: { food in
                if isTabRoot {
                    foodRow(for: food)
                        .contextMenu {
                            FoodActionMenuItems(
                                food: food,
                                onLog: { foodToLog = food },
                                onEdit: { foodToEdit = food },
                                onDelete: {
                                    confirmDelete(food)
                                }
                            )
                        }
                } else {
                    foodRow(for: food)
                }
            },
            onDelete: swipeActions.contains(.delete)
                ? { food in
                    confirmDelete(food)
                } : nil,
            onEdit: swipeActions.contains(.edit)
                ? { food in
                    foodToEdit = food
                } : nil,
            onFavorite: swipeActions.contains(.favorite)
                ? { food in
                    EntryActions.toggleFavorite(
                        food,
                        in: modelContext,
                        toastCenter: toastCenter
                    )
                } : nil,
            isFavorited: { food in
                food.favoriteEntry != nil
            }
        )
    }

    private func createFromSearch(name: String, source: String) {
        newEntryName = name
        newEntrySource = source
        entryTypeToAdd = addableEntryType
    }

    private var createFromSearchButtons: some View {
        CreateFromSearchButtons(
            query: searchText,
            title: "Create New \(addableEntryType.rawValue.capitalized)",
            onCreate: createFromSearch
        )
    }

    var body: some View {
        let foods = filteredFoods
        let builtIns = builtInFoods
        let isEmpty = foods.isEmpty && builtIns.isEmpty

        ZStack {
            (isTabRoot ? Color.clear : Color.background)
                .ignoresSafeArea()

            if isEmpty {
                VStack(spacing: 0) {
                    headerContent
                        .padding([.horizontal, .bottom])

                    emptyStateView
                }
                .transition(.opacity)
                .zIndex(1)

            } else {
                ScrollView {
                    VStack {
                        headerContent
                            .padding([.horizontal, .bottom])

                        if !searchText.isEmpty {
                            LibrarySearchCard(
                                query: searchText,
                                hasResults: !foods.isEmpty,
                                onCreate: createFromSearch
                            ) {
                                foodList(foods, showCard: false)
                            }
                            .padding(.horizontal)
                        } else if !foods.isEmpty {
                            foodList(foods, showCard: true)
                                .padding(.horizontal)
                        }

                        if !builtIns.isEmpty {
                            builtInList(builtIns)
                                .padding([.top, .horizontal])
                        }
                    }
                }
                .tabBarScrollInsets()
                .id(selectedChip)
                .transition(.opacity)
                .zIndex(2)
            }
        }
        .withGlobalSwipeDismissal()
        .animation(.easeInOut(duration: 0.25), value: isEmpty)
        .navigationTitle(title)
        .navigationSubtitle(selectionSubtitle)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaBar(edge: .top) {
            if isTabRoot {
                chipsBar
            }
        }
        .searchable(
            text: $searchText,
            placement: isTabRoot
                ? .navigationBarDrawer(displayMode: .always) : .automatic,
            prompt: searchPrompt
        )
        .searchDictationBehavior(.automatic)
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .navigationDestination(item: $selectedFood) { food in
            FoodDetailView(food: food)
        }
        .onChange(of: selectedFood) { oldFood, newFood in
            if newFood == nil, let oldFood {
                discardIfUnused(oldFood)
            }
        }
        .navigationDestination(item: $listToManage) { kind in
            ManageListView(kind: kind)
        }
        .navigationDestination(isPresented: $isManagingSavedLocations) {
            ManageSavedLocationsView()
        }
        .sheet(isPresented: $showsBuiltInDrinks) {
            DrinkListView(mode: .manage)
                .environment(\.tabBarHeight, 0)
        }
        .onAppear {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction, refreshStats)
        }
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: ModelContext.didSave
            ) {
                refreshStats()
            }
        }
        .onChange(of: usesLogStats) {
            refreshStats()
        }
        .onChange(of: usesRecipeStats) {
            refreshStats()
        }
        .onChange(of: countsHydrationLogs) {
            refreshStats()
        }
        .onChange(of: popToRootTrigger) {
            selectedFood = nil
            listToManage = nil
            isManagingSavedLocations = false
        }
        .onChange(of: sourceOptions.map(\.source)) { _, names in
            selectedSources.formIntersection(names)
        }
        .onChange(of: categoryOptions.map(\.category)) { _, names in
            selectedCategories.formIntersection(names)
        }
        .sheet(item: $foodToLog, onDismiss: refreshStats) { food in
            LogFoodSheet(food: food)
        }
        .onChange(of: foodToLog) { oldFood, newFood in
            if newFood == nil, let oldFood {
                discardIfUnused(oldFood)
            }
        }
        .onChange(of: foodToEdit) { oldFood, newFood in
            if newFood == nil, let oldFood {
                discardIfUnused(oldFood)
            }
        }
        .sheet(item: $foodToEdit) { food in
            if food.type == .recipe {
                EditRecipeView(recipe: food)
            } else {
                EditEntryView(foodItem: food)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { entryTypeToAdd != nil },
                set: { if !$0 { entryTypeToAdd = nil } }
            ),
            onDismiss: {
                newEntryName = ""
                newEntrySource = ""
            }
        ) {
            if let type = entryTypeToAdd {
                addEntrySheet(for: type)
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            FilterView(
                selectedTypes: $selectedTypes,
                selectedSources: $selectedSources,
                selectedCategories: $selectedCategories,
                defaultType: defaultType,
                showsTypeFilter: !isTabRoot
            )
            .presentationDetents([.height(isTabRoot ? 250 : 350)])
            .presentationDragIndicator(.visible)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                filterButton
                sortMenu
                if isTabRoot {
                    manageMenu
                }
            }
        }
        .deleteFoodAlert(food: $foodToDelete)
    }

    @ViewBuilder
    private func foodRow(for food: FoodItem) -> some View {
        let row = MealRow(
            food: food,
            servingUnits: portionUnitOptions,
            icon: selectedTypes.count != 1 ? food.type.appSymbol : nil
        ) {
            handleSelect(food)
        }
        .aliasNote(DrinkAliasSearch(searchText).alias(for: food))

        if let selection {
            let isBlocked = selection.isBlocked(food)

            row
                .selectionState(selection.contains(food))
                .nameTag(selectionTag(for: food, in: selection))
                .opacity(isBlocked ? 0.4 : 1)
                .allowsHitTesting(!isBlocked)
        } else {
            row
        }
    }

    private func selectionTag(
        for food: FoodItem,
        in selection: IngredientSelection
    ) -> LocalizedStringKey? {
        if food.id == selection.recipeID {
            return "This Recipe"
        } else if selection.isInRecipe(food) {
            return "In Recipe"
        } else if selection.isBlocked(food) {
            return "Uses This Recipe"
        }
        return nil
    }

    private func storedBuiltIn(_ food: FoodItem) -> FoodItem? {
        guard !BuiltInCatalog.isStored(food) else { return food }
        do {
            let stored = try BuiltInCatalog.stored(food, in: modelContext)
            storedBuiltInIDs.insert(stored.id)
            return stored
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Open \(food.name)")))
            return nil
        }
    }

    private func discardIfUnused(_ food: FoodItem) {
        guard storedBuiltInIDs.remove(food.id) != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            BuiltInCatalog.discardIfUnused(food, in: modelContext)
        }
    }

    private func builtInList(_ foods: [FoodItem]) -> some View {
        EntryList(
            title: "Built-In",
            items: foods,
            allowSwipeActions: false,
            rowContent: { food in
                if isTabRoot {
                    foodRow(for: food)
                        .contextMenu {
                            BuiltInMenuItems(
                                food: food,
                                onLog: { foodToLog = storedBuiltIn(food) },
                                onEdit: { foodToEdit = storedBuiltIn(food) }
                            )
                        }
                } else {
                    foodRow(for: food)
                }
            }
        )
    }

    private func handleSelect(_ food: FoodItem) {
        guard BuiltInCatalog.isStored(food) else {
            if let stored = storedBuiltIn(food) {
                if selection != nil { storedBuiltInIDs.remove(stored.id) }
                handleSelect(stored)
            }
            return
        }
        if let selection {
            guard !selection.isBlocked(food) else { return }
            withAnimation(.snappy) {
                selection.toggle(food)
            }
        } else if let onSelect = onSelect {
            onSelect(food)
        } else {
            selectedFood = food
        }
    }

    private func refreshStats() {
        logStats =
            usesLogStats
            ? FoodItemStore.logStats(
                in: modelContext,
                includingHydrationLogs: countsHydrationLogs
            )
            : [:]
        recipeStats =
            usesRecipeStats ? FoodItemStore.recipeStats(in: modelContext) : [:]
    }

    private func confirmDelete(_ food: FoodItem) {
        foodToDelete = food
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if searchText.isEmpty && hasListFilters {
            ContentUnavailableView {
                Label(
                    "No Matches",
                    systemImage: "line.3.horizontal.decrease.circle"
                )
            } description: {
                Text("No items match the selected filters.")
                    .font(.subheadline)
            } actions: {
                Button("Clear Filters") {
                    withAnimation {
                        selectedSources.removeAll()
                        selectedCategories.removeAll()
                    }
                }
                .tint(.accentColor)
            }
        } else if selectedChip == .favorites && searchText.isEmpty {
            ContentUnavailableView(
                "No Favorites",
                systemImage: "star",
                description: Text(
                    "Swipe on an item and tap the star to add it to your favorites."
                )
                .font(.subheadline)
            )
        } else {
            typeEmptyStateView
        }
    }

    @ViewBuilder
    private var typeEmptyStateView: some View {
        let singleType = selectedTypes.count == 1 ? selectedTypes.first : nil
        let itemName = singleType?.lowercased() ?? "item"
        let symbolName =
            singleType.flatMap { AppSymbols.from($0)?.rawValue }
            ?? "magnifyingglass"

        ContentUnavailableView {
            if !searchText.isEmpty {
                Label(
                    singleType.map { "No \($0)s match \"\(searchText)\"" }
                        ?? "No Results for \"\(searchText)\"",
                    systemImage: symbolName
                )
            } else if let type = singleType {
                Label("No \(type)s", systemImage: symbolName)
            } else {
                Label("Library is Empty", systemImage: symbolName)
            }
        } description: {
            Group {
                if !searchText.isEmpty {
                    SearchSuggestionButton(
                        suggestion: FoodSearch.suggestion(
                            for: searchText,
                            in: filterPool
                        ),
                        fallback: "Try a new search or create a new \(itemName)."
                    ) { searchText = $0 }
                } else if let type = singleType {
                    let descriptionKey = type.lowercased() + "_description"
                    Text(LocalizedStringKey(descriptionKey))
                } else {
                    Text("Add some items to your library to get started.")
                }
            }
            .font(.subheadline)
        } actions: {
            if !searchText.isEmpty {
                createFromSearchButtons
            } else if let type = singleType {
                Button("Add \(type)") { entryTypeToAdd = addableEntryType }
                    .tint(.accentColor)
                if isTabRoot && addableEntryType == .drink {
                    Button("View Built-In Drinks") { showsBuiltInDrinks = true }
                }
            } else {
                Button("Add \(fallbackEntryType.rawValue.capitalized)") {
                    entryTypeToAdd = fallbackEntryType
                }
                    .tint(.accentColor)
            }
        }
    }

    @ViewBuilder
    private func addEntrySheet(for type: EntryType) -> some View {
        let picksEntry = onSelect != nil || selection != nil

        if type == .recipe {
            AddRecipeView(
                offersLogNow: !picksEntry,
                prefill: .named(newEntryName, source: newEntrySource),
                onCreate: picksEntry ? pickCreated : nil
            )
        } else {
            AddEntryView(
                entryType: type,
                onSelectInstantly: picksEntry
                    ? { food in
                        entryTypeToAdd = nil
                        pickCreated(food)
                    } : nil,
                offersLogNow: !picksEntry,
                prefill: .named(newEntryName, source: newEntrySource)
            )
        }
    }

    private func pickCreated(_ food: FoodItem) {
        if let selection {
            selection.add(food)
        } else {
            onSelect?(food)
        }
    }

    private var filterButton: some View {
        Button {
            showFilterSheet = true
        } label: {
            let hasFilters =
                (!isTabRoot && selectedTypes != defaultTypes)
                || hasListFilters
            Image(
                systemName: hasFilters
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )
            .tint(.primary)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: $sortOption) {
                Text("Name").tag(FoodSortOption.name)
                Text("Date Added").tag(FoodSortOption.dateAdded)
                if isTabRoot {
                    Text("Recently Logged").tag(FoodSortOption.lastLogged)
                    Text("Most Logged").tag(FoodSortOption.mostLogged)
                } else {
                    Text("Recently Used").tag(FoodSortOption.lastUsedInRecipe)
                    Text("Most Used").tag(FoodSortOption.mostUsedInRecipes)
                }
                Text("Calories").tag(FoodSortOption.calories)
                Text("Protein").tag(FoodSortOption.protein)
                Text("Carbohydrates").tag(FoodSortOption.carbs)
                Text("Fat").tag(FoodSortOption.fat)
                Text("Fiber").tag(FoodSortOption.fiber)
            }
            if sortOption != .name {
                Divider()
                Picker("Order", selection: $sortDescending) {
                    if sortOption == .dateAdded || sortOption == .lastLogged
                        || sortOption == .lastUsedInRecipe
                    {
                        Text("Newest First").tag(true)
                        Text("Oldest First").tag(false)
                    } else if sortOption == .mostLogged
                        || sortOption == .mostUsedInRecipes
                    {
                        Text("Most First").tag(true)
                        Text("Least First").tag(false)
                    } else {
                        Text("Highest First").tag(true)
                        Text("Lowest First").tag(false)
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
    }

    private var manageMenu: some View {
        Menu {
            ForEach(LibraryListKind.allCases) { kind in
                Button {
                    listToManage = kind
                } label: {
                    Label("Edit \(kind.title)", systemImage: kind.symbol)
                }
            }

            Button {
                isManagingSavedLocations = true
            } label: {
                Label("Edit Locations", systemImage: AppSymbols.location.rawValue)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private var chipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryChip.allChips, id: \.self) { chip in
                    Button {
                        withAnimation(.snappy) {
                            selectedChip = chip
                            if case .type(let type) = chip {
                                selectedTypes = [type.rawValue.capitalized]
                            } else {
                                selectedTypes = []
                            }
                        }
                    } label: {
                        Label(chip.title, systemImage: chip.symbol)
                    }
                    .buttonStyle(.filterChip(isSelected: selectedChip == chip))
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 10)
        }
    }
}

#Preview {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)

        let container = try ModelContainer(
            for: FoodItem.self,
            ServingSizeUnit.self,
            configurations: config
        )

        let sampleFoods = [
            FoodItem(
                name: "Chicken Breast",
                servingSize: 1.0,
                servingWeight: 100,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 165,
                protein: 31,
                carbs: 0,
                fat: 3.6,
                fiber: 0.4,
                isCustomDefaultServing: false
            ),
            FoodItem(
                name: "Brown Rice",
                servingSize: 1.0,
                servingWeight: 195,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 216,
                protein: 5,
                carbs: 45,
                fat: 1.8,
                fiber: 3.5,
                isCustomDefaultServing: false
            ),
            FoodItem(
                name: "Avocado",
                servingSize: 0.5,
                servingWeight: 100,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 160,
                protein: 2,
                carbs: 8.5,
                fat: 14.7,
                fiber: 6.7,
                isCustomDefaultServing: false
            ),
            FoodItem(
                name: "Oatmeal",
                servingSize: 1.0,
                servingWeight: 234,
                servingWeightUnit: "g",
                isAIEstimated: false,
                calories: 158,
                protein: 6,
                carbs: 27,
                fat: 3.2,
                fiber: 4,
                isCustomDefaultServing: false
            ),
            FoodItem(
                name: "Scrambled Eggs",
                servingSize: 2.0,
                servingWeight: 122,
                servingWeightUnit: "g",
                isAIEstimated: true,
                calories: 199,
                protein: 14,
                carbs: 2,
                fat: 15,
                fiber: 0,
                isCustomDefaultServing: true,
                customServingSize: 2.0
            ),
        ]

        for food in sampleFoods {
            container.mainContext.insert(food)
        }

        return NavigationStack {
            LibraryView(defaultType: .all, swipeActions: [.delete, .edit])
        }
        .modelContainer(container)

    } catch {
        return Text("Failed to load preview: \(error.localizedDescription)")
    }
}
