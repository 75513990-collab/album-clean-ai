import Foundation
import Photos
import UIKit

final class PhotoLibraryService {
    static let shared = PhotoLibraryService()
    private let imageManager = PHCachingImageManager()

    private init() {}

    func requestAuthorization() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .authorized || current == .limited {
            return current
        }
        return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func fetchAllAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(options: options)
        var list: [PHAsset] = []
        list.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image || asset.mediaType == .video {
                list.append(asset)
            }
        }
        return list
    }

    func fetchAssetMap(for ids: [String]) -> [String: PHAsset] {
        guard !ids.isEmpty else { return [:] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var dict: [String: PHAsset] = [:]
        dict.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            dict[asset.localIdentifier] = asset
        }
        return dict
    }

    func fileSize(for asset: PHAsset) -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset)
        for res in resources {
            if let size = res.value(forKey: "fileSize") as? Int64, size > 0 {
                return size
            }
        }
        return 0
    }

    func isScreenRecording(asset: PHAsset) -> Bool {
        guard asset.mediaType == .video else { return false }
        let resources = PHAssetResource.assetResources(for: asset)
        for res in resources {
            let name = res.originalFilename.lowercased()
            if name.contains("rpreplay") || name.contains("screen") || name.contains("录屏") {
                return true
            }
        }
        return false
    }

    func requestScanCGImage(for asset: PHAsset, targetDimension: CGFloat = 299) async -> CGImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .fastFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            options.isSynchronous = false

            var resumed = false
            let size = CGSize(width: targetDimension, height: targetDimension)
            imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                if resumed { return }
                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                if cancelled {
                    resumed = true
                    continuation.resume(returning: nil)
                    return
                }
                resumed = true
                continuation.resume(returning: image?.cgImage)
            }
        }
    }

    func requestDisplayImage(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            var resumed = false
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, info in
                if resumed { return }
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded || image != nil {
                    if !isDegraded {
                        resumed = true
                        continuation.resume(returning: image)
                    }
                } else {
                    resumed = true
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func requestAVAsset(for asset: PHAsset) async -> AVAsset? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.deliveryMode = .automatic
            options.isNetworkAccessAllowed = true
            imageManager.requestAVAsset(for: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: avAsset)
            }
        }
    }

    func deleteAssets(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    func addAssets(ids: [String], toAlbumNamed albumName: String) async throws {
        let trimmed = albumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !trimmed.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }

        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title = %@", trimmed)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: fetchOptions).firstObject

        try await PHPhotoLibrary.shared().performChanges {
            if let collection = existing,
               let addReq = PHAssetCollectionChangeRequest(for: collection) {
                addReq.addAssets(assets)
            } else {
                let createReq = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: trimmed)
                createReq.addAssets(assets)
            }
        }
    }
}
