import SwiftUI
import UIKit
import SVEVideoUI
import SDWebImageSwiftUI
import Kingfisher

public struct SwipingMediaView: UIViewControllerRepresentable {
    public typealias UIViewControllerType = UIPageViewController
    @Binding var currentIndex: Int
    private let pageCount: Int
    private let makePage: (Int) -> AnyView
    var startingIndex: Int = 0
    
    @available(*, deprecated, message: "You can now init with just mediaItems: [SwipingMediaItem] or <V: View>(views: [V]")
    public init(controllers: [AnyView] = [],
                currentIndex: Binding<Int>,
                startingIndex: Int = 0) {
        self._currentIndex = currentIndex
        self.pageCount = controllers.count
        self.makePage = { controllers[$0] }
        self.startingIndex = startingIndex
    }
    
    public init<V: View>(views: [V],
                         currentIndex: Binding<Int>,
                         startingIndex: Int = 0) {
        self._currentIndex = currentIndex
        self.pageCount = views.count
        self.makePage = { AnyView(views[$0]) }
        self.startingIndex = startingIndex
    }
    
    public init(mediaItems: [SwipingMediaItem],
                isPresented: Binding<Bool>,
                currentIndex: Binding<Int>,
                startingIndex: Int = 0) {
        self.init(mediaItems: mediaItems, isPresented: isPresented,
                  currentIndex: currentIndex, startingIndex: startingIndex,
                  onZoomDismiss: nil)
    }

    init(mediaItems: [SwipingMediaItem],
         isPresented: Binding<Bool>,
         currentIndex: Binding<Int>,
         startingIndex: Int,
         previewImage: @escaping (Int) -> UIImage? = { _ in nil },
         onZoomDismiss: ((ZoomRelease) -> Void)?) {
        self._currentIndex = currentIndex
        self.pageCount = mediaItems.count
        self.makePage = { index in
            var view = SwipingMediaItemView(mediaItem: mediaItems[index], isPresented: isPresented)
            view.previewImage = previewImage(index)
            view.onZoomDismiss = onZoomDismiss
            return AnyView(view)
        }
        self.startingIndex = startingIndex
    }
    
    
    public func makeCoordinator() -> Coordinator {
        return Coordinator(self)
    }
    
    @MainActor
    public class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        let parent: SwipingMediaView
        private var pages: [Int: UIViewController] = [:]
        fileprivate let controls: PagerControls

        public init(_ parent: SwipingMediaView) {
            self.parent = parent
            self.controls = PagerControls(index: parent.startingIndex, count: parent.pageCount)
        }

        // The coordinator survives SwiftUI updates. Only build pages UIKit requests.
        func controller(at index: Int) -> UIViewController {
            if let cached = pages[index] { return cached }
            let context = MediaPageContext(index: index, controls: controls)
            let page = UIHostingController(rootView: parent.makePage(index)
                .environment(\.mediaPageContext, context))
            page.view.backgroundColor = .clear
            pages[index] = page
            return page
        }

        private func index(of controller: UIViewController) -> Int? {
            pages.first { $0.value === controller }?.key
        }

        public func pageViewController(_ pageViewController: UIPageViewController,
                                       viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard parent.pageCount > 1, let index = index(of: viewController) else { return nil }
            return controller(at: index == 0 ? parent.pageCount - 1 : index - 1)
        }

        public func pageViewController(_ pageViewController: UIPageViewController,
                                       viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard parent.pageCount > 1, let index = index(of: viewController) else { return nil }
            return controller(at: (index + 1) % parent.pageCount)
        }

