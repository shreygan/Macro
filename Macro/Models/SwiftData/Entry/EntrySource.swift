//
//  EntrySource.swift
//  Macro
//
//  Created by Shrey Gangwar on 5/10/26.
//

import Foundation
import SwiftData

@Model
class EntrySource {
    var id: UUID = UUID()
    var source: String = ""
    var isDefault: Bool = false
    var displayOrder: Int = 0
    var isHidden: Bool = false

    @Relationship(deleteRule: .nullify, inverse: \FoodItem.source)
    var foods: [FoodItem]? = []

    @Relationship(deleteRule: .nullify, inverse: \LoggedEntry.source)
    var logs: [LoggedEntry]? = []

    init(
        source: String,
        isDefault: Bool = false,
        displayOrder: Int,
        isHidden: Bool = false
    ) {
        self.source = source
        self.isDefault = isDefault
        self.displayOrder = displayOrder
        self.isHidden = isHidden
    }
}

extension EntrySource {
    static func matchingName(for name: String, in sources: [EntrySource]) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = matchWords(trimmed)
        guard !words.isEmpty else { return trimmed }

        if let exact = sources.first(where: { matchWords($0.source) == words }) {
            return exact.source
        }
        let prefixed = sources.filter { source in
            let sourceWords = matchWords(source.source)
            return sourceWords.count > words.count && Array(sourceWords.prefix(words.count)) == words
        }
        return prefixed.min(by: { $0.source.count < $1.source.count })?.source ?? trimmed
    }

    private static func matchWords(_ name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("'", with: "")
            .replacing("’", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }
}
