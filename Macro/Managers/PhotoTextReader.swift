//
//  PhotoTextReader.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/27/26.
//

import CoreGraphics
import Foundation
import ImageIO
import Vision

struct PhotoText: Codable, Equatable, Sendable {
    var photo: Int
    var text: String
    var isNutritionLabel: Bool
}

enum PhotoTextReader {
    private static let labelKeywords = [
        "nutrition", "calorie", "energy", "kcal", "serving", "fat", "protein", "carbohydrate", "sodium", "sugar",
    ]
    private static let minimumKeywordHits = 3
    private static let maximumLength = 2000

    static func read(_ photos: [EstimatorPhoto]) async -> [PhotoText] {
        var readings: [PhotoText] = []
        for (index, photo) in photos.enumerated() {
            guard let text = await read(photo), !text.isEmpty else { continue }
            readings.append(PhotoText(photo: index, text: text, isNutritionLabel: isNutritionLabel(text)))
        }
        return readings
    }

    static func read(_ photo: EstimatorPhoto) async -> String? {
        await recognizeText(in: photo)
    }

    static func readLabels(_ photos: [EstimatorPhoto], locatesTable: Bool = false) async -> [PhotoText] {
        var readings: [PhotoText] = []
        for (index, photo) in photos.enumerated() {
            let region = locatesTable ? await labelRegion(in: photo) : nil
            guard let text = await recognizeText(in: photo, region: region, minimumTextHeight: labelMinimumTextHeight),
                !text.isEmpty
            else { continue }
            readings.append(PhotoText(photo: index, text: text, isNutritionLabel: isNutritionLabel(text)))
        }
        return readings
    }

    private static let labelMinimumTextHeight: Float = 0.005

    private static func recognizeText(
        in photo: EstimatorPhoto,
        region: CGRect? = nil,
        minimumTextHeight: Float? = nil
    ) async -> String? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if let minimumTextHeight {
            request.minimumTextHeightFraction = minimumTextHeight
        }
        if let region {
            request.regionOfInterest = NormalizedRect(normalizedRect: region)
        }
        let observations: [RecognizedTextObservation]
        do {
            switch photo {
            case .image(let image, let orientation):
                observations = try await request.perform(on: image, orientation: orientation)
            case .file(let url):
                observations = try await request.perform(on: url, orientation: fileOrientation(url))
            }
        } catch {
            return nil
        }
        let text = lines(from: observations).joined(separator: "\n")
        return String(text.prefix(maximumLength))
    }

    private static func labelRegion(in photo: EstimatorPhoto) async -> CGRect? {
        let request = RecognizeDocumentsRequest()
        let observations: [DocumentObservation]
        do {
            switch photo {
            case .image(let image, let orientation):
                observations = try await request.perform(on: image, orientation: orientation)
            case .file(let url):
                observations = try await request.perform(on: url, orientation: fileOrientation(url))
            }
        } catch {
            return nil
        }
        guard let table = observations.first?.document.tables.max(by: { $0.rows.count < $1.rows.count })
        else { return nil }
        let points = table.boundingRegion.normalizedPoints
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
            let minY = points.map(\.y).min(), let maxY = points.map(\.y).max()
        else { return nil }
        let width = Double(maxX - minX)
        let height = Double(maxY - minY)
        let region = CGRect(
            x: Double(minX) - width * 0.1,
            y: Double(minY) - height * 0.05,
            width: width * 1.2,
            height: height * 1.5
        )
        return region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    static func isNutritionLabel(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return labelKeywords.filter { lowercased.contains($0) }.count >= minimumKeywordHits
    }

    private static func lines(from observations: [RecognizedTextObservation]) -> [String] {
        let boxes = observations.compactMap { observation -> (rect: CGRect, text: String)? in
            let text = observation.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (observation.boundingBox.cgRect, text)
        }
        .sorted { $0.rect.midY > $1.rect.midY }

        var rows: [[(rect: CGRect, text: String)]] = []
        for box in boxes {
            if let last = rows.last?.last,
                abs(last.rect.midY - box.rect.midY) < min(last.rect.height, box.rect.height) / 2
            {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
            }
        }
        return rows.map { row in
            row.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: "  ")
        }
    }

    private static func fileOrientation(_ url: URL) -> CGImagePropertyOrientation? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let raw = properties[kCGImagePropertyOrientation] as? UInt32
        else { return nil }
        return CGImagePropertyOrientation(rawValue: raw)
    }
}