        public func pageViewController(_ pageViewController: UIPageViewController,
                                       didFinishAnimating finished: Bool,
                                       previousViewControllers: [UIViewController],
                                       transitionCompleted completed: Bool) {
            guard completed, let page = pageViewController.viewControllers?.first,
                  let index = index(of: page) else { return }
            controls.select(index)
            parent.currentIndex = index
        }
    }

    public func makeUIViewController(context: Context) -> UIPageViewController {
        // setup the pageviewcontroller
        let pageViewController = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        pageViewController.providesPresentationContextTransitionStyle = true
        pageViewController.definesPresentationContext = true
        pageViewController.dataSource = context.coordinator
        pageViewController.delegate = context.coordinator
        pageViewController.view.frame = UIScreen.main.bounds
        pageViewController.view.backgroundColor = .clear
        context.coordinator.controls.pager = pageViewController
        context.coordinator.controls.customOverlay = context.environment.mediaOverlayState
        
        // add the initial pageview item
        if (0..<pageCount).contains(startingIndex) {
            let vc = context.coordinator.controller(at: startingIndex)
            pageViewController.setViewControllers([vc], direction: .forward, animated: false)
        }
        
        return pageViewController
    }
    
    public func updateUIViewController(_ uiViewController: UIPageViewController, context: Context) {
        
    }
}

private struct MediaPageContext {
    let index: Int
    let controls: PagerControls
}

private struct MediaPageKey: EnvironmentKey {
    static let defaultValue: MediaPageContext? = nil
}

private extension EnvironmentValues {
    var mediaPageContext: MediaPageContext? {
        get { self[MediaPageKey.self] }
        set { self[MediaPageKey.self] = newValue }
    }
}

/// One header per pager, outside the horizontally scrolling pages.
@MainActor
fileprivate final class PagerControls {
    weak var pager: UIPageViewController?
    weak var customOverlay: MediaOverlayState?
    private let count: Int
    private weak var host: UIHostingController<SwipingMediaItemViewControlsView>?
    private var items: [Int: (item: SwipingMediaItem, presented: Binding<Bool>)] = [:]
    private var selected: Int
    private var visible = false

    init(index: Int, count: Int) {
        selected = index
        self.count = count
    }

    func register(_ item: SwipingMediaItem, presented: Binding<Bool>, at index: Int) {
        items[index] = (item, presented)
        if index == selected && visible { select(index) }
    }

    func select(_ index: Int) {
        selected = index
        if items[index]?.item.type == .video { visible = false }
        if visible { updateHeader() }
        setOpacity(visible && items[index] != nil ? 1 : 0)
    }

    func toggle(at index: Int) {
        guard index == selected else { return }
        visible.toggle()
        if visible { updateHeader() }
        setOpacity(visible ? 1 : 0, animated: true)
    }

    func setDragProgress(_ progress: CGFloat, at index: Int) {
        guard visible, index == selected else { return }
        setOpacity(max(0, min(1, (1 - progress) * 1.2)), animated: progress == 0)
    }

    private func setOpacity(_ opacity: CGFloat, animated: Bool = false) {
        if let customOverlay = customOverlay {
            guard customOverlay.opacity != opacity else { return }
            withAnimation(animated ? .easeInOut(duration: 0.2) : nil) {
                customOverlay.opacity = opacity
            }
        } else if animated {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.host?.view.alpha = opacity
            }
        } else {
            host?.view.alpha = opacity
        }
    }

    private func updateHeader() {
        guard let pager = pager, let entry = items[selected], entry.item.type != .video else { return }
        var header = SwipingMediaItemViewControlsView(mediaItem: entry.item, isPresented: entry.presented)
        header.pageIndex = selected
        header.pageCount = count
        if let customOverlay = customOverlay {
            customOverlay.controls = header
            return
        }
        header.headerOnly = true
        if let host = host {
            host.rootView = header
            host.view.invalidateIntrinsicContentSize()
            pager.view.bringSubviewToFront(host.view)
            return
        }
        let host = UIHostingController(rootView: header, ignoreSafeArea: true)
        host.view.backgroundColor = .clear
        host.view.clipsToBounds = false
        host.view.alpha = 0
        host.view.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.0, *) { host.sizingOptions = .intrinsicContentSize }
        pager.addChild(host)
        pager.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: pager.view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: pager.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: pager.view.trailingAnchor)
        ])
        host.didMove(toParent: pager)
        self.host = host
    }
}

public enum SwipingMediaItemFormatType {
    case video, image, gif
}

