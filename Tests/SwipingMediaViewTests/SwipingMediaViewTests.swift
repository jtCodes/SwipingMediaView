import SwiftUI
import XCTest
@testable import SwipingMediaView

final class SwipingMediaViewTests: XCTestCase {
    @MainActor
    func testOnlyCompletedSwipesChangeTheReturnThumbnail() {
        var selectedIndex = 1
        let selection = Binding(get: { selectedIndex }, set: { selectedIndex = $0 })
        let gallery = SwipingMediaView(
            mediaItems: [SwipingMediaItem(url: "first", type: .image),
                         SwipingMediaItem(url: "second", type: .image)],
            isPresented: .constant(true), currentIndex: selection, startingIndex: selectedIndex,
            onZoomDismiss: { _, _ in }
        )
        let coordinator = gallery.makeCoordinator()
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        let previous = [coordinator.controller(at: 1)]
        pager.setViewControllers([coordinator.controller(at: 0)], direction: .forward, animated: false)
        coordinator.pageViewController(pager, didFinishAnimating: true,
                                       previousViewControllers: previous, transitionCompleted: false)
        XCTAssertEqual(selectedIndex, 1)
        coordinator.pageViewController(pager, didFinishAnimating: true,
                                       previousViewControllers: previous, transitionCompleted: true)
        XCTAssertEqual(selectedIndex, 0)
    }

    @MainActor
    func testBothPresentationModesInstallOneContentDragGesture() {
        for zoomsToThumbnail in [false, true] {
            let drag = DraggableView(yOffset: .constant(0), isPresented: .constant(true),
                                     onZoomDismiss: zoomsToThumbnail ? { _, _ in } : nil) { Color.black }
            let host = UIHostingController(rootView: drag)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
            window.rootViewController = host
            window.isHidden = false
            defer { window.isHidden = true }
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            XCTAssertNotNil(drag.uiView.superview)
            let pans = drag.uiView.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }
            XCTAssertEqual(pans?.count, 1)
        }
    }
}
