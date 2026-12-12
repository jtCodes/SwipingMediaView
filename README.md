# SwipingMediaView

**Add a Photos-style viewer to the SwiftUI layout you already have.**

Tap a thumbnail to go full screen. Swipe through photos, GIFs, and videos.
Double-tap a photo or GIF to zoom to 2×, or pinch to choose the zoom level.
Double-tap again to reset, then drag down to return to your row or grid.

![Swiping between media and dragging to dismiss](https://user-images.githubusercontent.com/23707104/189515150-98464eb3-def0-4214-beea-ed9105a13a20.gif)

## Quick start with SwipingMediaGallery

Start with `SwipingMediaGallery`. You arrange the thumbnails in SwiftUI.
The gallery handles taps, selection, presentation, and dismissal without
requiring any `@State` or `@Namespace` setup.

```swift
import SwiftUI
import SwipingMediaView

struct ContentView: View {
    private let items = [
        SwipingMediaItem(url: "https://picsum.photos/id/10/1200/800", type: .image),
        SwipingMediaItem(url: "https://picsum.photos/id/20/1200/800", type: .image),
        SwipingMediaItem(url: "https://picsum.photos/id/30/1200/800", type: .image)
    ]

    var body: some View {
        SwipingMediaGallery(items: items) { thumbnails in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(thumbnails) { thumbnail in
                        thumbnail
                            .frame(width: 160, height: 200)
                            .cornerRadius(8)
                    }
                }
            }
        }
    }
}
```

Tap a thumbnail to open it. Swipe to another photo, then drag down to return
to that photo in the row. On iOS 18 and later, the gallery zooms to and from
the thumbnail by default. Earlier versions use standard full-screen presentation.

[Open the example project](Example/Example.xcodeproj) or [read the demo code](Example/Example/ContentView.swift)
for a grid with mixed media, a custom video poster, and a zoom toggle.

## Installation

The package supports iOS 14 and later. In Xcode, choose **File → Add Package
Dependencies**, enter `https://github.com/jtCodes/SwipingMediaView.git`, and
add the `SwipingMediaView` product to your app target. For local development,
add the folder containing [Package.swift](Package.swift) as a local package.

## Choose your layout

The gallery supplies a collection of SwiftUI views. You control the scroll
direction, number of columns, spacing, thumbnail size, and shape. For a grid,
use the same `items` with a different layout closure.

```swift
SwipingMediaGallery(items: items) { thumbnails in
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
            ForEach(thumbnails) { thumbnail in
                thumbnail
                    .aspectRatio(1, contentMode: .fit)
                    .cornerRadius(12)
            }
        }
    }
}
```

Keep the scroll view inside the gallery closure so the gallery can scroll the
selected thumbnail into view after a swipe. Each thumbnail's ID is its index.
If you assign explicit scroll IDs, use `.id(thumbnail.index)`. Keep the item
order stable while the viewer is open.

The zoom preview rounds its corners automatically as it approaches the thumbnail.
Keep your usual SwiftUI styling. For an exact radius on both the thumbnail and
the preview, you can use `.swipingMediaCornerRadius(12)` in place of `.cornerRadius(12)`.

## Mix local images, remote photos, GIFs, and videos

Use `SwipingMediaItem` for each entry. Pass a `UIImage` directly for a local
photo, or use `thumbnailURL` for a smaller preview or video poster.

```swift
let items = [
    SwipingMediaItem(image: photo, title: "Local photo"),
    SwipingMediaItem(url: originalURL.absoluteString, type: .image,
                     thumbnailURL: previewURL, shouldShowDownloadButton: true),
    SwipingMediaItem(url: gifURL.absoluteString, type: .gif),
    SwipingMediaItem(url: videoURL.absoluteString, type: .video,
                     thumbnailURL: posterURL)
]
```

For a photo with a cached `UIImage?`, use
`SwipingMediaItem(url: url, type: .image, image: cachedPhoto)`. A supplied image
bypasses Kingfisher for both the thumbnail and full-screen photo. If it's nil,
the gallery uses the URL. For GIFs and videos, `image:` supplies a poster and
playback uses the URL.

If you enable the save button, add `NSPhotoLibraryAddUsageDescription` to your
app's `Info.plist` with a message explaining why the app saves photos.
The viewer requests add-only access on the first save. It shows a spinner while
saving. Once Photos confirms the save, the download arrow briefly turns into
a checkmark and then returns. If access is denied,
the viewer offers an **Open Settings** button. After allowing access, tap save again.

## Use your own thumbnail view

Keep `SwipingMediaGallery` and replace just the cell inside `ForEach`. Apply
`.swipingMediaThumbnail(thumbnail)` after sizing your view. The
modifier handles taps and captures the visible thumbnail for the transition.

```swift
ForEach(thumbnails) { thumbnail in
    MyThumbnailView(item: thumbnail.item)
        .frame(width: 120, height: 90)
        .swipingMediaThumbnail(thumbnail)
        .cornerRadius(8)
}
```

If your loader already provides an uncropped `UIImage`, pass it with
`.swipingMediaThumbnail(thumbnail, image: preview)` for a sharper zoom.
Add badges after the modifier to keep them out of the captured image.
Use `thumbnail.isPresented` to hide a badge while its item is open.

## Optional gallery controls

Apply these modifiers directly to `SwipingMediaGallery` when your app needs
to observe or control the viewer.

| Modifier | Behavior |
| --- | --- |
| `.currentIndex($index)` | Sets the opening item and tracks swipes. |
| `.isPresented($showGallery)` | Opens or closes the viewer from code. |
| `.onIndexChange { index in print(index) }` | Reports selection changes without a binding. |
| `.zoomTransitionEnabled(false)` | Uses the standard full-screen transition. |

To open a specific item programmatically, supply both bindings, set `index` to
a valid item index, then set `showGallery` to `true`.

## Customize the viewer overlay

Add `.swipingMediaOverlay` to `SwipingMediaGallery` or after `.swipingMediaCover`
to replace the photo and GIF controls. One overlay stays in place as you swipe.
Tap the media to show or hide it. Videos keep their playback controls.

```swift
SwipingMediaGallery(items: items) { thumbnails in
    ScrollView(.horizontal) {
        HStack {
            ForEach(thumbnails) { thumbnail in
                thumbnail.frame(width: 100, height: 100).cornerRadius(12)
            }
        }
    }
}
.swipingMediaOverlay { page in
    VStack {
        HStack {
            Button("Done", action: page.dismiss)
            Spacer()
            Text("\(page.index + 1) of \(page.count)")
            Spacer()
            page.downloadButton.frame(width: 44, height: 44)
        }
        Spacer()
        Text(page.item.title)
    }
    .foregroundColor(.white)
    .padding(.horizontal, 16)
}
```

`page.downloadButton` includes the spinner and animated checkmark. It appears
for items with `shouldShowDownloadButton: true`. To design your own button,
replace it with the following inside the overlay.

```swift
if page.canDownload {
    Button(action: page.download) {
        if page.isDownloading {
            ProgressView()
        } else {
            Text(page.isDownloaded ? "Saved" : "Save")
        }
    }
    .disabled(page.isDownloading || page.isDownloaded)
}
```

Both options handle Photos permission and save errors. `isDownloaded` is true
only during the brief success confirmation.

## Lower-level APIs

If your app already owns selection and presentation, use `.swipingMediaCover`
directly. The following example wires the same namespace and bindings to
each thumbnail and the cover.

```swift
struct ManualGallery: View {
    let items: [SwipingMediaItem]
    @Namespace private var gallery
    @State private var index = 0
    @State private var presented = false

    var body: some View {
        HStack {
            ForEach(items.indices, id: \.self) { i in
                SwipingMediaThumbnailItem(mediaItem: items[i], index: i, in: gallery,
                                         isPresented: $presented, currentIndex: $index)
                    .frame(width: 100, height: 100)
            }
        }
        .swipingMediaCover(isPresented: $presented, mediaItems: items,
                           currentIndex: $index, zoomTransition: gallery)
    }
}
```

- For a custom thumbnail, use `.swipingMediaThumbnail(i, in: gallery)` to
  handle selection and presentation.
- For your own button, mark its label with
  `.swipingMediaTransitionSource(index: i, in: gallery, image: preview)`.
  Set `index` and then `presented` in your action.
- For fully custom pages, present
  `SwipingMediaView(views: pages, currentIndex: $index, startingIndex: index)`
  in your own `.fullScreenCover`. Your pages control dismissal.
