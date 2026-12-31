//
//  NewEntryView.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-05-03.
//

import SwiftData
import SwiftUI

private struct NewFoodRequest: Identifiable, Hashable {
    let id = UUID()
    let name: String
    var source: String = ""
}

private final class SearchLogStatsCache {
    var stats: [UUID: FoodLogStats]?
}

private enum RecentItem: Identifiable, Equatable {
    case food(FoodItem)
    case log(LoggedEntry)

    var id: UUID {
        switch self {
        case .food(let food): food.id
        case .log(let entry): entry.id
        }
    }
}

struct NewEntryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) var dismiss
    @Environment(\.toastCenter) private var toastCenter

    var onBrowseLibrary: (() -> Void)? = nil
    var onFinishLogging: (() -> Void)? = nil

    @Query(NewEntryView.favoritesDescriptor) private var favoriteEntries:
        [FavoriteEntry]
    @Query(sort: \ServingSizeUnit.displayOrder) private var portionUnitOptions:
        [ServingSizeUnit]
    @Query(sort: \FoodItem.dateAdded, order: .reverse) private var allFoods:
        [FoodItem]
    @Query(sort: \EntryDraft.updatedAt, order: .reverse) private var drafts:
        [EntryDraft]
    @Query private var users: [User]
    @Query(NewEntryView.recentEntriesDescriptor) private var recentEntries:
        [LoggedEntry]

    @State private var searchLogStats = SearchLogStatsCache()

    @State private var draftToResume: EntryDraft? = nil
    @State private var showAllDrafts = false
    @State private var isFinishing = false

    private let recentLimit = 10
    private let draftPreviewLimit = 3

    private static var recentEntriesDescriptor: FetchDescriptor<LoggedEntry> {
        var descriptor = FetchDescriptor<LoggedEntry>(
            predicate: #Predicate { $0.parentEntry == nil && !$0.isHiddenFromRecents },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 200
        descriptor.relationshipKeyPathsForPrefetching = [\.originalFoodItem]
        return descriptor
    }

    private static var favoritesDescriptor: FetchDescriptor<FavoriteEntry> {
        var descriptor = FetchDescriptor<FavoriteEntry>(
            sortBy: [SortDescriptor(\.orderIndex)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.foodItem]
        return descriptor
    }

    @State private var searchText = ""

    @State private var showAddIngredient = false
    @State private var showAddFood = false
    @State private var showAddRecipe = false
    @State private var showAddDrink = false
    @State private var showQuickLog = false
    @State private var showLogWithAI = false
    @State private var entryToQuickLog: LoggedEntry? = nil
    @State private var entryToAddToLibrary: LoggedEntry? = nil
    @State private var foodToCreate: NewFoodRequest? = nil
    @State private var foodToLog: FoodItem? = nil
    @State private var drinkToLog: FoodItem? = nil
    @State private var storedBuiltInIDs: Set<UUID> = []
    @State private var recipeToLog: FoodItem? = nil

    @State private var showReorderFavoritesSheet = false

    @State private var foodToEdit: FoodItem? = nil
    @State private var foodToDelete: FoodItem? = nil

    private var tracksHydration: Bool {
        users.first?.tracksHydration ?? true
    }

    private var isSearching: Bool {
        !searchText.isEmpty
    }

    private var searchResults: [FoodItem] {
        let library = allFoods.filter(\.isInLibrary)
        let ranked = FoodSearch(searchText).ranked(library, stats: logStats())
        let aliases = DrinkAliasSearch(searchText)
        return ranked + library.filter { aliases.includes($0) && !ranked.contains($0) }
    }

    private var builtInResults: [FoodItem] {
        BuiltInCatalog.matches(searchText, stored: allFoods)
    }

    private func logStats() -> [UUID: FoodLogStats] {
        if let stats = searchLogStats.stats {
            return stats
        }
        let stats = FoodItemStore.logStats(in: modelContext)
        searchLogStats.stats = stats
        return stats
    }

    private var recentItems: [RecentItem] {
        let libraryNames = Set(
            allFoods.filter(\.isInLibrary).map { LibrarylessLogMatcher.nameKey($0.name) }
        )
        var seenFoods = Set<UUID>()
        var seenNames = Set<String>()
        var result: [RecentItem] = []
        for entry in recentEntries {
            if let food = entry.originalFoodItem {
                guard seenFoods.insert(food.id).inserted else { continue }
                result.append(.food(food))
            } else {
                let key = LibrarylessLogMatcher.nameKey(entry.name)
                guard EntryActions.canQuickLogAgain(entry),
                    !libraryNames.contains(key),
                    seenNames.insert(key).inserted
                else { continue }
                result.append(.log(entry))
            }
            if result.count == recentLimit { break }
        }
        return result
    }

    private func foodRow(for food: FoodItem) -> some View {
        MealRow(
            food: food,
            servingUnits: portionUnitOptions,
            icon: food.type.appSymbol
        ) {
            log(food)
        }
        .aliasNote(DrinkAliasSearch(searchText).alias(for: food))
    }

    private func log(_ food: FoodItem) {
        guard BuiltInCatalog.isStored(food) else {
            do {
                let stored = try BuiltInCatalog.stored(food, in: modelContext)
                storedBuiltInIDs.insert(stored.id)
                log(stored)
            } catch {
                toastCenter?.show(.failure(String(localized: "Couldn't Open \(food.name)")))
            }
            return
        }
        if food.type == .recipe {
            recipeToLog = food
        } else if tracksHydration, food.isLoggableDrink {
            drinkToLog = food
        } else {
            foodToLog = food
        }
    }

    private func edit(_ food: FoodItem) {
        guard !BuiltInCatalog.isStored(food) else {
            foodToEdit = food
            return
        }
        do {
            let stored = try BuiltInCatalog.stored(food, in: modelContext)
            storedBuiltInIDs.insert(stored.id)
            foodToEdit = stored
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Open \(food.name)")))
        }
    }

    private func finishLogging() {
        isFinishing = true
        dismiss()
        onFinishLogging?()
    }

    private func confirmDelete(_ food: FoodItem) {
        foodToDelete = food
    }

    private func deleteDraft(_ draft: EntryDraft) {
        DispatchQueue.main.async {
            EntryActions.delete(draft, in: modelContext, toastCenter: toastCenter)
        }
    }

    private func foodList(_ foods: [FoodItem]) -> some View {
        EntryList(
            items: foods,
            allowSwipeActions: true,
            showCard: false,
            rowContent: { food in
                foodRow(for: food)
                    .contextMenu {
                        FoodActionMenuItems(
                            food: food,
                            onLog: { log(food) },
                            onEdit: { foodToEdit = food },
                            onDelete: { confirmDelete(food) }
                        )
                    }
            },
            onDelete: { food in
                confirmDelete(food)
            },
            onEdit: { food in
                foodToEdit = food
            },
            onFavorite: { food in
                EntryActions.toggleFavorite(food, in: modelContext, toastCenter: toastCenter)
            },
            isFavorited: { food in
                food.favoriteEntry != nil
            }
        )
    }

    private func recentLogRow(for entry: LoggedEntry) -> some View {
        MealRow(
            name: entry.name,
            source: entry.source?.source ?? "",
            isCustomDefaultServing: false,
            customServingSize: "",
            servingSize: EntryHelper.format(entry.loggedQuantity),
            servingSizeUnit: entry.loggedUnit,
            servingWeight: "",
            servingWeightUnit: "",
            servingUnits: portionUnitOptions,
            calorie: String(entry.calories),
            protein: String(entry.protein),
            carbs: String(entry.carbs),
            fat: String(entry.fat),
            fiber: String(entry.fiber),
            icon: entry.entryType?.appSymbol,
            action: { entryToQuickLog = entry }
        )
        .drink(DrinkRowInfo(entry: entry))
        .contextMenu {
            Button {
                entryToQuickLog = entry
            } label: {
                Label("Log Again", systemImage: "plus.square.on.square")
            }

            Button {
                entryToAddToLibrary = entry
            } label: {
                Label("Add to Library", systemImage: "plus.square.dashed")
            }

            Button {
                removeFromRecents(.log(entry))
            } label: {
                Label("Remove from Recents", systemImage: "clock.badge.xmark")
            }
        }
    }

    private func removeFromRecents(_ item: RecentItem) {
        switch item {
        case .food(let food):
            EntryActions.removeFromRecents(food, in: modelContext, toastCenter: toastCenter)
        case .log(let entry):
            EntryActions.removeFromRecents(entry, in: modelContext, toastCenter: toastCenter)
        }
    }

    private func recentList(_ items: [RecentItem]) -> some View {
        EntryList(
            items: items,
            allowSwipeActions: true,
            showCard: false,
            rowContent: { item in
                switch item {
                case .food(let food):
                    foodRow(for: food)
                        .contextMenu {
                            FoodActionMenuItems(
                                food: food,
                                onLog: { log(food) },
                                onEdit: { foodToEdit = food },
                                onRemoveFromRecents: { removeFromRecents(item) },
                                onDelete: { confirmDelete(food) }
                            )
                        }
                case .log(let entry):
                    recentLogRow(for: entry)
                }
            },
            onEdit: { item in
                if case .food(let food) = item { foodToEdit = food }
            },
            onFavorite: { item in
                if case .food(let food) = item {
                    EntryActions.toggleFavorite(food, in: modelContext, toastCenter: toastCenter)
                }
            },
            isFavorited: { item in
                if case .food(let food) = item { return food.favoriteEntry != nil }
                return false
            },
            onRemove: removeFromRecents,
            allowsLibraryActions: { item in
                if case .food = item { return true }
                return false
            }
        )
    }

    private func link(_ entry: LoggedEntry, to food: FoodItem) {
        entry.link(toLibrary: food, in: modelContext)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            toastCenter?.show(
                .failure(String(localized: "Couldn't Link to Library"), message: food.name)
            )
        }
    }

    private func discardIfUnused(_ food: FoodItem) {
        guard storedBuiltInIDs.remove(food.id) != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            BuiltInCatalog.discardIfUnused(food, in: modelContext)
        }
    }

    private func discardStoredBuiltIns() {
        let foods = allFoods.filter { storedBuiltInIDs.contains($0.id) }
        storedBuiltInIDs = []
        guard !foods.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            for food in foods {
                BuiltInCatalog.discardIfUnused(food, in: modelContext)
            }
        }
    }

    private func builtInList(_ foods: [FoodItem]) -> some View {
        EntryList(
            title: "Built-In",
            items: foods,
            allowSwipeActions: false,
            rowContent: { food in
                foodRow(for: food)
                    .contextMenu {
                        BuiltInMenuItems(
                            food: food,
                            onLog: { log(food) },
                            onEdit: { edit(food) }
                        )
                    }
            }
        )
    }

    private func draftList(_ drafts: [EntryDraft]) -> some View {
        EntryList(
            items: drafts,
            allowSwipeActions: true,
            showCard: false,
            rowContent: { draft in
                DraftRow(
                    draft: draft,
                    servingUnits: portionUnitOptions,
                    showsLogDate: true
                ) {
                    draftToResume = draft
                }
                .contextMenu {
                    Button {
                        draftToResume = draft
                    } label: {
                        Label("Resume Draft", systemImage: "square.and.pencil")
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteDraft(draft)
                    } label: {
                        Label("Delete Draft", systemImage: "trash")
                    }
                }
            },
            onDelete: { draft in
                deleteDraft(draft)
            }
        )
    }

    private var showsAIFeatures: Bool {
        NutritionEstimator.shared.showsAIFeatures
    }

    private var logWithAIRow: LogWithAIRow {
        LogWithAIRow { showLogWithAI = true }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.compactTitle)
            .foregroundColor(.secondary)
            .padding()
            .transition(.opacity)
    }

    private var noResultsView: some View {
        ContentUnavailableView {
            Label(
                "No Results for \"\(searchText)\"",
                systemImage: "magnifyingglass"
            )
        } description: {
            SearchSuggestionButton(
                suggestion: FoodSearch.suggestion(for: searchText, in: allFoods),
                fallback: "Try a new search or create a new item."
            ) { searchText = $0 }
            .font(.subheadline)
        } actions: {
            createFromSearchButtons
        }
    }

    private func createFromSearch(name: String, source: String) {
        foodToCreate = NewFoodRequest(name: name, source: source)
    }

    private var createFromSearchButtons: some View {
        CreateFromSearchButtons(
            query: searchText,
            title: "Create New Food",
            onCreate: createFromSearch
        )
    }

    var body: some View {
        let favoritedFoods = favoriteEntries.compactMap { $0.foodItem }
        let recentItems = recentItems
        let searchResults = isSearching ? searchResults : []
        let builtInResults = isSearching ? builtInResults : []
        let showsNoResults = isSearching && searchResults.isEmpty && builtInResults.isEmpty

        NavigationStack {
            ZStack {
                Color.background.ignoresSafeArea()

                ScrollView {
                    VStack {
                        if !isSearching {
                            Group {
                                Card("New Entry") {
                                    ButtonRow(
                                        icon: .appSymbol(.ingredient),
                                        title: "Add Ingredient",
                                        bottomPadding: 2
                                    ) {
                                        showAddIngredient = true
                                    }

                                    ButtonRow(
                                        icon: .appSymbol(.food),
                                        title: "Add Food",
                                        bottomPadding: 2
                                    ) {
                                        showAddFood = true
                                    }

                                    ButtonRow(
                                        icon: .appSymbol(.recipe),
                                        title: "Add Recipe",
                                        bottomPadding: 2
                                    ) {
                                        showAddRecipe = true
                                    }

                                    if tracksHydration {
                                        ButtonRow(
                                            icon: .appSymbol(.drink),
                                            title: "Add Drink",
                                            bottomPadding: 2
                                        ) {
                                            showAddDrink = true
                                        }
                                    }

                                    ButtonRow(
                                        icon: .customSymbol("square.and.pencil"),
                                        title: "Quick Log",
                                        bottomPadding: showsAIFeatures ? 2 : 16
                                    ) {
                                        showQuickLog = true
                                    }

                                    if showsAIFeatures {
                                        logWithAIRow
                                    }
                                }
                                .padding([.leading, .trailing])

                                Card("Favorites", titleBottomPadding: -4) {
                                    if favoritedFoods.isEmpty {
                                        emptyText("No favorites yet.")
                                    } else {
                                        foodList(favoritedFoods)
                                            .transition(.opacity)
                                    }
                                } menuItems: {
                                    Button {
                                        showReorderFavoritesSheet = true
                                    } label: {
                                        Label(
                                            "Reorder Favorites",
                                            systemImage: "arrow.up.arrow.down"
                                        )
                                    }
                                }
                                .padding([.top, .leading, .trailing])

                                if !drafts.isEmpty {
                                    Card("Drafts", titleBottomPadding: -4) {
                                        draftList(
                                            Array(
                                                drafts.prefix(draftPreviewLimit)
                                            )
                                        )

                                        if drafts.count > draftPreviewLimit {
                                            Divider()
                                                .padding(.horizontal, 16)
                                                .transition(.opacity)

                                            ButtonRow(
                                                icon: .customSymbol(
                                                    "tray.full"
                                                ),
                                                title:
                                                    "See All Drafts (\(drafts.count))"
                                            ) {
                                                showAllDrafts = true
                                            }
                                            .transition(.opacity)
                                        }
                                    }
                                    .padding([.top, .leading, .trailing])
                                    .transition(.opacity)
                                }

                                if !allFoods.isEmpty {
                                    Card("Recents", titleBottomPadding: -4) {
                                        if recentItems.isEmpty {
                                            emptyText(
                                                "Recently logged items will appear here."
                                            )
                                        } else {
                                            recentList(recentItems)
                                                .transition(.opacity)
                                        }

                                        if let onBrowseLibrary {
                                            if !recentItems.isEmpty {
                                                Divider()
                                                    .padding(.horizontal, 16)
                                                    .transition(.opacity)
                                            }

                                            ButtonRow(
                                                icon: .customSymbol(
                                                    "book.pages"
                                                ),
                                                title: "Browse Library",
                                                topPadding: recentItems.isEmpty
                                                    ? 0 : 8
                                            ) {
                                                dismiss()
                                                onBrowseLibrary()
                                            }
                                        }
                                    }
                                    .padding([.top, .leading, .trailing])
                                }
                            }
                            .transition(.opacity)
                        } else {
                            if !showsNoResults {
                                LibrarySearchCard(
                                    query: searchText,
                                    hasResults: !searchResults.isEmpty,
                                    onCreate: createFromSearch
                                ) {
                                    foodList(searchResults)
                                        .transition(.opacity)
                                }
                                .padding([.leading, .trailing])
                                .transition(.opacity)
                            }

                            if !builtInResults.isEmpty {
                                builtInList(builtInResults)
                                    .padding([.top, .leading, .trailing])
                                    .transition(.opacity)
                            }
                        }

                        Spacer()
                    }
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: isSearching
                    )
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: searchResults.isEmpty
                    )
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: favoritedFoods.isEmpty
                    )
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: recentItems.isEmpty
                    )
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: drafts.isEmpty
                    )
                    .animation(
                        .spring(response: 0.4, dampingFraction: 0.8),
                        value: favoritedFoods
                    )
                    .animation(
                        .spring(response: 0.4, dampingFraction: 0.8),
                        value: recentItems
                    )
                    .animation(
                        .spring(response: 0.4, dampingFraction: 0.8),
                        value: drafts
                    )
                    .animation(
                        .spring(response: 0.4, dampingFraction: 0.8),
                        value: searchResults
                    )
                    .animation(
                        .easeInOut(duration: 0.25),
                        value: builtInResults.isEmpty
                    )
                }
                .contentMargins(.bottom, 8, for: .scrollContent)
                .navigationTitle("New Entry")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $searchText,
                    prompt: "What did you eat today?"
                )
                .searchDictationBehavior(.automatic)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .onChange(of: isSearching) { _, searching in
                    if !searching {
                        searchLogStats.stats = nil
                    }
                }
                .modifier(
                    NewEntryDestinations(
                        showAllDrafts: $showAllDrafts,
                        showAddIngredient: $showAddIngredient,
                        showAddFood: $showAddFood,
                        foodToCreate: $foodToCreate,
                        showAddDrink: $showAddDrink,
                        showAddRecipe: $showAddRecipe,
                        showQuickLog: $showQuickLog,
                        showLogWithAI: $showLogWithAI,
                        entryToQuickLog: $entryToQuickLog,
                        foodToLog: $foodToLog,
                        recipeToLog: $recipeToLog,
                        draftToResume: $draftToResume,
                        isFinishing: isFinishing,
                        onDeleteDraft: deleteDraft,
                        onDiscardIfUnused: discardIfUnused
                    )
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.primary)
                        }
                    }
                }

                if showsNoResults {
                    noResultsView
                        .transition(.opacity)
                }
            }
            .withGlobalSwipeDismissal()
            .animation(.easeInOut(duration: 0.25), value: showsNoResults)
        }
        .environment(\.rootDismiss, { finishLogging() })
        .onDisappear(perform: discardStoredBuiltIns)
        .modifier(
            NewEntrySheets(
                drinkToLog: $drinkToLog,
                showReorderFavoritesSheet: $showReorderFavoritesSheet,
                entryToAddToLibrary: $entryToAddToLibrary,
                foodToEdit: $foodToEdit,
                foodToDelete: $foodToDelete,
                dayStartMinutes: users.first?.dayStartMinutes ?? 0,
                onLogged: finishLogging,
                onLink: link,
                onDiscardIfUnused: discardIfUnused
            )
        )
    }
}

