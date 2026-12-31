//
//  LabelScanCard.swift
//  Macro
//
//  Created by Shrey Gangwar on 10/29/26.
//

import SwiftUI

struct LabelScanCard: View {
    var photos: [LabelScanPhoto]
    var notes: [String]

    @State private var showsViewer = false
    @State private var viewerSelection: UUID?
    @Namespace private var photoNamespace

    var body: some View {
        Card(String(localized: "From Label")) {
            VStack(alignment: .leading, spacing: 0) {
                if !photos.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(photos) { photo in
                            Button {
                                viewerSelection = photo.id
                                showsViewer = true
                            } label: {
                                Image(uiImage: photo.thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .clipShape(.rect(cornerRadius: 12))
                                    .contentShape(.rect(cornerRadius: 12))
                                    .matchedTransitionSource(id: photo.id, in: photoNamespace)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(localized: "Label Photo"))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, notes.isEmpty ? 16 : 0)
                }

                if !notes.isEmpty {
                    InformationRow(blocks: notes.count == 1 ? [.text(notes[0])] : [.bullets(notes)])
                }
            }
        }
        .fullScreenCover(isPresented: $showsViewer) {
            LoggedPhotoViewer(photos: photos.map(\.photo), selection: $viewerSelection)
                .navigationTransition(.zoom(sourceID: viewerSelection, in: photoNamespace))
        }
    }
}

#Preview {
    ZStack {
        Color.background.ignoresSafeArea()
        LabelScanCard(
            photos: [],
            notes: [
                "Read on your device because you're offline. Check the values against the photos.",
                "Carbs include fiber, which this label lists separately.",
                "Not found on the label: Fiber.",
            ]
        )
        .padding()
    }
}
