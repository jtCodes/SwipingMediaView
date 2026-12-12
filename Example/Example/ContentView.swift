import SwiftUI
import SwipingMediaView

struct ContentView: View {
    @State private var zoomEnabled = true

    private static let offlineImage = UIImage(systemName: "sun.max.fill",
                                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 240))?
        .withTintColor(.systemOrange, renderingMode: .alwaysOriginal)

    private let items = [
        SwipingMediaItem(url: "https://images.unsplash.com/photo-1470770841072-f978cf4d019e?w=1200",
                         type: .image, shouldShowDownloadButton: true),
        SwipingMediaItem(image: ContentView.offlineImage ?? UIImage(), title: "Offline image"),
        SwipingMediaItem(url: "https://media.w3.org/2010/05/sintel/trailer.mp4", type: .video,
                         thumbnailURL: URL(string: "https://media.w3.org/2010/05/sintel/poster.png")),
        SwipingMediaItem(url: "https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?w=1200",
                         type: .image, shouldShowDownloadButton: true),
        SwipingMediaItem(url: "https://i.redd.it/gczavw14bfm91.gif", type: .gif),
        SwipingMediaItem(url: "https://images.unsplash.com/photo-1472214103451-9374bd1c798e?w=1200",
                         type: .image, shouldShowDownloadButton: true)
    ]

    var body: some View {
        SwipingMediaGallery(items: items) { thumbnails in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Gallery").font(.largeTitle.bold())
                    if #available(iOS 18, *) {
                        Toggle("Zoom transition", isOn: $zoomEnabled)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                        ForEach(thumbnails) { thumbnail in
                            cell(thumbnail)
                                .aspectRatio(1, contentMode: .fit)
                                .cornerRadius(8)
                                .overlay(alignment: .bottomLeading) {
                                    if thumbnail.item.type != .image && !thumbnail.isPresented {
                                        Image(systemName: thumbnail.item.type == .video ? "play.fill" : "livephoto")
                                            .foregroundColor(.white)
                                            .shadow(radius: 2)
                                            .padding(8)
                                            .allowsHitTesting(false)
                                    }
                                }
                        }
                    }
                    Text("Tap a thumbnail, swipe between items, then drag down to close.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
        }
        .zoomTransitionEnabled(zoomEnabled)
    }

    @ViewBuilder
    private func cell(_ thumbnail: SwipingMediaThumbnail) -> some View {
        if thumbnail.item.type == .video {
            // A custom poster can participate in the same gallery as the default cells.
            Color(.secondarySystemFill)
                .overlay {
                    AsyncImage(url: thumbnail.item.thumbnailURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        ProgressView()
                    }
                }
                .clipped()
                .swipingMediaThumbnail(thumbnail)
                .accessibilityLabel("Open video")
        } else {
            thumbnail
        }
    }
}
