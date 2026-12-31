//
//  LogSaveOption.swift
//  Macro
//
//  Created by Shrey Gangwar on 7/28/26.
//

import Foundation

enum LogSaveOption: String, CaseIterable, Identifiable {
    case logOnly = "Log Only"
    case updateOriginal = "Log & Update"
    case saveAsNew = "Log & Save New"
    var id: Self { self }
}

extension LogSaveOption {
    var subtitle: String {
        switch self {
        case .logOnly: ""
        case .updateOriginal: String(localized: "Updates Library")
        case .saveAsNew: String(localized: "Adds Copy to Library")
        }
    }
}
