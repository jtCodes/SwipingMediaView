import SwiftUI

public extension View {
    /// Override automatic zoom rounding with an exact radius for both the
    /// thumbnail and the transition. Apply after marking the transition source.
    func swipingMediaCornerRadius(_ radius: CGFloat) -> some View {
        let radius = max(0, radius)
        return clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .environment(\.mediaThumbnailRadius, radius)
    }

    /// Tap this view to open the corresponding item in the enclosing swipingMediaCover.
    /// Supply the uncropped image when available, or let the cover capture the thumbnail.
    func swipingMediaThumbnail(_ index: Int, in namespace: Namespace.ID,
                               image: UIImage? = nil) -> some View {
        modifier(ThumbnailSource(id: ThumbnailID(namespace: namespace, index: index),
                                 image: image, handlesTap: true))
    }

    /// Mark a thumbnail with its index in the array passed to `swipingMediaCover`.
    /// Pass the displayed image to animate its crop from aspect fill to aspect fit.
    func swipingMediaTransitionSource(index: Int, in namespace: Namespace.ID,
                                      image: UIImage? = nil) -> some View {
        modifier(ThumbnailSource(id: ThumbnailID(namespace: namespace, index: index),
                                 image: image, handlesTap: false))
    }

    /// Present the selected item full screen. Pass the thumbnails' namespace to enable
    /// thumbnail zoom on iOS 18+. Omit it for the standard full-screen presentation.
    @ViewBuilder
    func swipingMediaCover(isPresented: Binding<Bool>,
                           mediaItems: [SwipingMediaItem],
                           currentIndex: Binding<Int>,
                           zoomTransition: Namespace.ID? = nil) -> some View {
        let canPresent = Binding(
            get: { isPresented.wrappedValue && mediaItems.indices.contains(currentIndex.wrappedValue) },
            set: { isPresented.wrappedValue = $0 }
        )
        let content = environment(\.openMediaThumbnail, { id in
            guard (zoomTransition == nil || id.namespace == zoomTransition),
                  mediaItems.indices.contains(id.index) else { return }
            currentIndex.wrappedValue = id.index
            isPresented.wrappedValue = true
        })
        #if compiler(>=6.0)
        if #available(iOS 18.0, *), let namespace = zoomTransition {
            content.modifier(ZoomGallery(isPresented: canPresent, mediaItems: mediaItems,
                                         currentIndex: currentIndex, namespace: namespace))
        } else {
            content.standardGallery(mediaItems, isPresented: canPresent, currentIndex: currentIndex)
        }
        #else
        content.standardGallery(mediaItems, isPresented: canPresent, currentIndex: currentIndex)
        #endif
    }

    private func standardGallery(_ mediaItems: [SwipingMediaItem],
                                 isPresented: Binding<Bool>, currentIndex: Binding<Int>) -> some View {
        fullScreenCover(isPresented: isPresented) {
            SwipingMediaView(mediaItems: mediaItems, isPresented: isPresented,
                             currentIndex: currentIndex, startingIndex: currentIndex.wrappedValue)
                .modifier(MediaOverlayHost())
                .background(BackgroundCleanerView())
                .ignoresSafeArea()
        }
    }
}

struct ThumbnailID: Hashable {
    let namespace: Namespace.ID
    let index: Int
}

private struct ActiveThumbnail: EnvironmentKey {
    static let defaultValue: ThumbnailID? = nil
}

private struct MediaThumbnailRadius: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct OpenMediaThumbnail: EnvironmentKey {
    static let defaultValue: (ThumbnailID) -> Void = { _ in }
}

private extension EnvironmentValues {
    var mediaThumbnailRadius: CGFloat? {
        get { self[MediaThumbnailRadius.self] }
        set { self[MediaThumbnailRadius.self] = newValue }
    }

    var openMediaThumbnail: (ThumbnailID) -> Void {
        get { self[OpenMediaThumbnail.self] }
        set { self[OpenMediaThumbnail.self] = newValue }
    }

    var activeThumbnail: ThumbnailID? {
        get { self[ActiveThumbnail.self] }
        set { self[ActiveThumbnail.self] = newValue }
    }
}

// Resolve the source in its own window at tap and release time. Scrolling
// the grid doesn't need to publish a new dictionary of frames on every tick.
final class ThumbnailLocation: NSObject {
    weak var view: UIView?

    /// Lazy grids can keep offscreen cells mounted. Check their live position
    /// only when the viewer changes pages, including any nested scroll views.
    @MainActor
    var isVisible: Bool {
        guard let view = view, let window = view.window, !view.bounds.isEmpty else { return false }
        var visible = view.convert(view.bounds, to: window).intersection(window.bounds)
        var ancestor = view.superview
        while let current = ancestor, !visible.isEmpty {
            if let scroll = current as? UIScrollView {
                let viewport = scroll.bounds.inset(by: scroll.adjustedContentInset)
                visible = visible.intersection(scroll.convert(viewport, to: window))
            }
            ancestor = current.superview
        }
        return !visible.isEmpty
    }
}