private struct NewEntryDestinations: ViewModifier {
    @Binding var showAllDrafts: Bool
    @Binding var showAddIngredient: Bool
    @Binding var showAddFood: Bool
    @Binding var foodToCreate: NewFoodRequest?
    @Binding var showAddDrink: Bool
    @Binding var showAddRecipe: Bool
    @Binding var showQuickLog: Bool
    @Binding var showLogWithAI: Bool
    @Binding var entryToQuickLog: LoggedEntry?
    @Binding var foodToLog: FoodItem?
    @Binding var recipeToLog: FoodItem?
    @Binding var draftToResume: EntryDraft?
    var isFinishing: Bool
    var onDeleteDraft: (EntryDraft) -> Void
    var onDiscardIfUnused: (FoodItem) -> Void

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $showAllDrafts) {
                DraftListView(
                    onResume: { draftToResume = $0 },
                    onDelete: { onDeleteDraft($0) }
                )
            }
            .navigationDestination(isPresented: $showAddIngredient) {
                AddEntryView(entryType: .ingredient, isPushedView: true, offersLogNow: true)
            }
            .navigationDestination(isPresented: $showAddFood) {
                AddEntryView(entryType: .food, isPushedView: true, offersLogNow: true)
            }
            .navigationDestination(item: $foodToCreate) { request in
                AddEntryView(
                    entryType: .food,
                    isPushedView: true,
                    offersLogNow: true,
                    prefill: .named(request.name, source: request.source)
                )
            }
            .navigationDestination(isPresented: $showAddDrink) {
                AddEntryView(entryType: .drink, isPushedView: true, offersLogNow: true)
            }
            .navigationDestination(isPresented: $showAddRecipe) {
                AddRecipeView(offersLogNow: true, isPushedView: true)
            }
            .navigationDestination(isPresented: $showQuickLog) {
                QuickLogView(isPushedView: true)
            }
            .navigationDestination(isPresented: $showLogWithAI) {
                LogWithAIView(isPushedView: true)
            }
            .navigationDestination(item: $entryToQuickLog) { entry in
                QuickLogView(previousEntry: entry, isPushedView: true)
            }
            .navigationDestination(item: $foodToLog) { food in
                LogEntryView(food: food, isPushedView: true)
            }
            .onChange(of: foodToLog) { oldFood, newFood in
                if newFood == nil, let oldFood {
                    onDiscardIfUnused(oldFood)
                }
            }
            .navigationDestination(item: $recipeToLog) { recipe in
                LogRecipeView(recipe: recipe, isPushedView: true)
            }
            .navigationDestination(item: $draftToResume) { draft in
                ResumedDraftView(draft: draft) {
                    guard !isFinishing else { return }
                    draftToResume = nil
                }
            }
    }
}

