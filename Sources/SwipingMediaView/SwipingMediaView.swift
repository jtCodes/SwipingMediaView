import SwiftUI
import UIKit
import SVEVideoUI
import SDWebImageSwiftUI
import Kingfisher

public struct SwipingMediaView: UIViewControllerRepresentable {
    public typealias UIViewControllerType = UIPageViewController
    @Binding var currentIndex: Int
    private let pageCount: Int
    private let makePage: (Int) -> UIViewController
    var startingIndex: Int = 0
    
    @available(*, deprecated, message: "You can now init with just mediaItems: [SwipingMediaItem] or <V: View>(views: [V]")
    public init(controllers: [AnyView] = [],
                currentIndex: Binding<Int>,
                startingIndex: Int = 0) {
        self._currentIndex = currentIndex
        self.pageCount = controllers.count
        self.makePage = { UIHostingController(rootView: controllers[$0]) }
        self.startingIndex = startingIndex
    }
    
    public init<V: View>(views: [V],
                         currentIndex: Binding<Int>,
                         startingIndex: Int = 0) {
        self._currentIndex = currentIndex
        self.pageCount = views.count
        self.makePage = { UIHostingController(rootView: AnyView(views[$0])) }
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
         onZoomDismiss: ((CGFloat, CGFloat) -> Void)?) {
        self._currentIndex = currentIndex
        self.pageCount = mediaItems.count
        self.makePage = { index in
            var view = SwipingMediaItemView(mediaItem: mediaItems[index], isPresented: isPresented)
            view.onZoomDismiss = onZoomDismiss
            return UIHostingController(rootView: AnyView(view))
        }
        self.startingIndex = startingIndex
    }
    
    
    public func makeCoordinator() -> Coordinator {
        return Coordinator(self)
    }
    
    public class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        let parent: SwipingMediaView
        private var pages: [Int: UIViewController] = [:]

        public init(_ parent: SwipingMediaView) {
            self.parent = parent
        }

