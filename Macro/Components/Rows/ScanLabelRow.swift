//
//  ScanLabelRow.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

import PhotosUI
import SwiftUI

struct ScanLabelRow: View {
    @Bindable var scanner: LabelScanner
    var scannedPhotos: [LabelScanPhoto] = []
    var topPadding: CGFloat = 8
    var bottomPadding: CGFloat = 16
    var onResult: (LabelScanResult) -> Void

    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isAdding = false
    @State private var showsAIOffAlert = false

    private var librarySelectionCount: Int {
        isAdding ? LabelScanner.maximumPhotos - scannedPhotos.count : LabelScanner.maximumPhotos
    }

    private enum DisplayState: Equatable {
        case idle
        case reading
        case unavailable(String)
    }

    private var displayState: DisplayState {
        if let reason = scanner.unavailableReason { return .unavailable(reason) }
        return scanner.isReading ? .reading : .idle
    }

    var body: some View {
        Menu {
            menuContent
        } label: {
            rowLabel(displayState)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(displayState == .idle)
        .overlay(alignment: .trailing) {
            if displayState == .reading {
                Button {
                    scanner.cancel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.buttonIcon)
                        .foregroundStyle(.secondary)
                        .frame(width: 15)
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .overlay {
            if case .unavailable = displayState, NutritionEstimator.shared.isAppleIntelligenceOff {
                Button {
                    showsAIOffAlert = true
                } label: {
                    Color.clear.contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Apple Intelligence Is Off"))
                .appleIntelligenceOffAlert(isPresented: $showsAIOffAlert)
            }
        }
        .animation(.snappy, value: displayState)
        .padding(.horizontal, 20)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
        .fullScreenCover(isPresented: $showsCamera) {
            CameraImagePicker { image, _ in
                scanner.scan(
                    addingTo: isAdding ? scannedPhotos : [],
                    photoCount: 1,
                    loading: { [image] },
                    onResult: onResult
                )
            }
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showsLibrary,
            selection: $pickerItems,
            maxSelectionCount: librarySelectionCount,
            selectionBehavior: .ordered,
            matching: .images,
            preferredItemEncoding: .current
        )
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            scanner.scan(
                addingTo: isAdding ? scannedPhotos : [],
                photoCount: items.count,
                loading: { await LabelScanner.images(from: items) },
                onResult: onResult
            )
        }
        .alert(
            scanner.failure?.title ?? "",
            isPresented: Binding(
                get: { scanner.failure != nil },
                set: { if !$0 { scanner.failure = nil } }
            ),
            presenting: scanner.failure
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            if let message = failure.message {
                Text(message)
            }
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        Section(String(localized: "Sent privately to Apple")) {
            Button {
                isAdding = false
                showsCamera = true
            } label: {
                Label("Take Photo", systemImage: "camera")
            }
            Button {
                isAdding = false
                showsLibrary = true
            } label: {
                Label("Choose Photos", systemImage: "photo.on.rectangle")
                Text("Up to \(LabelScanner.maximumPhotos)")
            }
        }
        if !scannedPhotos.isEmpty, scannedPhotos.count < LabelScanner.maximumPhotos {
            Section {
                Menu {
                    Button {
                        isAdding = true
                        showsCamera = true
                    } label: {
                        Label("Take Photo", systemImage: "camera")
                    }
                    Button {
                        isAdding = true
                        showsLibrary = true
                    } label: {
                        Label("Choose Photos", systemImage: "photo.on.rectangle")
                    }
                } label: {
                    Label("Add Photo to Scan", systemImage: "plus.viewfinder")
                    Text(scannedPhotos.count == 1 ? "Adds to 1 photo" : "Adds to \(scannedPhotos.count) photos")
                }
            }
        }
    }

    private func rowLabel(_ state: DisplayState) -> some View {
        let title: String
        switch state {
        case .idle: title = String(localized: "Scan Label")
        case .reading: title = String(localized: "Reading Label…")
        case .unavailable(let reason): title = reason
        }
        let isDisabled = state != .idle && state != .reading

        return ZStack {
            Text(title)
                .font(.rowButton)
                .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                .lineLimit(1)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .center)

            HStack {
                ZStack {
                    if state == .reading {
                        ProgressView()
                            .controlSize(.small)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    } else {
                        Image(systemName: "text.viewfinder")
                            .font(.buttonIcon)
                            .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .frame(width: 15)
                Spacer()
            }
            .padding(.leading, 12)
        }
        .frame(height: 20)
        .padding(.vertical, 8)
        .background(Color.controlFill, in: Capsule())
        .contentShape(Capsule())
    }
}