private struct ThumbnailAnchor: UIViewRepresentable {
    let location: ThumbnailLocation

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        location.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        location.view = view
    }
}

struct Thumbnail: Equatable {
    let location: ThumbnailLocation
    let image: UIImage?
    let captureIfNeeded: Bool
    let cornerRadius: CGFloat?

    @MainActor
    var frame: CGRect? {
        guard let view = location.view, let window = view.window, !view.bounds.isEmpty else { return nil }
        let rect = view.convert(view.bounds, to: window)
        return rect.intersects(window.bounds) ? rect : nil
    }

    /// Read the rendered SwiftUI hierarchy while the selected thumbnail is still visible.
    /// The presenting controller excludes the full-screen cover and any outgoing overlay.
    @MainActor
    func snapshot() -> UIImage? {
        guard captureIfNeeded, image == nil, frame != nil, let view = location.view else { return nil }
        var responder: UIResponder? = view
        while let current = responder, !(current is UIViewController) {
            responder = current.next
        }
        guard let host = (responder as? UIViewController)?.viewIfLoaded else { return nil }
        let rect = view.convert(view.bounds, to: host)
        guard !rect.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = host.traitCollection.displayScale
        var rendered = false
        let result = UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            rendered = host.drawHierarchy(in: host.bounds, afterScreenUpdates: false)
        }
        return rendered ? result : nil
    }
}

struct Thumbnails: PreferenceKey {
    static let defaultValue: [ThumbnailID: Thumbnail] = [:]

    static func reduce(value: inout [ThumbnailID: Thumbnail], nextValue: () -> [ThumbnailID: Thumbnail]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct ThumbnailSource: ViewModifier {
    let id: ThumbnailID
    let image: UIImage?
    let handlesTap: Bool
    @Environment(\.openMediaThumbnail) private var open
    @Environment(\.activeThumbnail) private var active
    @Environment(\.mediaThumbnailRadius) private var cornerRadius
    @State private var location = ThumbnailLocation()

    func body(content: Content) -> some View {
        let source = content
            .opacity(active == id ? 0 : 1)
            .background(ThumbnailAnchor(location: location))
            .preference(key: Thumbnails.self, value: [
                id: Thumbnail(location: location, image: image, captureIfNeeded: handlesTap,
                              cornerRadius: cornerRadius)
            ])
        if handlesTap {
            Button { open(id) } label: {
                source.contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        } else {
            source
        }
    }
}

#if compiler(>=6.0)
@available(iOS 18.0, *)
private struct ZoomGallery: ViewModifier {
    @Binding var isPresented: Bool
    let mediaItems: [SwipingMediaItem]
    @Binding var currentIndex: Int
    let namespace: Namespace.ID
    @State private var thumbnails: [ThumbnailID: Thumbnail] = [:]
    @State private var active: ThumbnailID?
    @State private var snapshot: UIImage?
    @State private var showingCover = false
    @State private var overlay: ZoomOverlay?
    @State private var visible = false
    @State private var release: ZoomRelease?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: ThumbnailID {
        ThumbnailID(namespace: namespace, index: currentIndex)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.activeThumbnail, showingCover || overlay != nil ? active : nil)
            .onPreferenceChange(Thumbnails.self) { thumbnails = $0 }
            .onChange(of: currentIndex) { _, _ in
                if showingCover && isPresented { prepareThumbnail() }
            }
            .fullScreenCover(isPresented: $showingCover) {
                gallery
                    .presentationBackground(.clear)
                    .interactiveDismissDisabled()
                    .onDidAppear {
                        guard isPresented, showingCover else { return }
                        removeOverlay()
                        if !visible {
                            withAnimation(.smooth(duration: 0.25)) { visible = true }
                        }
                    }
            }
            .onChange(of: isPresented, initial: true) { _, presented in
                if presented {
                    open()
                } else if showingCover {
                    close()
                } else {
                    removeOverlay()
                }
            }
            .onDisappear {
                if !showingCover { removeOverlay() }
            }
    }

    private var gallery: some View {
        GeometryReader { proxy in
            // Custom thumbnails without a supplied image retain the geometry-only fallback.
            let bounds = proxy.frame(in: .global)
            let target = (reduceMotion || overlay != nil ? nil : thumbnails[selected]?.frame) ?? bounds
            let scale = max(target.width / max(1, bounds.width), target.height / max(1, bounds.height))
            SwipingMediaView(mediaItems: mediaItems, isPresented: $isPresented,
                             currentIndex: $currentIndex, startingIndex: currentIndex,
                             previewImage: { index in
                                 let id = ThumbnailID(namespace: namespace, index: index)
                                 return thumbnails[id]?.image ?? (active == id ? snapshot : nil)
                             },
                             onZoomDismiss: { drag in
                                 release = drag
                                 isPresented = false
                             })
                .modifier(MediaOverlayHost())
                .frame(width: bounds.width, height: bounds.height)
                .scaleEffect(visible ? 1 : scale)
                .offset(x: visible ? 0 : target.midX - bounds.midX,
                        y: visible ? 0 : target.midY - bounds.midY)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
        }
        .ignoresSafeArea()
    }

    private func prepareThumbnail() {
        let image = mediaItems.indices.contains(currentIndex) ? mediaItems[currentIndex].image : nil
        snapshot = reduceMotion ? nil : (image ?? thumbnails[selected]?.snapshot())
        active = selected
    }

    private func open() {
        removeOverlay()
        release = nil
        prepareThumbnail()
        guard !reduceMotion, let preview = ZoomOverlay(thumbnail: thumbnails[selected], snapshot: snapshot) else {
            visible = false
            setCoverVisible(true)
            return
        }

        overlay = preview
        preview.animate(opening: true) {
            guard overlay === preview, isPresented else { return }
            // Only now let SwiftUI construct the pager. Keep the preview until viewDidAppear.
            visible = true
            setCoverVisible(true)
        }
    }

    private func close() {
        removeOverlay()
        visible = false
        let drag = release
        release = nil
        guard !reduceMotion, let preview = ZoomOverlay(thumbnail: thumbnails[selected],
                                                       snapshot: active == selected ? snapshot : nil) else {
            setCoverVisible(false)
            return
        }

        // The window owns the return animation. Release the modal and its hit testing now.
        preview.isUserInteractionEnabled = false
        overlay = preview
        setCoverVisible(false)
        preview.animate(opening: false, release: drag) {
            guard overlay === preview else { return }
            // Restore the SwiftUI cell under the preview before removing it from the window.
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            transaction.addAnimationCompletion(criteria: .removed) {
                guard overlay === preview else { return }
                removeOverlay()
            }
            withTransaction(transaction) { active = nil }
        }
    }

    private func removeOverlay() {
        let previous = overlay
        overlay = nil
        previous?.cancel()
    }

    private func setCoverVisible(_ visible: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showingCover = visible }
    }
}

/// The image springs independently of the backdrop fade.
@available(iOS 18.0, *)
private final class ZoomOverlay: UIView {
    private let photo = UIImageView()
    private let imageSize: CGSize
    private let source: CGRect
    private let sourceRadius: CGFloat

