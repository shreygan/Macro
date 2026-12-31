//
//  CopyExporter.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-12-31.
//

#if targetEnvironment(simulator)
import Foundation
import SwiftData

// For Tools/copy-to-backup.sh, which turns a copy of the real app's database into a backup file.
enum CopyExporter {
    static let destination = ProcessInfo.processInfo.environment["EXPORT_COPY_TO"].map { URL(fileURLWithPath: $0) }

    static func run(to url: URL, from context: ModelContext) {
        Task {
            do {
                let backup = try await MacroBackupFile.create(from: context, at: url).backup
                print("EXPORTED \(backup.logs.count) \(backup.foods.count) \(backup.photoSlices.count)")
                exit(0)
            } catch {
                print("FAILED \(error)")
                exit(1)
            }
        }
    }
}
#endif