public struct SwipingMediaItem {
    /// For photos, a supplied image takes precedence over the URL. For GIFs and
    /// videos it can serve as a poster while playback still uses the URL.
    public init(
        id: String = "",
        url: String,
        type: SwipingMediaItemFormatType,
        thumbnailURL: URL? = nil,
        placeHolder: String = "",
        title: String = "",
        description: String = "",
        shouldShowDownloadButton: Bool = false,
        image: UIImage? = nil
    ) {
        self.id = id
        self.url = URL(string: url)
        self.thumbnailURL = thumbnailURL
        self.image = image
        self.placeHolder = placeHolder
        self.type = type
        self.title = title
        self.description = description
        self.shouldShowDownloadButton = shouldShowDownloadButton
    }

    /// Display an image that's already in memory, without a URL or image loader.
    public init(
        id: String = "",
        image: UIImage,
        title: String = "",
        description: String = "",
        shouldShowDownloadButton: Bool = false
    ) {
        self.id = id
        self.url = nil
        self.thumbnailURL = nil
        self.image = image
        self.placeHolder = ""
        self.type = .image
        self.title = title
        self.description = description
        self.shouldShowDownloadButton = shouldShowDownloadButton
    }

    public let id: String
    public let url: URL?
    /// Optional smaller image or movie poster. Full-screen playback uses the original URL.
    public let thumbnailURL: URL?
    public let image: UIImage?
    public let placeHolder: String
    public let type: SwipingMediaItemFormatType
    public let title: String
    public let description: String
    public let shouldShowDownloadButton: Bool
}

public struct SwipingMediaItemView: View {
    @Environment(\.mediaPageContext) private var page
    @State private var standaloneControlsVisible = false
    @State private var loadedImageSize: CGSize?
    
    @State var yOffset: CGFloat = 0
    @State var isPlaying: Bool = true
    @State var isLoadingError: Bool = false
    @Binding var isPresented: Bool
    var mediaItem: SwipingMediaItem
    var previewImage: UIImage?
    var onZoomDismiss: ((ZoomRelease) -> Void)?
    
    @available(*, deprecated, message: "shouldShowDownloadButton is now controlled by SwipingMediaItem")
    public init(mediaItem: SwipingMediaItem,
                isPresented: Binding<Bool>,
                shouldShowDownloadButton: Bool = false ) {
        self.mediaItem = mediaItem
        self._isPresented = isPresented
    }
    
    public init(mediaItem: SwipingMediaItem,
                isPresented: Binding<Bool>) {
        self.mediaItem = mediaItem
        self._isPresented = isPresented
    }
    
    // A preview is only a placeholder. The original URL still loads at full resolution.
    @ViewBuilder
    private var loadingPlaceholder: some View {
        if isLoadingError {
            Text("Error loading image").font(.title)
        } else if let image = previewImage ?? mediaItem.image ?? cachedThumbnail {
            Image(uiImage: image).resizable().scaledToFit()
        } else {
            DelayedLoadingIndicator()
        }
    }

    private var cachedThumbnail: UIImage? {
        guard let url = mediaItem.thumbnailURL ?? mediaItem.url else { return nil }
        return ImageCache.default.retrieveImageInMemoryCache(forKey: url.absoluteString)
    }

    private func toggleControls() {
        if let page = page {
            page.controls.toggle(at: page.index)
        } else {
            withAnimation(.spring()) { standaloneControlsVisible.toggle() }
        }
    }

