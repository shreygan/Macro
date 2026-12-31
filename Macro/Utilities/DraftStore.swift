//
//  DraftStore.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-09-28.
//

import PhotosUI
import SwiftData
import SwiftUI

@MainActor
enum DraftStore {
    static func fetch(id: UUID?, in context: ModelContext) -> EntryDraft? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<EntryDraft>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func exists(id: UUID, in context: ModelContext) -> Bool {
        fetch(id: id, in: context) != nil
    }

    @discardableResult
    static func upsert<State: Codable & Equatable>(
        id: UUID,
        kind: DraftKind,
        type: EntryType,
        name: String,
        timestamp: Date? = nil,
        foodItem: FoodItem? = nil,
        state: State,
        photos: [LoggedPhoto] = [],
        in context: ModelContext
    ) throws -> EntryDraft {
        let draft: EntryDraft
        if let existing = fetch(id: id, in: context) {
            let isUnchanged =
                existing.kind == kind
                && existing.entryType == type
                && existing.name == name
                && existing.timestamp == timestamp
                && existing.foodItem?.id == foodItem?.id
                && existing.decodeState(State.self) == state
                && photosMatch(existing.photos ?? [], photos)
            if isUnchanged { return existing }
            draft = existing
        } else {
            draft = EntryDraft(id: id, kind: kind, type: type, name: name)
            context.insert(draft)
        }

        draft.kind = kind
        draft.entryType = type
        draft.name = name
        draft.timestamp = timestamp
        draft.foodItem = foodItem
        draft.encodeState(state)
        setPhotos(photos, of: draft, in: context)

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return draft
    }

    static func replacePhotos(
        ofDraft id: UUID,
        with photos: [LoggedPhoto],
        in context: ModelContext
    ) throws {
        guard let draft = fetch(id: id, in: context),
            !photosMatch(draft.photos ?? [], photos)
        else { return }

        setPhotos(photos, of: draft, in: context)

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    static func finishLoadingPhotos(
        ofDraft id: UUID,
        items: [PhotosPickerItem],
        cameraCapture: CameraCapture?,
        keeping loadedPhotos: [LoggedPhoto],
        in context: ModelContext,
        toastCenter: ToastCenter?
    ) {
        Task {
            guard
                let photos = await PhotoPickerCard.loadPhotos(
                    for: items,
                    keeping: loadedPhotos,
                    adding: cameraCapture
                )
            else { return }

            do {
                try replacePhotos(ofDraft: id, with: photos, in: context)
            } catch {
                toastCenter?.show(.failure(String(localized: "Couldn't Save Draft Photos")))
            }
        }
    }

    private static func setPhotos(
        _ photos: [LoggedPhoto],
        of draft: EntryDraft,
        in context: ModelContext
    ) {
        draft.photos = EntryHelper.applyPhotos(photos, replacing: draft.photos, in: context)
    }

    private static func photosMatch(
        _ stored: [EntryPhoto],
        _ photos: [LoggedPhoto]
    ) -> Bool {
        let sorted = stored.sorted { $0.displayOrder < $1.displayOrder }
        guard sorted.count == photos.count else { return false }
        return zip(sorted, photos).allSatisfy { stored, photo in
            let isSamePhoto =
                if let source = photo.sourcePhoto {
                    source === stored
                } else {
                    stored.imageData == photo.originalData
                }
            return isSamePhoto
                && stored.scale == Double(photo.scale)
                && stored.offsetX == Double(photo.offset.width)
                && stored.offsetY == Double(photo.offset.height)
        }
    }

    static func foodItems(
        for snapshots: [DraftIngredientSnapshot],
        in context: ModelContext?
    ) -> [UUID: FoodItem] {
        let ids = snapshots.compactMap(\.foodItemID)
        guard let context, !ids.isEmpty else { return [:] }

        let descriptor = FetchDescriptor<FoodItem>(
            predicate: #Predicate { ids.contains($0.id) }
        )
        let items = (try? context.fetch(descriptor)) ?? []
        return Dictionary(
            items.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    static func delete(id: UUID?, in context: ModelContext, save: Bool = true) {
        guard let draft = fetch(id: id, in: context) else { return }
        context.delete(draft)

        guard save else { return }
        do {
            try context.save()
        } catch {
            print("Failed to delete draft: \(error.localizedDescription)")
        }
    }
}
