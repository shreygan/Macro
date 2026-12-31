//
//  SortPreferences.swift
//  Macro
//
//  Created by Shrey Gangwar on 11/7/26.
//

import Foundation

enum SortPreferences {
    static let library = "librarySort"
    static let ingredientPicker = "ingredientPickerSort"
    static let drafts = "draftSort"

    static func descendingKey(for key: String) -> String {
        "\(key)Descending"
    }

    static func reset() {
        for key in [library, ingredientPicker, drafts] {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: descendingKey(for: key))
        }
    }
}
