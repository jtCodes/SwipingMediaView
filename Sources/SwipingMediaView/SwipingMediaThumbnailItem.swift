import SwiftUI
import Kingfisher

/// A tappable thumbnail that shares its image with the gallery transition.
public struct SwipingMediaThumbnailItem: View {
    private let url: URL?
    private let suppliedImage: UIImage?
    private let index: Int
    private let namespace: Namespace.ID
    @Binding private var isPresented: Bool
    @Binding private var currentIndex: Int
    @State private var loadedImage: UIImage?
    @State private var failed = false

    /// Uses the item's image directly when available. Supply a poster image for videos.
    public init(mediaItem: SwipingMediaItem, index: Int, in namespace: Namespace.ID,
                isPresented: Binding<Bool>, currentIndex: Binding<Int>) {
        let thumbnailURL = mediaItem.thumbnailURL ?? (mediaItem.type == .video ? nil : mediaItem.url)
        self.init(url: thumbnailURL, image: mediaItem.image,
                  index: index, in: namespace, isPresented: isPresented, currentIndex: currentIndex)
    }

    /// Pass an image, a URL, or both. A supplied image skips Kingfisher.
    public init(url: URL? = nil, image: UIImage? = nil, index: Int, in namespace: Namespace.ID,
                isPresented: Binding<Bool>, currentIndex: Binding<Int>) {
        self.url = url
        self.suppliedImage = image
        self.index = index
        self.namespace = namespace
        self._isPresented = isPresented
        self._currentIndex = currentIndex
    }

    public var body: some View {
        Button {
            currentIndex = index
            isPresented = true
        } label: {
            Color(.secondarySystemFill)
                .overlay(thumbnail)
                .clipped()
                .contentShape(Rectangle())
                .swipingMediaTransitionSource(index: index, in: namespace,
                                             image: suppliedImage ?? loadedImage)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Text("Open item \(index + 1)"))
        .onChange(of: url) { _ in
            loadedImage = nil
            failed = false
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = suppliedImage {
            Image(uiImage: image).resizable().scaledToFill()
        } else if let url = url {
            KFImage(url)
                .placeholder {
                    if failed {
                        Image(systemName: "photo")
                    } else {
                        ProgressView()
                    }
                }
                .onSuccess { result in loadedImage = result.image }
                .onFailure { _ in failed = true }
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: "photo")
        }
    }
}