    public var body: some View {
        ZStack {
            if onZoomDismiss == nil {
                Color.black.opacity(1 - yOffset)
                    .ignoresSafeArea(.all)
            }
            DraggableView(yOffset: $yOffset,
                          isPresented: $isPresented,
                          onZoomDismiss: onZoomDismiss) {
                
                if mediaItem.type != .video {
                    ZoomableScrollView(imageSize: loadedImageSize ?? mediaItem.image?.size,
                                       onSingleTap: toggleControls) {
                        if mediaItem.type == .gif {
                            AnimatedImage(url: mediaItem.url)
                                .placeholder { loadingPlaceholder }
                                .onSuccess { image, _, _ in loadedImageSize = image.size }
                                .onFailure { _ in isLoadingError = true }
                                .resizable()
                                .scaledToFit()
                        } else if let image = mediaItem.image {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            KFImage(mediaItem.url)
                                .cancelOnDisappear(true)
                                .placeholder { loadingPlaceholder }
                                .onSuccess { loadedImageSize = $0.image.size }
                                .onFailure { e in
                                    isLoadingError = true
                                    print("Error \(e)")
                                }
                                .resizable()
                                .scaledToFit()
                        }
                    }
                } else if let url = mediaItem.url {
                    Video(url: url)
                        .isPlaying($isPlaying)
                        .loop(.constant(true))
                        .playbackControls(true)
                        .isMuted(false)
                }
            }

            if page == nil {
                SwipingMediaItemViewControlsView(mediaItem: mediaItem, isPresented: $isPresented)
                    .opacity(standaloneControlsVisible ? (1 - yOffset) * 1.2 : 0)
                    .allowsHitTesting(standaloneControlsVisible)
                    .accessibilityHidden(!standaloneControlsVisible)
            }
        }
        .onAppear {
            if let page = page {
                page.controls.register(mediaItem, presented: $isPresented, at: page.index)
            }
        }
        .onChange(of: yOffset) { progress in
            if let page = page {
                page.controls.setDragProgress(progress, at: page.index)
            }
        }
        .onChange(of: isPresented) { presented in
            if !presented { standaloneControlsVisible = false }
        }
        .onDidAppear {
            if mediaItem.type == .video { isPlaying = true }
        }
        .onWillDisappear{
            if (mediaItem.type == .video) {
                isPlaying = false
            }
            print("item willdisapear", mediaItem.type)
        }
        .if(mediaItem.type != .video) { view in
            view.ignoresSafeArea(.all)
        }
    }
}

private struct DelayedLoadingIndicator: View {
    @State private var visible = false

    var body: some View {
        ProgressView()
            .progressViewStyle(CircularProgressViewStyle(tint: .white))
            .opacity(visible ? 1 : 0)
            .onAppear {
                withAnimation(.easeIn(duration: 0.15).delay(0.3)) { visible = true }
            }
    }
}

// Keep the tray fixed while the arrowhead becomes a checkmark.
private struct DownloadIcon: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 2, y: 12))
        path.addLine(to: CGPoint(x: 2, y: 17))
        path.addQuadCurve(to: CGPoint(x: 5, y: 20), control: CGPoint(x: 2, y: 20))
        path.addLine(to: CGPoint(x: 17, y: 20))
        path.addQuadCurve(to: CGPoint(x: 20, y: 17), control: CGPoint(x: 20, y: 20))
        path.addLine(to: CGPoint(x: 20, y: 12))

        let tip = CGPoint(x: 11 - 2 * progress, y: 14 - progress)
        path.move(to: CGPoint(x: tip.x, y: 2 + 11 * progress))
        path.addLine(to: tip)
        path.move(to: CGPoint(x: 6 - 1.5 * progress, y: 9 - 0.5 * progress))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: 16 + 1.5 * progress, y: 9 - 5 * progress))
        return path.applying(CGAffineTransform(scaleX: rect.width / 22, y: rect.height / 22))
    }
}

private extension View {
    @ViewBuilder
    func viewerActionGlass() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
                .environment(\.colorScheme, .dark)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

public extension SwipingMediaOverlayContext {
    /// The built-in download control, including progress and the animated checkmark.
    /// Renders nothing for items that don't enable downloads.
    @MainActor @ViewBuilder
    var downloadButton: some View {
        if canDownload {
            Button(action: download) {
                ZStack {
                    DownloadIcon(progress: isDownloaded ? 1 : 0)
                        .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 22, height: 22)
                        .opacity(isDownloading ? 0 : 1)
                    if isDownloading { ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white)) }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .foregroundColor(.white)
            .viewerActionGlass()
            .accessibilityLabel(isDownloaded ? Text("Saved to Photos") : isDownloading ? Text("Saving to Photos") : Text("Save to Photos"))
            .disabled(isDownloading || isDownloaded)
        }
    }
}

