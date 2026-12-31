//
//  SheetScrollPressFix.swift
//  Macro
//

import SwiftUI

extension View {
    /// Inside a swipe-dismissable sheet, scrolling doesn't cancel a held button press, so the row
    /// fires when the finger lifts. An empty drag on the ScrollView restores the cancel. It also
    /// blocks `.reorderable()` holds, so with ReorderableRows apply it to the buttons instead.
    /// ButtonRow applies it to itself.
    func cancelsPressesOnScroll() -> some View {
        gesture(DragGesture(minimumDistance: 0))
    }
}