private struct ResumedDraftView: View {
    let draft: EntryDraft
    var onUnavailable: () -> Void

    var body: some View {
        if draft.isAvailable {
            switch draft.kind {
            case .logFood, .logRecipe:
                if let food = draft.foodItem {
                    if draft.kind == .logRecipe {
                        LogRecipeView(recipe: food, draft: draft, isPushedView: true)
                    } else {
                        LogEntryView(food: food, draft: draft, isPushedView: true)
                    }
                }
            case .quickLog:
                QuickLogView(draft: draft, isPushedView: true)
            case .aiEstimate:
                LogWithAIView(draft: draft, isPushedView: true)
            case .addRecipe:
                AddRecipeView(offersLogNow: true, isPushedView: true, draft: draft)
            case .addFood, nil:
                AddEntryView(
                    entryType: draft.entryType ?? .food,
                    isPushedView: true,
                    offersLogNow: true,
                    draft: draft
                )
            }
        } else {
            Color.clear.onAppear(perform: onUnavailable)
        }
    }
}

private struct NewEntrySheets: ViewModifier {
    @Environment(\.volumeUnit) private var volumeUnit

    @Binding var drinkToLog: FoodItem?
    @Binding var showReorderFavoritesSheet: Bool
    @Binding var entryToAddToLibrary: LoggedEntry?
    @Binding var foodToEdit: FoodItem?
    @Binding var foodToDelete: FoodItem?
    var dayStartMinutes: Int
    var onLogged: () -> Void
    var onLink: (LoggedEntry, FoodItem) -> Void
    var onDiscardIfUnused: (FoodItem) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $drinkToLog) { drink in
                let today = Calendar.current.logicalDay(for: .now, dayStartMinutes: dayStartMinutes)
                LogDrinkSheet(
                    day: today,
                    dayStartMinutes: dayStartMinutes,
                    logicalToday: today,
                    drink: drink,
                    focusesAmount: false,
                    onLogged: onLogged
                )
            }
            .onChange(of: drinkToLog) { oldDrink, newDrink in
                if newDrink == nil, let oldDrink {
                    onDiscardIfUnused(oldDrink)
                }
            }
            .sheet(isPresented: $showReorderFavoritesSheet) {
                ReorderFavoritesView()
            }
            .sheet(item: $entryToAddToLibrary) { entry in
                Group {
                    if entry.libraryEntryType == .recipe {
                        AddRecipeView(
                            prefill: entry.addRecipePrefill,
                            onCreate: { food in onLink(entry, food) }
                        )
                    } else {
                        AddEntryView(
                            entryType: entry.libraryEntryType,
                            prefill: entry.addEntryPrefill(unit: volumeUnit),
                            matchingLogsLike: entry,
                            onCreate: { food in onLink(entry, food) }
                        )
                    }
                }
                .environment(\.rootDismiss, nil)
            }
            .onChange(of: foodToEdit) { oldFood, newFood in
                if newFood == nil, let oldFood {
                    onDiscardIfUnused(oldFood)
                }
            }
            .sheet(item: $foodToEdit) { food in
                if food.type == .recipe {
                    EditRecipeView(recipe: food)
                } else {
                    EditEntryView(foodItem: food)
                }
            }
            .deleteFoodAlert(food: $foodToDelete, hidesKeptLogsFromRecents: true)
    }
}