    init?(thumbnail: Thumbnail?, snapshot: UIImage?) {
        guard let thumbnail, let image = thumbnail.image ?? snapshot, let source = thumbnail.frame,
              let window = thumbnail.location.view?.window else { return nil }
        self.source = source
        // SwiftUI's clip shape isn't exposed to the window-level preview.
        let shortSide = min(source.width, source.height)
        let automaticRadius = min(12, shortSide * 0.1)
        self.sourceRadius = min(thumbnail.cornerRadius ?? automaticRadius, shortSide / 2)
        self.imageSize = image.size
        super.init(frame: window.bounds)
        photo.image = image
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerCurve = .continuous
        addSubview(photo)
        window.addSubview(self)
    }

    required init?(coder: NSCoder) { return nil }

    func cancel() {
        photo.layer.removeAllAnimations()
        layer.removeAllAnimations()
        removeFromSuperview()
    }

    func animate(opening: Bool, release: ZoomRelease? = nil,
                 completion: @escaping () -> Void) {
        let offset = release?.offset ?? 0
        let velocity = release?.velocity ?? 0
        let size = imageSize
        let scale = min(bounds.width / max(1, size.width), bounds.height / max(1, size.height))
        let full = CGRect(x: bounds.midX - size.width * scale / 2,
                          y: bounds.midY - size.height * scale / 2 + offset,
                          width: size.width * scale, height: size.height * scale)
        photo.frame = opening ? source : full
        photo.layer.cornerRadius = opening ? sourceRadius : 0

        // Reparent the drag backdrop without changing its alpha. Two translucent
        // black layers would briefly darken the gallery while the cover exits.
        let backdrop = release?.backdrop ?? UIView()
        if release == nil {
            backdrop.backgroundColor = .black
            backdrop.alpha = opening ? 0 : 1
        }
        backdrop.frame = bounds
        insertSubview(backdrop, belowSubview: photo)
        if !opening {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                backdrop.alpha = 0
            }
        }

        let travel = source.midY - full.midY
        let speed = abs(travel) > 1 ? min(6, max(0, velocity / travel)) : 0
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8,
                       initialSpringVelocity: opening ? 2 : speed,
                       options: opening ? .curveEaseInOut : .curveEaseOut) {
            if opening { backdrop.alpha = 1 }
            self.photo.frame = opening ? full : self.source
            self.photo.layer.cornerRadius = opening ? 0 : self.sourceRadius
        } completion: { _ in
            completion()
        }
    }
}
#endif
