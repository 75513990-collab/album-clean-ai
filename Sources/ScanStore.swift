import Foundation
import Photos
import SwiftUI

@MainActor
final class ScanStore: ObservableObject {
    @Published var authStatus: PHAuthorizationStatus = .notDetermined
    @Published var totalPhotosCount: Int = 0
    @Published var totalVideosCount: Int = 0
    @Published var scannedCount: Int = 0
    @Published var isScanning: Bool = false
    @Published var runFullOCR: Bool = false

    @Published var scannedMap: [String: ScannedAsset] = [:]
    @Published var similarPhotoGroups: [SimilarGroup] = []
    @Published var similarVideoGroups: [SimilarGroup] = []
    @Published var sensitivity: CleanupSensitivity = .balanced {
        didSet {
            Task { await recomputeGroups() }
        }
    }

    @Published var selectedToDelete: Set<String> = []
    @Published var freedBytesTotal: Int64 = 0
    @Published var statusBanner: String = ""

    private var scanTask: Task<Void, Never>?
    private let cacheURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("album_scan_cache_v1.json")
    }()

    init() {
        loadCache()
    }

    var allScannedAssets: [ScannedAsset] {
        Array(scannedMap.values)
    }

    var junkCandidates: [ScannedAsset] {
        allScannedAssets
            .filter { $0.isJunkCandidate }
            .sorted { $0.qualityScore < $1.qualityScore }
    }

    var blurCandidates: [ScannedAsset] {
        allScannedAssets
            .filter { !$0.isVideo && !$0.isFavorite && $0.blurScore < 0.22 }
            .sorted { $0.blurScore < $1.blurScore }
    }

    var utilityCandidates: [ScannedAsset] {
        allScannedAssets
            .filter { !$0.isVideo && !$0.isFavorite && ($0.isUtility || $0.isScreenshot) }
            .sorted { $0.creationTimestamp > $1.creationTimestamp }
    }

    var allVideosSortedBySize: [ScannedAsset] {
        allScannedAssets
            .filter { $0.isVideo }
            .sorted { $0.fileSize > $1.fileSize }
    }

    var shortVideos: [ScannedAsset] {
        allScannedAssets
            .filter { $0.isVideo && $0.duration > 0 && $0.duration <= 3.5 }
            .sorted { $0.creationTimestamp > $1.creationTimestamp }
    }

    var screenRecordings: [ScannedAsset] {
        allScannedAssets
            .filter { $0.isVideo && $0.isScreenRecording }
            .sorted { $0.fileSize > $1.fileSize }
    }

    var selectedDeleteBytes: Int64 {
        selectedToDelete.reduce(Int64(0)) { sum, id in
            sum + (scannedMap[id]?.fileSize ?? 0)
        }
    }

    var estimatedReclaimableBytes: Int64 {
        let simBytes = similarPhotoGroups.reduce(Int64(0)) { $0 + $1.totalReclaimableBytes }
        let vidSimBytes = similarVideoGroups.reduce(Int64(0)) { $0 + $1.totalReclaimableBytes }
        let junkBytes = junkCandidates.reduce(Int64(0)) { $0 + $1.fileSize }
        return simBytes + vidSimBytes + junkBytes
    }

    func prepareAuthorizationAndCounts() async {
        let status = await PhotoLibraryService.shared.requestAuthorization()
        authStatus = status
        guard status == .authorized || status == .limited else { return }

        let all = PhotoLibraryService.shared.fetchAllAssets()
        totalPhotosCount = all.filter { $0.mediaType == .image }.count
        totalVideosCount = all.filter { $0.mediaType == .video }.count

        let existingIds = Set(all.map { $0.localIdentifier })
        let staleIds = Set(scannedMap.keys).subtracting(existingIds)
        if !staleIds.isEmpty {
            for id in staleIds {
                scannedMap.removeValue(forKey: id)
                selectedToDelete.remove(id)
            }
            saveCache()
        }
        scannedCount = scannedMap.count
        if !scannedMap.isEmpty && similarPhotoGroups.isEmpty {
            await recomputeGroups()
        }
    }

    func startOrResumeScan() {
        guard !isScanning else { return }
        isScanning = true
        statusBanner = "正在本地离线扫描相册..."

        scanTask = Task {
            let status = await PhotoLibraryService.shared.requestAuthorization()
            authStatus = status
            guard status == .authorized || status == .limited else {
                isScanning = false
                statusBanner = "请先允许访问照片"
                return
            }

            let allAssets = PhotoLibraryService.shared.fetchAllAssets()
            totalPhotosCount = allAssets.filter { $0.mediaType == .image }.count
            totalVideosCount = allAssets.filter { $0.mediaType == .video }.count

            let pending = allAssets.filter { scannedMap[$0.localIdentifier] == nil }
            var processedSinceSave = 0

            for phAsset in pending {
                if Task.isCancelled { break }
                let id = phAsset.localIdentifier
                let isVideo = phAsset.mediaType == .video
                let isScreenshot = !isVideo && phAsset.mediaSubtypes.contains(.photoScreenshot)
                let isScreenRec = isVideo ? PhotoLibraryService.shared.isScreenRecording(asset: phAsset) : false
                let size = PhotoLibraryService.shared.fileSize(for: phAsset)
                let ts = phAsset.creationDate?.timeIntervalSince1970 ?? 0

                if let cgImage = await PhotoLibraryService.shared.requestScanCGImage(for: phAsset) {
                    let fullOCR = self.runFullOCR
                    let result = await Task.detached(priority: .utility) {
                        await VisionAnalyzer.analyze(
                            cgImage: cgImage,
                            isScreenshot: isScreenshot,
                            runFullOCR: fullOCR
                        )
                    }.value

                    let item = ScannedAsset(
                        id: id,
                        isVideo: isVideo,
                        creationTimestamp: ts,
                        pixelWidth: phAsset.pixelWidth,
                        pixelHeight: phAsset.pixelHeight,
                        fileSize: size,
                        duration: phAsset.duration,
                        isScreenshot: isScreenshot,
                        isFavorite: phAsset.isFavorite,
                        isScreenRecording: isScreenRec,
                        aestheticScore: result.aestheticScore,
                        isUtility: result.isUtility,
                        blurScore: result.blurScore,
                        topLabels: result.topLabels,
                        ocrText: result.ocrText,
                        featurePrintData: result.featurePrintData
                    )
                    scannedMap[id] = item
                } else {
                    let item = ScannedAsset(
                        id: id,
                        isVideo: isVideo,
                        creationTimestamp: ts,
                        pixelWidth: phAsset.pixelWidth,
                        pixelHeight: phAsset.pixelHeight,
                        fileSize: size,
                        duration: phAsset.duration,
                        isScreenshot: isScreenshot,
                        isFavorite: phAsset.isFavorite,
                        isScreenRecording: isScreenRec,
                        aestheticScore: 0,
                        isUtility: isScreenshot,
                        blurScore: 0.5,
                        topLabels: [],
                        ocrText: "",
                        featurePrintData: nil
                    )
                    scannedMap[id] = item
                }

                scannedCount = scannedMap.count
                processedSinceSave += 1
                if processedSinceSave >= 80 {
                    processedSinceSave = 0
                    saveCache()
                }
            }

            saveCache()
            await recomputeGroups()
            isScanning = false
            statusBanner = "扫描完成，AI 已整理好推荐留删清单"
        }
    }

    func pauseScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        saveCache()
        statusBanner = "已暂停扫描，进度已保存"
    }

    func recomputeGroups() async {
        let assets = allScannedAssets
        let threshold = sensitivity.distanceThreshold
        let (pGroups, vGroups) = await Task.detached(priority: .userInitiated) {
            let photos = VisionAnalyzer.clusterSimilarAssets(assets: assets, threshold: threshold, isVideoMode: false)
            let videos = VisionAnalyzer.clusterSimilarAssets(assets: assets, threshold: threshold, isVideoMode: true)
            return (photos, videos)
        }.value

        similarPhotoGroups = pGroups
        similarVideoGroups = vGroups
    }

    func selectAllSimilarRedundant() {
        for group in similarPhotoGroups {
            for id in group.redundantIds {
                selectedToDelete.insert(id)
            }
            selectedToDelete.remove(group.bestAssetId)
        }
    }

    func selectAllJunkCandidates() {
        for item in junkCandidates {
            selectedToDelete.insert(item.id)
        }
    }

    func toggleDeleteSelection(_ id: String) {
        if selectedToDelete.contains(id) {
            selectedToDelete.remove(id)
        } else {
            selectedToDelete.insert(id)
        }
    }

    func clearDeleteSelection() {
        selectedToDelete.removeAll()
    }

    func executeDeleteSelected() async {
        let ids = Array(selectedToDelete)
        guard !ids.isEmpty else { return }
        let bytesToFree = selectedDeleteBytes
        do {
            try await PhotoLibraryService.shared.deleteAssets(ids: ids)
            for id in ids {
                scannedMap.removeValue(forKey: id)
                selectedToDelete.remove(id)
            }
            freedBytesTotal += bytesToFree
            scannedCount = scannedMap.count
            saveCache()
            await recomputeGroups()
            statusBanner = "已清理 \(ids.count) 项，释放 \(ByteFormatter.string(from: bytesToFree))"
        } catch {
            statusBanner = "已取消删除或删除失败"
        }
    }

    func clearCacheAndRescan() {
        pauseScan()
        scannedMap.removeAll()
        similarPhotoGroups.removeAll()
        similarVideoGroups.removeAll()
        selectedToDelete.removeAll()
        scannedCount = 0
        try? FileManager.default.removeItem(at: cacheURL)
        startOrResumeScan()
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let items = try? JSONDecoder().decode([ScannedAsset].self, from: data) else {
            return
        }
        var dict: [String: ScannedAsset] = [:]
        dict.reserveCapacity(items.count)
        for item in items {
            dict[item.id] = item
        }
        scannedMap = dict
        scannedCount = dict.count
    }

    private func saveCache() {
        let items = Array(scannedMap.values)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}
