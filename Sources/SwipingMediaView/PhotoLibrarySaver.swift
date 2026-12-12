import Kingfisher
import Photos
import SDWebImageSwiftUI
import UIKit

enum PhotoSaveError: Error, Identifiable {
    case missingUsageDescription, denied, restricted, download, save

    var id: Self { self }
}

enum PhotoLibrarySaver {
    private enum Resource {
        case image(UIImage)
        case gif(Data)
    }

    static func save(_ item: SwipingMediaItem) async throws {
        guard let reason = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PhotoSaveError.missingUsageDescription
        }

        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        try checkAccess(status)

        let resource = try await load(item)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                switch resource {
                case .image(let image):
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                case .gif(let data):
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
            }
        } catch {
            // Access can change while the original is downloading.
            try checkAccess(PHPhotoLibrary.authorizationStatus(for: .addOnly))
            throw PhotoSaveError.save
        }
    }

    private static func checkAccess(_ status: PHAuthorizationStatus) throws {
        switch status {
        case .authorized, .limited: return
        case .denied: throw PhotoSaveError.denied
        case .restricted: throw PhotoSaveError.restricted
        default: throw PhotoSaveError.save
        }
    }

    private static func load(_ item: SwipingMediaItem) async throws -> Resource {
        if item.type == .image, let image = item.image { return .image(image) }
        guard let url = item.url else { throw PhotoSaveError.download }
        if item.type == .image {
            return try await withCheckedThrowingContinuation { continuation in
                KingfisherManager.shared.retrieveImage(with: url) { result in
                    switch result {
                    case .success(let value): continuation.resume(returning: .image(value.image))
                    case .failure: continuation.resume(throwing: PhotoSaveError.download)
                    }
                }
            }
        }

        // Keep the original animation, even when the viewer has a cached poster.
        guard item.type == .gif else { throw PhotoSaveError.download }
        return try await withCheckedThrowingContinuation { continuation in
            SDWebImageManager.shared.loadImage(
                with: url, options: [.continueInBackground, .queryMemoryData], progress: nil
            ) { _, data, error, _, finished, _ in
                guard finished else { return }
                if error == nil, let data = data, !data.isEmpty {
                    continuation.resume(returning: .gif(data))
                } else {
                    continuation.resume(throwing: PhotoSaveError.download)
                }
            }
        }
    }
}
