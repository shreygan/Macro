//
//  MacroEstimator.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/10/26.
//

import Observation
import SwiftUI

@MainActor
@Observable
final class MacroEstimator {
    private(set) var isEstimating = false
    var error: EstimatorError?

    private var task: Task<Void, Never>?
    private var isClosed = false

    func estimate(_ request: FoodEstimateRequest, onResult: @escaping (FoodEstimate, String) -> Void) {
        guard !isClosed, task == nil else { return }
        error = nil
        isEstimating = true
        task = Task {
            do throws(EstimatorError) {
                let result = try await NutritionEstimator.shared.estimateFood(request)
                guard !Task.isCancelled else { return }
                isEstimating = false
                task = nil
                onResult(result.estimate, request.details)
            } catch {
                guard !Task.isCancelled else { return }
                isEstimating = false
                task = nil
                if error != .cancelled {
                    self.error = error
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isEstimating = false
    }

    func close() {
        isClosed = true
        cancel()
    }
}
