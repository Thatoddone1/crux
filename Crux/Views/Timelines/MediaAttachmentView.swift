//
//  MediaAttachmentView.swift
//  Crux
//

import SwiftUI
import QuickLook

struct MediaAttachmentView: View {
    let media: TimelineModel.MediaAttachment
    var maxHeight: CGFloat = 260
    /// whether it allows tapping
    var allowsFullScreen: Bool = true

    @Environment(UserSession.self) private var session: UserSession?
    @State private var thumbnail: UIImage?
    @State private var previewURL: URL?
    @State private var isDownloading = false

    var body: some View {
        Group {
            if media.isImage {
                visualBox
            } else {
                fileRow
            }
        }
        .padding(.horizontal, 12)
        .quickLookPreview($previewURL)
    }

    /// Without a full-screen viewer the tap has to pass straight through, or it
    /// swallows whatever the surrounding view wanted it for.
    @ViewBuilder private var visualBox: some View {
        if allowsFullScreen {
            visualContent
                .contentShape(.rect)
                .onTapGesture(perform: openPreview)
        } else {
            visualContent
        }
    }

    private var visualContent: some View {
        // Reserve the final size up front so the row doesn't jump when the image lands.
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .frame(maxHeight: maxHeight)
            .overlay {
                ZStack {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    } else {
                        Rectangle().fill(.quaternary).overlay { ProgressView() }
                    }
                    if isDownloading {
                        Color.black.opacity(0.3)
                        ProgressView().tint(.white)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: media.id) {
                guard let session else { return }
                thumbnail = await MediaLoader.shared.preview(from: media.source,
                                                              uploaderThumbnail: media.thumbnailSource,
                                                              client: session.client)
            }
            .accessibilityLabel(media.caption ?? media.filename)
    }

    @ViewBuilder private var fileRow: some View {
        if allowsFullScreen {
            fileContent
                .contentShape(.rect)
                .onTapGesture(perform: openPreview)
        } else {
            fileContent
        }
    }

    private var fileContent: some View {
        // Stickers carry no filename, and nor does a file whose sender omitted one.
        Label(media.filename.isEmpty ? "Attachment" : media.filename, systemImage: symbolName)
            .font(.subheadline)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: .rect(cornerRadius: 12))
            .overlay(alignment: .trailing) {
                if isDownloading {
                    ProgressView().padding(.trailing, 12)
                }
            }
    }

    private func openPreview() {
        guard let session, !isDownloading else { return }
        isDownloading = true
        Task {
            previewURL = await MediaLoader.shared.localFile(from: media.source, filename: media.filename,
                                                             mimeType: media.mimeType, client: session.client)
            isDownloading = false
        }
    }

    /// Falls back to a 4:3 box when the sender didn't send dimensions.
    private var aspectRatio: CGFloat {
        guard let width = media.width, let height = media.height, width > 0, height > 0 else {
            return 4.0 / 3.0
        }
        return CGFloat(width) / CGFloat(height)
    }

    private var symbolName: String {
        switch media.kind {
        case .video: "play.rectangle"
        case .audio: "waveform"
        case .file, .image: "doc"
        }
    }
}