public struct SwipingMediaItemViewControlsView: View {
    @Environment(\.mediaOverlayBuilder) private var overlayBuilder
    @Environment(\.safeAreaInsets) private var safeAreaInsets
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    fileprivate var headerOnly = false
    fileprivate var pageIndex = 0
    fileprivate var pageCount = 1
    var mediaItem: SwipingMediaItem
    @Binding var isPresented: Bool
    @State private var savingPages: Set<Int> = []
    @State private var confirmingPages: Set<Int> = []
    @State private var saveError: PhotoSaveError?
    
    public init(mediaItem: SwipingMediaItem,
                isPresented: Binding<Bool>) {
        self.mediaItem = mediaItem
        self._isPresented = isPresented
    }
    
    private func download() {
        let index = pageIndex
        guard mediaItem.canDownload,
              !confirmingPages.contains(index), !savingPages.contains(index) else { return }
        savingPages.insert(index)
        Task { @MainActor [mediaItem] in
            do {
                try await PhotoLibrarySaver.save(mediaItem)
                let morph: Animation? = reduceMotion ? nil : .easeInOut(duration: 0.25)
                savingPages.remove(index)
                withAnimation(morph) { _ = confirmingPages.insert(index) }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                UIAccessibility.post(notification: .announcement, argument: "Saved to Photos")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                withAnimation(morph) { _ = confirmingPages.remove(index) }
            } catch {
                savingPages.remove(index)
                saveError = error as? PhotoSaveError ?? .save
            }
        }
    }

    private func saveAlert(_ error: PhotoSaveError) -> Alert {
        switch error {
        case .denied, .restricted:
            return Alert(
                title: Text("Photos Access Required"),
                message: error == .restricted
                    ? Text("This device restricts access to Photos. Screen Time or device management may prevent changes.")
                    : Text("In Settings, tap Photos and allow this app to add photos. Then try saving again."),
                primaryButton: .default(Text("Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                },
                secondaryButton: .cancel()
            )
        case .missingUsageDescription:
            return Alert(title: Text("Saving Unavailable"), message: Text("This app isn’t configured to save to Photos."))
        case .download:
            return Alert(title: Text("Couldn’t Download Image"), message: Text("Check your connection and try again."))
        case .save:
            return Alert(title: Text("Couldn’t Save to Photos"), message: Text("Please try again."))
        }
    }

    private var closeIcon: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
        }
        #endif
        return Image(systemName: "x.circle.fill").font(.system(size: 24))
    }

    public var body: some View {
        let page = SwipingMediaOverlayContext(
            item: mediaItem, index: pageIndex, count: pageCount,
            dismiss: { isPresented = false }, download: download,
            isDownloading: savingPages.contains(pageIndex),
            isDownloaded: confirmingPages.contains(pageIndex)
        )
        Group {
            if let overlayBuilder = overlayBuilder {
                overlayBuilder(page).padding(safeAreaInsets)
            } else {
                defaultControls(page)
            }
        }
        .alert(item: $saveError, content: saveAlert)
    }

    @MainActor
    private func defaultControls(_ page: SwipingMediaOverlayContext) -> some View {
        let actionSize: CGFloat = 44
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: page.dismiss) {
                    closeIcon
                        .frame(width: actionSize, height: actionSize)
                        .contentShape(Rectangle())
                }
                .viewerActionGlass()
                .accessibilityLabel(Text("Close"))

                Text(mediaItem.title)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                // Reserve the same space even when this page has no download action.
                ZStack {
                    page.downloadButton
                }
                .frame(width: actionSize, height: actionSize)
            }
            .frame(height: actionSize)
            .padding(.leading, safeAreaInsets.leading + 16)
            .padding(.trailing, safeAreaInsets.trailing + 16)
            .padding(.top, safeAreaInsets.top)
            .buttonStyle(PlainButtonStyle())
            .foregroundColor(.white)
            .background(
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: .black.opacity(0.76), location: 0),
                        .init(color: .black.opacity(0.60), location: 0.45),
                        .init(color: .black.opacity(0.14), location: 0.82),
                        .init(color: .black.opacity(0), location: 1)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .padding(.bottom, -72)
                .allowsHitTesting(false)
            )
            if !headerOnly { Spacer() }
        }
    }
}

struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    private let imageSize: CGSize?
    private let onSingleTap: () -> Void
    private let content: Content
    
    init(imageSize: CGSize?, onSingleTap: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.imageSize = imageSize
        self.onSingleTap = onSingleTap
        self.content = content()
    }
    
    func makeUIView(context: Context) -> UIScrollView {
        // set up the UIScrollView
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator  // for viewForZooming(in:)
        scrollView.maximumZoomScale = 20
        scrollView.minimumZoomScale = 1
        scrollView.bouncesZoom = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false

        let doubleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.singleTapped))
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(doubleTap)
        scrollView.addGestureRecognizer(singleTap)
        
        // create a UIHostingController to hold our SwiftUI content
        let hostedView = context.coordinator.hostingController.view!
        hostedView.translatesAutoresizingMaskIntoConstraints = true
        hostedView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostedView.frame = scrollView.bounds
        scrollView.addSubview(hostedView)
        
        return scrollView
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    func updateUIView(_ uiView: UIScrollView, context: Context) {
        let sizeChanged = context.coordinator.parent.imageSize != imageSize
        context.coordinator.parent = self
        if sizeChanged { context.coordinator.updateInsets(uiView) }
        // update the hosting controller's SwiftUI content
        context.coordinator.hostingController.view.backgroundColor = .clear
        context.coordinator.hostingController.rootView = self.content
        assert(context.coordinator.hostingController.view.superview == uiView)
    }
    
    // MARK: - Coordinator
    
    class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomableScrollView
        let hostingController: UIHostingController<Content>

        init(parent: ZoomableScrollView) {
            self.parent = parent
            self.hostingController = UIHostingController(rootView: parent.content, ignoreSafeArea: true)
        }

        @objc func singleTapped() {
            parent.onSingleTap()
        }

        @objc func doubleTapped(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            let animated = !UIAccessibility.isReduceMotionEnabled
            if scrollView.zoomScale > scrollView.minimumZoomScale {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: animated)
            } else {
                let bounds = hostingController.view.bounds
                let centerHalf = bounds.insetBy(dx: bounds.width / 4, dy: bounds.height / 4)
                scrollView.zoom(to: centerHalf, animated: animated)
            }
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            updateInsets(scrollView)
        }

        // Exclude the scaled-to-fit image's empty margins from the pan range.
        func updateInsets(_ scrollView: UIScrollView) {
            guard scrollView.zoomScale > scrollView.minimumZoomScale,
                  let image = parent.imageSize, image.width > 0, image.height > 0 else {
                scrollView.contentInset = .zero
                return
            }
            let content = scrollView.contentSize
            let fit = min(content.width / image.width, content.height / image.height)
            let x = (max(scrollView.bounds.width, image.width * fit) - content.width) / 2
            let y = (max(scrollView.bounds.height, image.height * fit) - content.height) / 2
            scrollView.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }
        
        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return hostingController.view
        }
    }
}

/// The return animation takes ownership of the live backdrop at finger-up.
struct ZoomRelease {
    let offset: CGFloat
    let velocity: CGFloat
    let backdrop: UIView
}

struct DraggableView<Content: View>: UIViewRepresentable {
    @Binding var isPresented: Bool
    @Binding var yOffset: CGFloat
    private var content: Content
    private let onZoomDismiss: ((ZoomRelease) -> Void)?
    let uiView = UIView()
    
    init(yOffset: Binding<CGFloat>,
         isPresented: Binding<Bool>,
         onZoomDismiss: ((ZoomRelease) -> Void)?,
         @ViewBuilder content: () -> Content) {
        self._yOffset = yOffset
        self._isPresented = isPresented
        self.onZoomDismiss = onZoomDismiss
        self.content = content()
    }
    
