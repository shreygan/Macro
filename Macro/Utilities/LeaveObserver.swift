//
//  LeaveObserver.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/15/26.
//

import SwiftUI
import UIKit

enum LeaveKind {
    case back
    case dismiss
}

private final class LeaveObserverController: UIViewController {
    var onLeave: (LeaveKind) -> Void = { _ in }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard let coordinator = transitionCoordinator,
            let destination = coordinator.viewController(forKey: .to),
            !destination.isBeingPresented,
            !destination.isMovingToParent
        else { return }

        let kind: LeaveKind =
            navigationController != nil && destination.navigationController === navigationController
            ? .back : .dismiss
        if coordinator.isInteractive {
            coordinator.notifyWhenInteractionChanges { [weak self] context in
                guard !context.isCancelled else { return }
                self?.onLeave(kind)
            }
        } else {
            onLeave(kind)
        }
    }
}

private struct LeaveObserver: UIViewControllerRepresentable {
    let onLeave: (LeaveKind) -> Void

    func makeUIViewController(context: Context) -> LeaveObserverController {
        let controller = LeaveObserverController()
        controller.view.isUserInteractionEnabled = false
        controller.onLeave = onLeave
        return controller
    }

    func updateUIViewController(_ controller: LeaveObserverController, context: Context) {
        controller.onLeave = onLeave
    }
}

extension View {
    func onLeave(perform action: @escaping () -> Void) -> some View {
        background(LeaveObserver(onLeave: { _ in action() }).frame(width: 0, height: 0))
    }

    func onLeave(withKind action: @escaping (LeaveKind) -> Void) -> some View {
        background(LeaveObserver(onLeave: action).frame(width: 0, height: 0))
    }
}