private struct LogWithAIRow: View {
    var onOpen: () -> Void

    @State private var showsAIOffAlert = false

    var body: some View {
        if case .unavailable(let reason) = NutritionEstimator.shared.availability(for: .cloud) {
            ButtonRow(
                icon: .customSymbol("sparkles"),
                title: reason,
                textColor: .secondary
            ) {
                showsAIOffAlert = true
            }
            .allowsHitTesting(NutritionEstimator.shared.isAppleIntelligenceOff)
            .appleIntelligenceOffAlert(isPresented: $showsAIOffAlert)
        } else {
            ButtonRow(
                icon: .customSymbol("sparkles"),
                title: "Log with AI",
                action: onOpen
            )
        }
    }
}

#Preview {
    do {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: FoodItem.self,
            FavoriteEntry.self,
            ServingSizeUnit.self,
            configurations: config
        )
        let context = container.mainContext

        let food1 = FoodItem(
            name: "Oatmeal",
            servingSize: 1.0,
            servingWeight: 40.0,
            servingWeightUnit: "g",
            isAIEstimated: false,
            calories: 150.0,
            protein: 5.0,
            carbs: 27.0,
            fat: 2.5,
            fiber: 4.0,
            isCustomDefaultServing: false
        )

        let food2 = FoodItem(
            name: "Scrambled Eggs",
            servingSize: 2.0,
            servingWeight: 100.0,
            servingWeightUnit: "g",
            isAIEstimated: false,
            calories: 140.0,
            protein: 12.0,
            carbs: 1.0,
            fat: 10.0,
            fiber: 0.0,
            isCustomDefaultServing: false
        )

        context.insert(food1)
        context.insert(food2)

        let favorite1 = FavoriteEntry(orderIndex: 0, foodItem: food1)
        let favorite2 = FavoriteEntry(orderIndex: 1, foodItem: food2)

        food1.favoriteEntry = favorite1
        food2.favoriteEntry = favorite2

        context.insert(favorite1)
        context.insert(favorite2)

        return NavigationStack {
            NewEntryView()
        }
        .modelContainer(container)

    } catch {
        return Text(
            "Failed to create preview container: \(error.localizedDescription)"
        )
    }
}