        // The coordinator survives SwiftUI updates. Only build pages UIKit requests.
        func controller(at index: Int) -> UIViewController {
            if let cached = pages[index] { return cached }
            let page = parent.makePage(index)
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

class SwipingMediaViewSettings: ObservableObject {
    static let shared: SwipingMediaViewSettings = SwipingMediaViewSettings()
    @Published var isControlsVisible: Bool = false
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
    @ObservedObject var swipingMediaViewSettings: SwipingMediaViewSettings = SwipingMediaViewSettings.shared
    
    @State var yOffset: CGFloat = 0
    @State var isPlaying: Bool = true
    @State var isLoadingError: Bool = false
    @Binding var isPresented: Bool
    var mediaItem: SwipingMediaItem
    var onZoomDismiss: ((CGFloat, CGFloat) -> Void)?
    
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
    
    public var body: some View {
        ZStack {
            Color.black.opacity(1 - yOffset)
                .ignoresSafeArea(.all)
            DraggableView(yOffset: $yOffset,
                          isPresented: $isPresented,
                          onZoomDismiss: onZoomDismiss) {
                
                if mediaItem.type == .image {
                    ZoomableScrollView {
                        if let image = mediaItem.image {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            KFImage(mediaItem.url)
                                .cancelOnDisappear(true)
                                .placeholder {
                                    VStack {
                                        if (isLoadingError) {
                                            Text("Error loading image")
                                                .font(.title)
                                        } else {
                                            Image(systemName: "arrow.2.circlepath.circle")
                                                .font(.largeTitle)
                                                .opacity(0.3)
                                            Text("Loading...")
                                                .font(.title)
                                        }
                                    }
                                }
                                .onFailure { e in
                                    isLoadingError = true
                                    print("Error \(e)")
                                }
                                .resizable()
                                .scaledToFit()
                        }
                    }
                } else if mediaItem.type == .gif {
                    AnimatedImage(url: mediaItem.url)
                        .placeholder() {
                            VStack {
                                if (isLoadingError) {
                                    Text("Error loading image")
                                        .font(.title)
                                } else {
                                    Image(systemName: "arrow.2.circlepath.circle")
                                        .font(.largeTitle)
                                        .opacity(0.3)
                                    Text("Loading...")
                                        .font(.title)
                                }
                            }
                        }
                        .onFailure() {_ in
                            isLoadingError = true
                        }
                        .resizable()
                        .scaledToFit()
                } else if let url = mediaItem.url {
                    Video(url: url)
                        .isPlaying($isPlaying)
                        .loop(.constant(true))
                        .playbackControls(true)
                        .isMuted(false)
                }
            }
                          .if(mediaItem.type != .video) { view in
                              view.simultaneousGesture(
                                TapGesture().onEnded {
                                    withAnimation(.spring()) { swipingMediaViewSettings.isControlsVisible.toggle() }
                                }
                              )
                          }
            
            if (swipingMediaViewSettings.isControlsVisible == true) {
                SwipingMediaItemViewControlsView(mediaItem: mediaItem,
                                                 isPresented: $isPresented)
                .opacity((1 - yOffset) * 1.2)
            }
        }
        .onChange(of: isPresented) { newValue in
            if (isPresented == false) {
                swipingMediaViewSettings.isControlsVisible = false
            }
        }
        .onDidAppear {
            if (mediaItem.type == .video) {
                swipingMediaViewSettings.isControlsVisible = false
                isPlaying = true
            }
            print("item did apear", mediaItem.type)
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

public struct SwipingMediaItemViewControlsView: View {
    @Environment(\.safeAreaInsets) private var safeAreaInsets
    var swipingMediaViewSettings: SwipingMediaViewSettings = SwipingMediaViewSettings.shared
    var mediaItem: SwipingMediaItem
    @Binding var isPresented: Bool
    @State var isImageSaved: Bool = false
    
    public init(mediaItem: SwipingMediaItem,
                isPresented: Binding<Bool>) {
        self.mediaItem = mediaItem
        self._isPresented = isPresented
    }
    
    private func save(_ image: UIImage) {
        let imageSaver = ImageSaver()
        imageSaver.successHandler = { isImageSaved = true }
        imageSaver.writeToPhotoAlbum(image: image)
    }

    public var body: some View {
        VStack() {
            HStack(alignment: .center) {
                HStack(alignment: .center) {
                    Button {
                        swipingMediaViewSettings.isControlsVisible = false
                        isPresented = false
                    } label: {
                        Image(systemName: "x.circle.fill")
                            .foregroundColor(Color.gray)
                            .font(.system(size: 24))
                            .padding(5)
                    }
                    .frame(width: 25, height: 25, alignment: .center)
                    Spacer()
                    Text(mediaItem.title)
                        .lineLimit(nil)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Spacer()
                    if (mediaItem.shouldShowDownloadButton == true && mediaItem.type != .video) {
                        Button {
                            if mediaItem.type == .image, let image = mediaItem.image {
                                save(image)
                            } else {
                                SDWebImageManager.shared.loadImage(
                                    with: mediaItem.url,
                                    options: .continueInBackground,
                                    progress: nil
                                ) { image, _, _, _, finished, _ in
                                    if finished, let image = image { save(image) }
                                }
                            }
                        } label: {
                            Image(systemName: isImageSaved ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                                .foregroundColor(Color.gray)
                                .font(.system(size: 18))
                                .padding(5)
                        }
                    }
                }
                .padding(.leading, 15)
                .padding(.trailing, 15)
                .padding(.top, safeAreaInsets.top)
                .padding(.bottom, 15)
            }
            .frame(maxWidth: .infinity)
            .background(BackgroundBlurView(blurStyle: .systemUltraThinMaterialDark))
            Spacer()
        }
    }
}

struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    private var content: Content
    
    init(@ViewBuilder content: () -> Content) {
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
        
        // create a UIHostingController to hold our SwiftUI content
        let hostedView = context.coordinator.hostingController.view!
        hostedView.translatesAutoresizingMaskIntoConstraints = true
        hostedView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostedView.frame = scrollView.bounds
        scrollView.addSubview(hostedView)
        
        return scrollView
    }
    
    func makeCoordinator() -> Coordinator {
        return Coordinator(hostingController: UIHostingController(rootView: self.content,
                                                                  ignoreSafeArea: true))
    }
    
    func updateUIView(_ uiView: UIScrollView, context: Context) {
        // update the hosting controller's SwiftUI content
        context.coordinator.hostingController.view.backgroundColor = .clear
        context.coordinator.hostingController.rootView = self.content
        assert(context.coordinator.hostingController.view.superview == uiView)
    }
    
    // MARK: - Coordinator
    
    class Coordinator: NSObject, UIScrollViewDelegate {
        var hostingController: UIHostingController<Content>
        
        init(hostingController: UIHostingController<Content>) {
            self.hostingController = hostingController
        }
        
        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return hostingController.view
        }
    }
}

struct DraggableView<Content: View>: UIViewRepresentable {
    @Binding var isPresented: Bool
    @Binding var yOffset: CGFloat
    private var content: Content
    private let onZoomDismiss: ((CGFloat, CGFloat) -> Void)?
    let uiView = UIView()
    
    init(yOffset: Binding<CGFloat>,
         isPresented: Binding<Bool>,
         onZoomDismiss: ((CGFloat, CGFloat) -> Void)?,
         @ViewBuilder content: () -> Content) {
        self._yOffset = yOffset
        self._isPresented = isPresented
        self.onZoomDismiss = onZoomDismiss
        self.content = content()
    }
    
    func makeUIView(context: Context) -> UIView {
        let panGesture = UIPanGestureRecognizer(target: context.coordinator,
                                                action: #selector(context.coordinator.didDrag(gesture:)))
        panGesture.delegate = context.coordinator
        uiView.addGestureRecognizer(panGesture)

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
            case .changed:
                media.center.y = initialCenter.y + distance
                parent.yOffset = min(1, progress * 2)
            case .ended where progress > 0.1 && parent.onZoomDismiss != nil:
                // The thumbnail animation continues from the finger's release point.
                parent.onZoomDismiss?(distance, gesture.velocity(in: container).y)
            case .ended, .cancelled, .failed:
                let dismiss = gesture.state == .ended && progress > 0.1
                let target = dismiss ? container.bounds.height * 2 : initialCenter.y
                withAnimation(.easeOut(duration: 0.2)) {
                    parent.yOffset = dismiss ? 1 : 0
                }
                UIView.animate(withDuration: 0.2, delay: 0, usingSpringWithDamping: 0.8,
                               initialSpringVelocity: 0, options: .beginFromCurrentState) {
                    media.center.y = target
                } completion: { _ in
                    if dismiss { self.parent.isPresented = false }
                }
            default:
                break
            }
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

struct BackgroundBlurView: UIViewRepresentable {
    var blurStyle: UIBlurEffect.Style
    
    func makeUIView(context: Context) -> UIView {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: blurStyle))
        view.autoresizingMask = [.flexibleHeight]
        //        DispatchQueue.main.async {
        //            view.superview?.superview?.backgroundColor = .clear
        //        }
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {}
}

class ImageSaver: NSObject {
    var successHandler: (() -> Void)?
    var errorHandler: ((Error) -> Void)?
    
    func writeToPhotoAlbum(image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(saveCompleted), nil)
    }
    
    @objc func saveCompleted(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        if let error = error {
            errorHandler?(error)
        } else {
            successHandler?()
        }
    }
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
