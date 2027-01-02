//
//  BackgroundAssertion.swift
//  Macro
//
//  Created by Shrey Gangwar on 2027-01-01.
//

import UIKit

@MainActor
final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid
    private var observer: (any NSObjectProtocol)?
    private(set) var didEnterBackground = false

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didEnterBackground = true }
        }
    }

    func end() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
