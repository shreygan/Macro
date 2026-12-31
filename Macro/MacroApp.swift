//
//  MacroApp.swift
//  Macro
//
//  Created by Shrey Gangwar on 2026-04-14.
//

import SwiftData
import SwiftUI

@main
struct MacroApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            User.self,
            FoodItem.self,
            EntrySource.self,
            CategorySource.self,
            FoodGroupSource.self,
            ServingSizeUnit.self,
            FavoriteEntry.self,
            LoggedEntry.self,
            EntryDraft.self,
            SavedLocation.self,
            RecentLocation.self,
        ])

        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: Self.cloudKitDatabase
        )

        do {
            return try ModelContainer(
                for: schema,
                configurations: [modelConfiguration]
            )
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    private static var cloudKitDatabase: ModelConfiguration.CloudKitDatabase {
        #if targetEnvironment(simulator)
        // Opened with sync on and no Apple Account signed in, iOS empties the copy.
        if CopyExporter.destination != nil { return .none }
        #endif
        return .private(CloudSyncMonitor.containerIdentifier)
    }

    @State private var syncMonitor: CloudSyncMonitor
    @State private var backupStore: CloudBackupStore

    init() {
        _ = NutritionEstimator.shared
        MacroBackupFile.removeTemporaryFiles()
        let syncMonitor = CloudSyncMonitor()
        let backupStore = CloudBackupStore()
        _syncMonitor = State(initialValue: syncMonitor)
        _backupStore = State(initialValue: backupStore)
        #if targetEnvironment(simulator)
        if let destination = CopyExporter.destination {
            CopyExporter.run(to: destination, from: sharedModelContainer.mainContext)
            return
        }
        #endif
        AutomaticBackup.register(store: backupStore, container: sharedModelContainer, syncMonitor: syncMonitor)
        let context = sharedModelContainer.mainContext
        AIEstimateJobs.shared.restoreStrandedDrafts(in: context)
        Task { await AppSeeder.seedDefaults(into: context, after: syncMonitor) }
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .textInputAutocapitalization(.never)
                .toastHost()
                .environment(syncMonitor)
                .environment(backupStore)
        }
        .modelContainer(sharedModelContainer)
    }
}