    func makeUIView(context: Context) -> UIView {
        let panGesture = UIPanGestureRecognizer(target: context.coordinator,
                                                action: #selector(context.coordinator.didDrag(gesture:)))
        panGesture.maximumNumberOfTouches = 1
        panGesture.delegate = context.coordinator
        uiView.addGestureRecognizer(panGesture)

        if onZoomDismiss != nil {
            let backdrop = context.coordinator.backdrop
            backdrop.frame = uiView.bounds
            backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            backdrop.backgroundColor = .black
            backdrop.isUserInteractionEnabled = false
            uiView.addSubview(backdrop)
        }

        let hostedView = context.coordinator.hostingController.view!
        hostedView.translatesAutoresizingMaskIntoConstraints = true
        hostedView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostedView.frame = uiView.bounds
        uiView.addSubview(hostedView)
        
        return uiView
    }
    
    func makeCoordinator() -> Coordinator {
        return Coordinator(parent: self,
                           hostingController: UIHostingController(rootView: self.content,
                                                                  ignoreSafeArea: true))
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        // update the hosting controller's SwiftUI content
        context.coordinator.hostingController.view.backgroundColor = .clear
        context.coordinator.hostingController.rootView = self.content
        assert(context.coordinator.hostingController.view.superview == uiView)
    }
    
    // MARK: - Coordinator
    
    class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var initialCenter: CGPoint = .zero
        lazy var backdrop = UIView()
        var parent: DraggableView
        var hostingController: UIHostingController<Content>
        
        init(parent: DraggableView,
             hostingController: UIHostingController<Content>) {
            self.parent = parent
            self.hostingController = hostingController
        }
        
        @objc func didDrag(gesture: UIPanGestureRecognizer) {
            guard let container = gesture.view, container.bounds.height > 0 else { return }
            let media = hostingController.view!
            let distance = max(0, gesture.translation(in: container).y)
            let progress = distance / container.bounds.height

            switch gesture.state {
            case .began:
                initialCenter = media.center
                if parent.onZoomDismiss != nil { backdrop.layer.removeAllAnimations() }
            case .changed:
                media.center.y = initialCenter.y + distance
                let fade = min(1, progress * 2)
                parent.yOffset = fade
                if parent.onZoomDismiss != nil { backdrop.alpha = 1 - fade }
            case .ended where progress > 0.1 && parent.onZoomDismiss != nil:
                parent.onZoomDismiss?(ZoomRelease(offset: media.center.y - initialCenter.y,
                                                  velocity: gesture.velocity(in: container).y,
                                                  backdrop: backdrop))
            case .ended, .cancelled, .failed:
                let dismiss = gesture.state == .ended && progress > 0.1
                let target = dismiss ? container.bounds.height * 2 : initialCenter.y
                withAnimation(.easeOut(duration: 0.2)) {
                    parent.yOffset = dismiss ? 1 : 0
                }
                UIView.animate(withDuration: 0.2, delay: 0, usingSpringWithDamping: 0.8,
                               initialSpringVelocity: 0, options: .beginFromCurrentState) {
                    media.center.y = target
                    if self.parent.onZoomDismiss != nil { self.backdrop.alpha = 1 }
                } completion: { _ in
                    if dismiss { self.parent.isPresented = false }
                }
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // While zoomed, a downward drag should pan the image, not dismiss the viewer.
            var view = touch.view
            while let current = view, current !== gestureRecognizer.view {
                if let scroll = current as? UIScrollView, scroll.zoomScale > scroll.minimumZoomScale {
                    return false
                }
                view = current.superview
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y > abs(velocity.x)
        }
    }
}

extension UIHostingController {
    convenience public init(rootView: Content, ignoreSafeArea: Bool) {
        self.init(rootView: rootView)
        
        if ignoreSafeArea {
            disableSafeArea()
        }
    }
    
    func disableSafeArea() {
        guard let viewClass = object_getClass(view) else { return }
        
        let viewSubclassName = String(cString: class_getName(viewClass)).appending("_IgnoreSafeArea")
        if let viewSubclass = NSClassFromString(viewSubclassName) {
            object_setClass(view, viewSubclass)
        }
        else {
            guard let viewClassNameUtf8 = (viewSubclassName as NSString).utf8String else { return }
            guard let viewSubclass = objc_allocateClassPair(viewClass, viewClassNameUtf8, 0) else { return }
            
            if let method = class_getInstanceMethod(UIView.self, #selector(getter: UIView.safeAreaInsets)) {
                let safeAreaInsets: @convention(block) (AnyObject) -> UIEdgeInsets = { _ in
                    return .zero
                }
                class_addMethod(viewSubclass, #selector(getter: UIView.safeAreaInsets), imp_implementationWithBlock(safeAreaInsets), method_getTypeEncoding(method))
            }
            
            objc_registerClassPair(viewSubclass)
            object_setClass(view, viewSubclass)
        }
    }
}

private struct SafeAreaInsetsKey: EnvironmentKey {
    static var defaultValue: EdgeInsets {
        (UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero).insets
    }
}

extension EnvironmentValues {
    
    var safeAreaInsets: EdgeInsets {
        self[SafeAreaInsetsKey.self]
    }
}

private extension UIEdgeInsets {
    
    var insets: EdgeInsets {
        EdgeInsets(top: top, leading: left, bottom: bottom, trailing: right)
    }
}

public struct BackgroundCleanerView: UIViewRepresentable {
    public init() {}
    
    public func makeUIView(context: Context) -> UIView {
        let view = UIView()
        DispatchQueue.main.async {
            view.superview?.superview?.backgroundColor = .clear
        }
        return view
    }
    
    public func updateUIView(_ uiView: UIView, context: Context) {}
}

func verifyUrl (urlString: String?) -> Bool {
    if let urlString = urlString {
        if let url = NSURL(string: urlString) {
            return UIApplication.shared.canOpenURL(url as URL)
        }
    }
    return false
}

struct WillDisappearHandler: UIViewControllerRepresentable {
    func makeCoordinator() -> WillDisappearHandler.Coordinator {
        Coordinator(onWillDisappear: onWillDisappear)
    }
    
    let onWillDisappear: () -> Void
    
    func makeUIViewController(context: UIViewControllerRepresentableContext<WillDisappearHandler>) -> UIViewController {
        context.coordinator
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: UIViewControllerRepresentableContext<WillDisappearHandler>) {
    }
    
    typealias UIViewControllerType = UIViewController
    
    class Coordinator: UIViewController {
        let onWillDisappear: () -> Void
        
        init(onWillDisappear: @escaping () -> Void) {
            self.onWillDisappear = onWillDisappear
            super.init(nibName: nil, bundle: nil)
        }
        
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            onWillDisappear()
        }
    }
}

struct WillDisappearModifier: ViewModifier {
    let callback: () -> Void
    
    func body(content: Content) -> some View {
        content
            .background(WillDisappearHandler(onWillDisappear: callback))
    }
}

struct DidAppearHandler: UIViewControllerRepresentable {
    func makeCoordinator() -> DidAppearHandler.Coordinator {
        Coordinator(onDidAppear: onDidAppear)
    }
    
    let onDidAppear: () -> Void
    
    func makeUIViewController(context: UIViewControllerRepresentableContext<DidAppearHandler>) -> UIViewController {
        context.coordinator
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: UIViewControllerRepresentableContext<DidAppearHandler>) {
    }
    
    typealias UIViewControllerType = UIViewController
    
    class Coordinator: UIViewController {
        let onDidAppear: () -> Void
        
        init(onDidAppear: @escaping () -> Void) {
            self.onDidAppear = onDidAppear
            super.init(nibName: nil, bundle: nil)
        }
        
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onDidAppear()
        }
    }
}

struct DidAppearModifier: ViewModifier {
    let callback: () -> Void
    
    func body(content: Content) -> some View {
        content
            .background(DidAppearHandler(onDidAppear: callback))
    }
}

extension View {
    func onWillDisappear(_ perform: @escaping () -> Void) -> some View {
        self.modifier(WillDisappearModifier(callback: perform))
    }
    
    func onDidAppear(_ perform: @escaping () -> Void) -> some View {
        self.modifier(DidAppearModifier(callback: perform))
    }
}

extension View {
    /// Applies the given transform if the given condition evaluates to `true`.
    /// - Parameters:
    ///   - condition: The condition to evaluate.
    ///   - transform: The transform to apply to the source `View`.
    /// - Returns: Either the original `View` or the modified `View` if the condition is `true`.
    @ViewBuilder func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
