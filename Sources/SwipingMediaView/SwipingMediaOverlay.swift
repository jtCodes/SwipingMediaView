import SwiftUI

/// The selected page and its viewer actions, updated after each completed swipe.
public struct SwipingMediaOverlayContext {
    public let item: SwipingMediaItem
    public let index: Int
    public let count: Int
    public let dismiss: () -> Void
    /// Whether the item enables saving to Photos.
    public var canDownload: Bool { item.canDownload }
    public let download: () -> Void
    public let isDownloading: Bool
    /// True only during the brief save confirmation.
    public let isDownloaded: Bool
}

extension SwipingMediaItem {
    var canDownload: Bool { shouldShowDownloadButton && type != .video }
}

typealias MediaOverlayBuilder = (SwipingMediaOverlayContext) -> AnyView

private struct OverlayBuilderKey: EnvironmentKey {
    static let defaultValue: MediaOverlayBuilder? = nil
}

extension EnvironmentValues {
    var mediaOverlayBuilder: MediaOverlayBuilder? {
        get { self[OverlayBuilderKey.self] }
        set { self[OverlayBuilderKey.self] = newValue }
    }
}

public extension View {
    /// Replace the photo and GIF controls. Apply to the gallery or after swipingMediaCover.
    func swipingMediaOverlay<Overlay: View>(
        @ViewBuilder _ content: @escaping (SwipingMediaOverlayContext) -> Overlay
    ) -> some View {
        environment(\.mediaOverlayBuilder, { AnyView(content($0)) })
    }
}

public extension SwipingMediaView {
    /// Install the shared controls when presenting the pager directly.
    func swipingMediaOverlay<Overlay: View>(
        @ViewBuilder _ content: @escaping (SwipingMediaOverlayContext) -> Overlay
    ) -> some View {
        modifier(MediaOverlayHost()).swipingMediaOverlay(content)
    }
}

final class MediaOverlayState: ObservableObject {
    @Published var controls: SwipingMediaItemViewControlsView?
    @Published var opacity: CGFloat = 0
}

// Keep the custom overlay in the caller's SwiftUI hierarchy so empty space
// passes touches to the pager and the overlay inherits the app's environment.
struct MediaOverlayHost: ViewModifier {
    @Environment(\.mediaOverlayBuilder) private var builder
    @StateObject private var state = MediaOverlayState()

    func body(content: Content) -> some View {
        content
            .environment(\.mediaOverlayState, builder == nil ? nil : state)
            .overlay(
                state.controls
                    .opacity(Double(state.opacity))
                    .allowsHitTesting(state.opacity > 0)
                    .accessibilityHidden(state.opacity == 0)
            )
    }
}

private struct OverlayStateKey: EnvironmentKey {
    static let defaultValue: MediaOverlayState? = nil
}

extension EnvironmentValues {
    var mediaOverlayState: MediaOverlayState? {
        get { self[OverlayStateKey.self] }
        set { self[OverlayStateKey.self] = newValue }
    }
}
