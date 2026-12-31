//
//  EntryKind.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/9/26.
//

import Foundation
import FoundationModels

@Generable
enum EntryKind: String, Codable, Sendable {
    case drinksOnly
    case hasFood
}

@Generable(description: "Whether everything the person had is drinks")
struct EntryKindAnswer: Sendable {
    @Guide(description: "drinksOnly only when everything the person had is drinks; hasFood when they had anything to eat or you are unsure")
    var kind: EntryKind

    @Guide(description: "One short sentence on why")
    var reason: String
}

struct EntryRouteResult: Sendable {
    var kind: EntryKind
    var reason: String?
    var duration: Duration
    var fallback: EstimatorError? = nil
}
