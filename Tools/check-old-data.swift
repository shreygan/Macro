//
//  check-old-data.swift
//  Tools
//
//  Created by Shrey Gangwar on 2027-01-01.
//

import SwiftData
import UIKit

// Compiled by check-old-data.sh together with Macro's own code and a generated `appModels`.
@MainActor
enum OldDataCheck {
    static func run(_ path: String, in work: URL) async -> String {
        let url = URL(fileURLWithPath: path)
        do {
            return url.pathExtension == "store"
                ? try await open(url)
                : try await restore(url, in: work)
        } catch {
            return "FAILED \((error as? LocalizedError)?.errorDescription ?? "\(error)")"
        }
    }

    private static func restore(_ url: URL, in work: URL) async throws -> String {
        let file = try MacroBackupFile.open(url)
        let container = try container(at: work.appendingPathComponent("\(UUID().uuidString).store"))
        let summary = try await BackupRestorer(context: container.mainContext).restore(file, mode: .replace)
        let restored = try await contents(of: container)

        let backup = file.backup
        let photos = backup.photoSlices.count { $0.length > 0 }
        guard summary.foods == backup.foods.count else { return "FAILED restored \(summary.foods) of \(backup.foods.count) foods" }
        guard restored.logs.count == backup.logs.count else { return "FAILED restored \(restored.logs.count) of \(backup.logs.count) logs" }
        guard summary.photos == photos else { return "FAILED restored \(summary.photos) of \(photos) photos" }
        guard abs(calories(restored) - calories(backup)) < 0.01 else { return "FAILED the logs' calories changed" }
        return "OPENED \(backup.logs.count) \(backup.foods.count) \(photos)"
    }

    private static func open(_ url: URL) async throws -> String {
        let container = try container(at: url)
        let backup = try await contents(of: container)
        let photos = try container.mainContext.fetchCount(FetchDescriptor<EntryPhoto>())
        return "OPENED \(backup.logs.count) \(backup.foods.count) \(photos)"
    }

    private static func container(at url: URL) throws -> ModelContainer {
        try ModelContainer(
            for: Schema(appModels),
            configurations: ModelConfiguration(url: url, cloudKitDatabase: .none)
        )
    }

    private static func contents(of container: ModelContainer) async throws -> MacroBackup {
        let file = try await MacroBackupFile.create(
            from: container.mainContext,
            includePhotos: false,
            at: MacroBackupFile.temporaryURL()
        )
        defer { file.remove() }
        return file.backup
    }

    private static func calories(_ backup: MacroBackup) -> Double {
        backup.logs.reduce(0) { $0 + $1.calories }
    }
}

final class CheckSceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        Task {
            let arguments = CommandLine.arguments
            print(await OldDataCheck.run(arguments[1], in: URL(fileURLWithPath: arguments[2])))
            exit(0)
        }
    }
}

// Restoring asks iOS for background time, which needs a running app.
@main
final class CheckAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = CheckSceneDelegate.self
        return configuration
    }
}
