//
//  LabelScanner.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

import ImageIO
import Observation
import PhotosUI
import SwiftUI

struct LabelScanResult {
    var fill: LabelFill
    var model: EstimatorModel
    var fallbackReason: EstimatorError?
    var photos: [LabelScanPhoto]
}

struct LabelScanPhoto: Identifiable {
    let photo: LoggedPhoto
    let thumbnail: UIImage

    var id: UUID { photo.id }

    init(image: UIImage) async {
        photo = LoggedPhoto(image: image, originalData: Data(), pickerItem: nil)
        thumbnail = await image.byPreparingThumbnail(ofSize: CGSize(width: 432, height: 432)) ?? image
    }
}

struct LabelScanFailure: Identifiable, Equatable {
    var id = UUID()
    var title: String
    var message: String?

    static let noLabel = LabelScanFailure(
        title: String(localized: "Couldn't Read the Label"),
        message: String(localized: "Try a closer photo with the whole nutrition panel in view.")
    )

    static func photosUnavailable(count: Int) -> LabelScanFailure {
        LabelScanFailure(
            title: count == 1
                ? String(localized: "Couldn't Load the Photo")
                : String(localized: "Couldn't Load the Photos"),
            message: String(localized: "Check your connection or try a different photo.")
        )
    }
}

@MainActor
@Observable
final class LabelScanner {
    static let maximumPhotos = 3

    private(set) var isReading = false
    var failure: LabelScanFailure?

    private var task: Task<Void, Never>?
    private var isClosed = false

    var unavailableReason: String? {
        let estimator = NutritionEstimator.shared
        guard !estimator.availability(for: .cloud).isAvailable,
            case .unavailable(let reason) = estimator.availability(for: .onDevice)
        else { return nil }
        return reason
    }

    func scan(
        addingTo base: [LabelScanPhoto] = [],
        photoCount: Int,
        loading: @escaping @Sendable () async -> [UIImage],
        onResult: @escaping (LabelScanResult) -> Void
    ) {
        guard !isClosed else { return }
        task?.cancel()
        failure = nil
        isReading = true
        task = Task {
            var added: [LabelScanPhoto] = []
            for image in await loading() {
                added.append(await LabelScanPhoto(image: image))
            }
            let all = Array((base + added).prefix(Self.maximumPhotos))
            guard !Task.isCancelled else { return }
            guard !added.isEmpty else {
                isReading = false
                task = nil
                failure = .photosUnavailable(count: photoCount)
                return
            }
            let outcome = await Self.read(all.map(\.photo.image))
            guard !Task.isCancelled else { return }
            isReading = false
            task = nil
            switch outcome {
            case .success(var result):
                result.photos = all
                onResult(result)
            case .failure(let failure): self.failure = failure
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isReading = false
    }

    func close() {
        isClosed = true
        cancel()
    }

    private enum Outcome {
        case success(LabelScanResult)
        case failure(LabelScanFailure)
    }

    private static func read(_ images: [UIImage]) async -> Outcome {
        let photos: [EstimatorPhoto] = images.compactMap { image in
            guard let cgImage = image.cgImage else { return nil }
            return .image(cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))
        }
        let photoText = await PhotoTextReader.readLabels(photos)
        guard !Task.isCancelled else { return .failure(.noLabel) }
        let request = LabelReadRequest(photos: photos, photoText: photoText)
        do {
            let result = try await NutritionEstimator.shared.scanLabel(request)
            let text = photoText.map(\.text).joined(separator: "\n")
            let fill = result.reading.fill(text: text, check: result.model.labelTextCheck)
            guard result.reading.foundLabel, fill.hasNutrition else { return .failure(.noLabel) }
            return .success(
                LabelScanResult(fill: fill, model: result.model, fallbackReason: result.fallbackReason, photos: [])
            )
        } catch {
            let title: String =
                switch error {
                case .blocked, .refused, .tooLarge, .failed: LabelScanFailure.noLabel.title
                case .timedOut: String(localized: "Reading Took Too Long")
                default: error.title
                }
            let message: String? =
                switch error {
                case .blocked, .refused: String(localized: "Try a different photo of the label.")
                case .tooLarge: String(localized: "Try fewer photos.")
                default: error.message
                }
            return .failure(LabelScanFailure(title: title, message: message))
        }
    }

    nonisolated static func images(from items: [PhotosPickerItem]) async -> [UIImage] {
        var images: [UIImage] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                let image = await downsampled(data)
            else { continue }
            images.append(image)
        }
        return images
    }

    @concurrent
    nonisolated private static func downsampled(_ data: Data) async -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 4032,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}
