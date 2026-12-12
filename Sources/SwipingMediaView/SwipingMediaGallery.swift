import SwiftUI

/// Coordinates thumbnails and full-screen presentation. The caller supplies the layout.
public struct SwipingMediaGallery<Content: View>: View {
    private let items: [SwipingMediaItem]
    private let content: ([SwipingMediaThumbnail]) -> Content
    private var selection: Binding<Int>?
    private var presentation: Binding<Bool>?
    private var zoomEnabled = true
    private var selectionChanged: ((Int) -> Void)?
    @Namespace private var namespace
    @State private var localIndex = 0
    @State private var localPresentation = false
    @State private var sources: [ThumbnailID: Thumbnail] = [:]

    public init(items: [SwipingMediaItem],
                @ViewBuilder content: @escaping ([SwipingMediaThumbnail]) -> Content) {
        self.items = items
        self.content = content
    }

    public var body: some View {
        let index = selection ?? $localIndex
        let presented = presentation ?? $localPresentation
        let thumbnails = items.indices.map {
            SwipingMediaThumbnail(index: $0, item: items[$0], namespace: namespace,
                                  selection: index, presentation: presented)
        }

        ScrollViewReader { proxy in
            content(thumbnails)
                .onPreferenceChange(Thumbnails.self) { sources = $0 }
                .onChange(of: index.wrappedValue) { newIndex in
                    guard items.indices.contains(newIndex) else { return }
                    let id = ThumbnailID(namespace: namespace, index: newIndex)
                    if presented.wrappedValue && sources[id]?.location.isVisible != true {
                        proxy.scrollTo(newIndex)
                    }
                    selectionChanged?(newIndex)
                }
        }
        .swipingMediaCover(isPresented: presented, mediaItems: items, currentIndex: index,
                           zoomTransition: zoomEnabled ? namespace : nil)
    }

    /// Set the opening index and observe page changes through your own binding.
    public func currentIndex(_ binding: Binding<Int>) -> Self {
        var gallery = self
        gallery.selection = binding
        return gallery
    }

    /// Supply a binding to open or close the viewer programmatically.
    public func isPresented(_ binding: Binding<Bool>) -> Self {
        var gallery = self
        gallery.presentation = binding
        return gallery
    }

    /// Zoom is enabled by default on supported systems.
    public func zoomTransitionEnabled(_ enabled: Bool) -> Self {
        var gallery = self
        gallery.zoomEnabled = enabled
        return gallery
    }

    public func onIndexChange(_ perform: @escaping (Int) -> Void) -> Self {
        var gallery = self
        gallery.selectionChanged = perform
        return gallery
    }
}

/// Use the default thumbnail as a view or pass it to a custom view's thumbnail modifier.
public struct SwipingMediaThumbnail: View, Identifiable {
    public let index: Int
    public let item: SwipingMediaItem
    public var id: Int { index }
    public var isPresented: Bool { presentation.wrappedValue && selection.wrappedValue == index }

    fileprivate let namespace: Namespace.ID
    fileprivate let selection: Binding<Int>
    fileprivate let presentation: Binding<Bool>

    public var body: some View {
        SwipingMediaThumbnailItem(mediaItem: item, index: index, in: namespace,
                                 isPresented: presentation, currentIndex: selection)
    }
}

public extension View {
    /// Give a custom thumbnail the gallery's selection, tap and zoom behavior.
    func swipingMediaThumbnail(_ thumbnail: SwipingMediaThumbnail, image: UIImage? = nil) -> some View {
        swipingMediaThumbnail(thumbnail.index, in: thumbnail.namespace, image: image)
    }
}
