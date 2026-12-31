//
//  LogWithAIView.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-10-27.
//

import PhotosUI
import SwiftData
import SwiftUI

struct LogWithAIView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.toastCenter) private var toastCenter

    var isPushedView: Bool = false
    var estimator: NutritionEstimator = .shared
    var jobs: AIEstimateJobs = .shared

    @State private var description: String
    @State private var photos: [LoggedPhoto]
    @State private var isLoadingPhotos = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pendingCameraCapture: CameraCapture?
    @State private var isPhotoCoverShown = false
    @State private var photoLocation: EntryLocation?
    @State private var pendingLocationLookup: UUID?
    @State private var contentWidth: CGFloat = 0

    @State private var draftID: UUID
    @State private var startedAt: Date
    private let isResumedDraft: Bool
    @State private var didFinish = false

    @State private var failure: Failure?
    @State private var lastResult: CachedResult?
    @State private var quickLogEstimate: QuickLogEstimate?
    @State private var showQuickLog = false
    @State private var quickLogState: LogEntryDraftState?
    @State private var carriedNote: String
    @State private var previous: AIEstimatePrevious?
    @State private var isStartingEstimate = false
    @State private var route: AIEstimateRoute?
    @State private var routedState: Data?
    @State private var routedFood: FoodItem?
    @State private var showRouted = false
    @State private var isDrinkResult = false
    @State private var promptVersion: String?

    private struct CachedResult {
        var input: AIEstimateInput
        var estimate: MealEstimate
    }

    private struct Failure: Equatable {
        var title: String
        var message: String?
        var resetDate: Date?
        var isQuotaReached = false

        var displayMessage: String? {
            guard let resetDate else { return message }
            guard resetDate > .now else { return nil }
            return AIStatusRow.resetText(resetDate)
        }
    }

    private struct FailureRow: View {
        var failure: Failure

        var body: some View {
            TimelineView(.everyMinute) { _ in
                BaseRowLayout(
                    icon: .customSymbol("exclamationmark.circle", tint: .orange),
                    title: failure.title,
                    subtitle: failure.displayMessage
                ) {
                    Spacer()
                }
            }
        }
    }

    init(draft: EntryDraft? = nil, isPushedView: Bool = false) {
        self.isPushedView = isPushedView
        var state = draft?.decodeState(AIEstimateDraftState.self)
        if let draft, !AIEstimateJobs.shared.isRunning(draft.id) {
            state?.restorePrevious()
        }
        _previous = State(initialValue: state?.previous)
        let restoredPhotos = EntryHelper.loggedPhotos(from: draft?.photos)
        let description = state?.description ?? ""
        _description = State(initialValue: description)
        _photos = State(initialValue: restoredPhotos)
        let restoredInput = Self.input(
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            photos: restoredPhotos
        )
        let estimateInput = state?.estimateInput ?? restoredInput
        _lastResult = State(
            initialValue: state?.estimate.map { CachedResult(input: estimateInput, estimate: $0) }
        )
        _quickLogState = State(initialValue: state?.quickLog)
        _route = State(initialValue: state?.route)
        _isDrinkResult = State(initialValue: state?.isDrink == true)
        _promptVersion = State(initialValue: state?.promptVersion)
        _routedState = State(initialValue: state?.routedState)
        _carriedNote = State(initialValue: state?.carriedNote ?? "")
        _photoLocation = State(initialValue: state?.location)
        let startedAt = state?.startedAt ?? Date()
        _draftID = State(initialValue: draft?.id ?? UUID())
        _startedAt = State(initialValue: startedAt)
        self.isResumedDraft = draft != nil

        let isCurrent = state?.estimate != nil && estimateInput == restoredInput
        let routedFood = isCurrent ? state?.route?.lookUpFood(in: draft?.modelContext) : nil
        if isCurrent, routedFood == nil {
            _route = State(initialValue: nil)
            _routedState = State(initialValue: nil)
        }
        if let routedFood {
            _routedFood = State(initialValue: routedFood)
            _showRouted = State(initialValue: true)
        } else if isCurrent, let estimate = state?.estimate {
            _quickLogEstimate = State(
                initialValue: QuickLogEstimate(
                    estimate: estimate,
                    description: restoredInput.description,
                    source: estimate.source,
                    photos: restoredPhotos,
                    capturedAt: Self.photoTime(of: restoredPhotos) ?? startedAt,
                    location: state?.location,
                    savedState: state?.quickLog,
                    note: state?.carriedNote ?? "",
                    isDrink: state?.quickLog == nil && state?.isDrink == true
                )
            )
            _showQuickLog = State(initialValue: true)
        }
    }

    private static func input(description: String, photos: [LoggedPhoto]) -> AIEstimateInput {
        AIEstimateInput(description: description, photoKeys: photos.map(\.originalData.count))
    }

    private static let mealPhotoWindow: TimeInterval = 3 * 60 * 60

    private static func mealPhotos(_ photos: [LoggedPhoto]) -> [LoggedPhoto] {
        let now = Date.now
        guard let newest = photos.compactMap(\.capturedAt).filter({ $0 <= now }).max() else { return photos }
        return photos.filter { photo in
            guard let capturedAt = photo.capturedAt else { return true }
            return capturedAt <= now && newest.timeIntervalSince(capturedAt) <= mealPhotoWindow
        }
    }

    private static func photoTime(of photos: [LoggedPhoto]) -> Date? {
        mealPhotos(photos).compactMap(\.capturedAt).filter { $0 <= .now }.min()
    }

    private static func locatedPhoto(in photos: [LoggedPhoto]) -> LoggedPhoto? {
        mealPhotos(photos).first { $0.coordinate != nil }
    }

    private var trimmedDescription: String {
        description.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasContent: Bool {
        !photos.isEmpty || !trimmedDescription.isEmpty
    }

    private var draftName: String {
        draftState.displayName
    }

    private var draftState: AIEstimateDraftState {
        AIEstimateDraftState(
            description: description,
            startedAt: startedAt,
            estimate: lastResult?.estimate,
            location: photoLocation,
            estimateInput: lastResult?.input,
            quickLog: lastResult == nil ? nil : quickLogState,
            carriedNote: carriedNote.isEmpty ? nil : carriedNote,
            previous: previous,
            route: lastResult == nil ? nil : route,
            routedState: lastResult == nil ? nil : routedState,
            isDrink: lastResult != nil && isDrinkResult ? true : nil,
            promptVersion: lastResult == nil ? nil : promptVersion
        )
    }

    private var isDraftGone: Bool {
        isResumedDraft && !DraftStore.exists(id: draftID, in: modelContext)
    }

    @discardableResult
    private func saveDraft() -> Bool {
        guard !isDraftGone else { return false }
        do {
            let draft = try DraftStore.upsert(
                id: draftID,
                kind: .aiEstimate,
                type: .food,
                name: draftName,
                timestamp: photoTime ?? startedAt,
                state: draftState,
                photos: photos,
                in: modelContext
            )
            EntryHelper.linkPhotos(&photos, to: draft.photos)
            return true
        } catch {
            toastCenter?.show(.failure(String(localized: "Couldn't Save Draft")))
            return false
        }
    }

    private func handleClose() {
        guard !showQuickLog, !showRouted, !isPhotoCoverShown else { return }
        finishFlow()
    }

    private func finishFlow() {
        guard !didFinish else { return }
        didFinish = true
        jobs.detach(draftID)
        guard !isDraftGone else { return }
        beginEstimate()

        guard hasContent || isLoadingPhotos else {
            DraftStore.delete(id: draftID, in: modelContext)
            return
        }
        guard saveDraft() else { return }
        finishLoadingDraftPhotos()
        guard !isResumedDraft else { return }
        toastCenter?.show(
            .draftSaved(
                id: draftID,
                name: draftName.isEmpty ? String(localized: "Log with AI") : draftName,
                detail: isEstimating ? String(localized: "Estimating…") : nil,
                in: modelContext,
                presenter: toastCenter
            )
        )
    }

    private func finishLoadingDraftPhotos() {
        guard isLoadingPhotos else { return }
        DraftStore.finishLoadingPhotos(
            ofDraft: draftID,
            items: pickerItems,
            cameraCapture: pendingCameraCapture,
            keeping: photos,
            in: modelContext,
            toastCenter: toastCenter
        )
    }

    private func autoSaveDraft() {
        guard !didFinish else { return }
        if hasContent {
            saveDraft()
        } else if !isLoadingPhotos {
            DraftStore.delete(id: draftID, in: modelContext)
        }
    }

    private var currentInput: AIEstimateInput {
        Self.input(description: trimmedDescription, photos: photos)
    }

    private func saveFromQuickLog(
        _ state: LogEntryDraftState,
        photos newPhotos: [LoggedPhoto],
        kind: LeaveKind?,
        hasChanges: Bool
    ) {
        if hasChanges || quickLogState != nil {
            quickLogState = state
        }
        keepResultPhotos(newPhotos)
        if kind == .dismiss {
            finishFlow()
        } else {
            saveDraft()
        }
    }

    private func autosaveRoutedPage(_ shared: LogSharedFields) {
        routedState = shared.state
        keepResultPhotos(shared.photos)
        saveDraft()
    }

    private func saveFromRoutedPage(_ shared: LogSharedFields, kind: LeaveKind) {
        routedState = shared.state
        keepResultPhotos(shared.photos)
        if let routedFood {
            BuiltInCatalog.discardIfUnused(routedFood, in: modelContext)
        }
        if kind == .dismiss {
            finishFlow()
        } else {
            saveDraft()
        }
    }

    private func keepResultPhotos(_ newPhotos: [LoggedPhoto]) {
        if newPhotos.map(\.originalData) != photos.map(\.originalData) {
            let wasCurrent = lastResult?.input == currentInput
            photos = newPhotos
            if wasCurrent, let estimate = lastResult?.estimate {
                lastResult = CachedResult(input: currentInput, estimate: estimate)
            }
        } else if zip(newPhotos, photos).contains(where: { $0.scale != $1.scale || $0.offset != $1.offset }) {
            photos = newPhotos
        }
    }

    private var isEstimating: Bool {
        isStartingEstimate || jobs.isRunning(draftID)
            || (isPhotoCoverShown && jobs.outcomes[draftID] != nil)
    }

    private var showsEstimateSpinner: Bool {
        isEstimating || showQuickLog || showRouted
    }

    private var isAvailable: Bool {
        estimator.availability(for: .cloud).isAvailable
    }

    private var canEstimate: Bool {
        hasContent && !isLoadingPhotos && !isEstimating
            && (isAvailable || lastResult?.input == currentInput)
    }

    private var photoTime: Date? {
        Self.photoTime(of: photos)
    }

    private var photoCoordinateKey: String {
        Self.locatedPhoto(in: photos)?.coordinate.map { "\($0.latitude),\($0.longitude)" } ?? ""
    }

    private func resolvePhotoLocation() async {
        guard let photo = Self.locatedPhoto(in: photos), let coordinate = photo.coordinate else {
            photoLocation = nil
            return
        }
        let saved = (try? modelContext.fetch(FetchDescriptor<SavedLocation>())) ?? []
        let accuracy = PhotoPlaceNamer.Accuracy.photo(photo.horizontalAccuracy)
        if let known = PhotoPlaceNamer.knownLocation(at: coordinate, accuracy: accuracy, savedLocations: saved) {
            photoLocation = known
            return
        }
        let lookup = UUID()
        pendingLocationLookup = lookup
        defer { if pendingLocationLookup == lookup { pendingLocationLookup = nil } }
        let location = await PhotoPlaceNamer.location(
            at: coordinate,
            accuracy: accuracy,
            savedLocations: saved
        )
        guard !Task.isCancelled else { return }
        photoLocation = location
    }

    private func estimatorPhotos() -> [EstimatorPhoto] {
        photos.compactMap { photo in
            guard let image = photo.image.cgImage else { return nil }
            return .image(image, orientation: CGImagePropertyOrientation(photo.image.imageOrientation))
        }
    }

    private func estimate() {
        if let lastResult, lastResult.input == currentInput {
            openResult(with: lastResult.estimate, rechecksLibrary: true)
            return
        }

        withAnimation(.snappy) {
            failure = nil
            isStartingEstimate = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            // The photo's place goes into the prompt; give a running lookup a moment instead of sending without it.
            let deadline = ContinuousClock.now + .seconds(1.5)
            while pendingLocationLookup != nil, isStartingEstimate, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(100))
            }
            beginEstimate()
        }
    }

    private func beginEstimate() {
        guard isStartingEstimate else { return }
        let input = currentInput
        let hadResult = lastResult != nil
        let previousNote = carriedNote
        if let lastResult {
            previous = AIEstimatePrevious(
                estimate: lastResult.estimate,
                estimateInput: lastResult.input,
                quickLog: quickLogState,
                route: route,
                routedState: routedState,
                isDrink: isDrinkResult ? true : nil,
                promptVersion: promptVersion
            )
        }
        if let note = route == nil ? quickLogState?.notes.newNote : Self.routedNote(in: routedState) {
            carriedNote = note
        }
        quickLogState = nil
        route = nil
        routedState = nil
        isDrinkResult = false
        promptVersion = nil
        lastResult = nil
        guard saveDraft() else {
            carriedNote = previousNote
            if hadResult { restorePrevious() }
            withAnimation(.snappy) { isStartingEstimate = false }
            return
        }
        let request = MealEstimateRequest(
            description: input.description,
            photos: estimatorPhotos(),
            locationName: photoLocation.flatMap { $0.isNamedPlace ? $0.name : nil },
            capturedAt: photoTime
        )
        jobs.start(
            draftID: draftID,
            request: request,
            input: input,
            in: modelContext,
            estimator: estimator,
            presenter: toastCenter
        )
        isStartingEstimate = false
    }

    private func cancelEstimate() {
        withAnimation(.snappy) { isStartingEstimate = false }
        jobs.cancel(draftID)
        restorePrevious()
    }

    private func restorePrevious() {
        guard let previous else { return }
        lastResult = CachedResult(input: previous.estimateInput, estimate: previous.estimate)
        quickLogState = previous.quickLog
        route = previous.route
        routedState = previous.routedState
        isDrinkResult = previous.isDrink == true
        promptVersion = previous.promptVersion
        self.previous = nil
        saveDraft()
    }

    private static func routedNote(in state: Data?) -> String? {
        struct RoutedNotes: Decodable { var notes: DraftNoteState }
        return state.flatMap { try? JSONDecoder().decode(RoutedNotes.self, from: $0) }?.notes.newNote
    }

    private func consumeOutcome(opensQuickLog: Bool) {
        guard let outcome = jobs.takeOutcome(for: draftID) else { return }
        switch outcome {
        case .estimated(let estimate, let version):
            lastResult = CachedResult(input: currentInput, estimate: estimate)
            promptVersion = version
            quickLogState = nil
            routedState = nil
            let saved = DraftStore.fetch(id: draftID, in: modelContext)?.decodeState(AIEstimateDraftState.self)
            if let saved, saved.estimate == estimate {
                route = saved.route
                isDrinkResult = saved.isDrink == true
            } else {
                route = AIEstimateRouter.route(for: estimate, in: modelContext)
                isDrinkResult = AIEstimateRouter.isDrinkOnly(estimate, in: modelContext)
            }
            previous = nil
            if opensQuickLog { openResult(with: estimate) }
        case .failed(let title, let message, let resetDate, _, let isQuotaReached):
            restorePrevious()
            withAnimation(.snappy) {
                failure = Failure(
                    title: title,
                    message: message,
                    resetDate: resetDate,
                    isQuotaReached: isQuotaReached
                )
            }
        }
    }

    private func openResult(with estimate: MealEstimate, rechecksLibrary: Bool = false) {
        if rechecksLibrary, route == nil, quickLogState == nil {
            route = AIEstimateRouter.route(for: estimate, in: modelContext)
            isDrinkResult = AIEstimateRouter.isDrinkOnly(estimate, in: modelContext)
        }
        if let food = route?.food(in: modelContext) {
            saveDraft()
            routedFood = food
            showRouted = true
            return
        }
        route = nil
        routedState = nil
        openQuickLog(with: estimate)
    }

    private func storeRoutedFood() {
        guard showRouted, let routedFood, !BuiltInCatalog.isStored(routedFood) else { return }
        self.routedFood = try? BuiltInCatalog.stored(routedFood, in: modelContext)
        if self.routedFood == nil {
            showRouted = false
        }
    }

    private var routedPrefill: LogPortionPrefill? {
        route?.prefill(
            timestamp: photoTime ?? startedAt,
            location: photoLocation.map { .place($0) } ?? LocationSelection.defaultForNewLog(food: routedFood, repeating: nil),
            note: carriedNote,
            photos: photos
        )
    }

    private var routedFlow: LogEntryFlow {
        LogEntryFlow(
            parentDraftID: draftID,
            savedState: routedState,
            subtitle: routedFood.flatMap { route?.subtitle(for: $0) },
            onLogged: { didFinish = true },
            onLeave: saveFromRoutedPage,
            onAutosave: autosaveRoutedPage
        )
    }

    private func openQuickLog(with estimate: MealEstimate) {
        saveDraft()
        quickLogEstimate = QuickLogEstimate(
            estimate: estimate,
            description: trimmedDescription,
            source: estimate.source,
            photos: photos,
            capturedAt: photoTime ?? startedAt,
            location: photoLocation,
            savedState: quickLogState,
            note: carriedNote,
            isDrink: quickLogState == nil && isDrinkResult
        )
        showQuickLog = true
    }

    private var estimatingCard: some View {
        Card {
            BaseRowLayout(
                icon: .customSymbol("sparkles", tint: .accentColor),
                title: String(localized: "Estimating…"),
                subtitle: trimmedDescription.isEmpty
                    ? String(localized: "Tip: Descriptions improve accuracy")
                    : String(localized: "This usually takes a few seconds")
            ) {
                Spacer()
                Button(action: cancelEstimate) {
                    Text("Cancel")
                        .font(.rowButton)
                        .padding(.horizontal, 14)
                        .frame(height: RowMetrics.controlHeight)
                        .background(Color.controlFill, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .symbolEffect(.breathe.byLayer, options: .repeat(.continuous))
        }
        .padding([.leading, .trailing])
        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
    }

    @ViewBuilder
    private var statusCard: some View {
        if isEstimating {
            estimatingCard
        } else if let failure, !(failure.isQuotaReached && AIStatusRow().hasStatus) {
            Card {
                FailureRow(failure: failure)
            }
            .padding([.leading, .trailing])
            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
        } else if AIStatusRow().hasStatus {
            Card {
                AIStatusRow()
            }
            .padding([.leading, .trailing])
            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
        }
    }

    private var descriptionCard: some View {
        Card("Description") {
            WrappedInputRow(
                placeholder: String(localized: "What did you have, and how much?"),
                text: $description
            )
        }
        .padding([.leading, .trailing])
    }

    private var tipsCard: some View {
        Card("What Helps") {
            RowGroup(.divider) {
                tipRow(
                    symbol: "scalemass",
                    title: String(localized: "Amounts"),
                    example: String(localized: "2 slices, 150 g, had half the bowl")
                )
                tipRow(
                    symbol: "text.viewfinder",
                    title: String(localized: "Label Photos"),
                    example: String(localized: "Add a photo of the label or package")
                )
                tipRow(
                    symbol: "drop",
                    title: String(localized: "Extras & Sauces"),
                    example: String(localized: "Cooked in 1 tbsp oil, 2 sides of ranch")
                )
                tipRow(
                    symbol: "waterbottle",
                    title: String(localized: "Drinks"),
                    example: String(localized: "Half a 500 ml bottle, a large iced latte")
                )
                tipRow(
                    symbol: "fork.knife",
                    title: String(localized: "Only What You Had"),
                    example: String(localized: "Just the wings, not the fries")
                )
                tipRow(
                    symbol: "thermometer.medium",
                    title: String(localized: "Raw or Cooked"),
                    example: String(localized: "80 g dry pasta, 150 g cooked rice")
                )
            }
        }
        .padding([.leading, .trailing])
    }

    private func tipRow(symbol: String, title: String, example: String) -> some View {
        BaseRowLayout(
            icon: .customSymbol(symbol, tint: .accentColor),
            title: title,
            subtitle: example
        ) {
            Spacer()
        }
    }

    private var form: some View {
        ZStack {
            Color.background.ignoresSafeArea()

            ScrollView {
                VStack {
                    Text("Describe what you had and add photos. The more detail, the more accurate the estimate. Sent privately to Apple Private Cloud Compute, with where your photos were taken.")
                        .font(.subtitle)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                        .padding(.bottom, 4)
                        .multilineTextAlignment(.center)

                    statusCard
                        .padding(.bottom)

                    descriptionCard
                        .id(contentWidth)
                        .disabled(isEstimating)

                    PhotoPickerCard(
                        images: $photos,
                        isLoading: $isLoadingPhotos,
                        isEditing: !isEstimating,
                        onPickerItemsChange: { pickerItems = $0 },
                        onCameraCaptureChange: { pendingCameraCapture = $0 },
                        onCoverChange: { isShown in
                            if isShown { isPhotoCoverShown = true }
                        },
                        onCoverDismiss: {
                            isPhotoCoverShown = false
                            guard !didFinish else { return }
                            consumeOutcome(opensQuickLog: true)
                        }
                    )
                    .disabled(isEstimating && photos.isEmpty)

                    tipsCard

                    Spacer()
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width.rounded() }) { width in
                contentWidth = width
            }
            .withCustomKeyboardToolbar()
            .navigationTitle("Log with AI")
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

                if showsEstimateSpinner {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {} label: {
                            ProgressView()
                                .tint(.white)
                        }
                        .tint(Color.accentColor)
                        .buttonStyle(.glassProminent)
                        .allowsHitTesting(false)
                        .accessibilityLabel("Estimating")
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Estimate", action: estimate)
                            .tint(Color.accentColor)
                            .buttonStyle(.glassProminent)
                            .disabled(!canEstimate)
                    }
                }
            }
            .navigationDestination(isPresented: $showQuickLog) {
                if let quickLogEstimate {
                    QuickLogView(
                        estimate: quickLogEstimate,
                        parentDraftID: draftID,
                        isPushedView: true,
                        onLogged: { didFinish = true },
                        onSave: saveFromQuickLog
                    )
                }
            }
            .navigationDestination(isPresented: $showRouted) {
                if let routedFood, let routedPrefill {
                    Group {
                        if routedFood.type == .recipe {
                            LogRecipeView(recipe: routedFood, isPushedView: true, prefill: routedPrefill, flow: routedFlow)
                        } else {
                            LogEntryView(food: routedFood, isPushedView: true, prefill: routedPrefill, flow: routedFlow)
                        }
                    }
                    .onAppear { storeRoutedFood() }
                }
            }
        }
        .task(id: photoCoordinateKey) { await resolvePhotoLocation() }
        .onChange(of: currentInput) {
            guard failure != nil else { return }
            withAnimation(.snappy) { failure = nil }
        }
        .onChange(of: jobs.outcomes[draftID]) { _, outcome in
            guard outcome != nil, !didFinish, !isPhotoCoverShown else { return }
            consumeOutcome(opensQuickLog: true)
        }
        .onAppear {
            jobs.attach(draftID)
            storeRoutedFood()
            consumeOutcome(opensQuickLog: false)
            estimator.prewarmRouter()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background { autoSaveDraft() }
        }
        .onLeave { handleClose() }
        .onDisappear {
            if !isPhotoCoverShown { jobs.detach(draftID) }
            handleClose()
        }
        .onDraftDeleted(id: draftID, isEnabled: isResumedDraft) {
            guard !didFinish, !showQuickLog, !showRouted else { return }
            didFinish = true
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
            .environment(\.rootDismiss, { dismiss() })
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
            SavedLocation.self,
            EntryDraft.self,
            configurations: config
        )
        container.mainContext.insert(ServingSizeUnit(unit: "serving", isDefault: true, displayOrder: 1))

        return LogWithAIView()
            .modelContainer(container)
    } catch {
        return Text("Failed to create preview: \(error.localizedDescription)")
    }
}
