//
//  Binding+Selects.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/27/26.
//

import SwiftUI

extension Binding where Value: Equatable {
    func selects(_ option: Value) -> Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue == option },
            set: { isOn in
                if isOn { wrappedValue = option }
            }
        )
    }
}
