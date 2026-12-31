import Foundation
import Vision
import CoreGraphics
import UIKit

enum VisionAnalyzer {

    struct AnalysisOutput {
        let aestheticScore: Float
        let isUtility: Bool
        let blurScore: Float
        let topLabels: [String]
        let ocrText: String
        let featurePrintData: Data?
    }

    static func analyze(
        cgImage: CGImage,
        isScreenshot: Bool,
        runFullOCR: Bool
    ) async -> AnalysisOutput {
        var aestheticScore: Float = 0.0
        var isUtility = false

        do {
            let aesReq = CalculateImageAestheticsScoresRequest()
            let obs = try await aesReq.perform(on: cgImage)
            aestheticScore = obs.overallScore
            isUtility = obs.isUtility
        } catch {
            aestheticScore = 0.0
            isUtility = isScreenshot
        }

        let blurScore = computeSharpnessScore(cgImage: cgImage)

        var featureData: Data? = nil
        var labels: [String] = []
        var ocrText = ""

        autoreleasepool {
            let fpReq = VNGenerateImageFeaturePrintRequest()
            let clsReq = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([fpReq, clsReq])
                if let fp = fpReq.results?.first {
                    featureData = try? NSKeyedArchiver.archivedData(withRootObject: fp, requiringSecureCoding: true)
                }
                if let observations = clsReq.results {
                    labels = observations
                        .filter { $0.confidence >= 0.15 }
                        .prefix(8)
                        .map { $0.identifier }
                }
            } catch {
                // Keep defaults on error
            }

            if isScreenshot || isUtility || runFullOCR {
                let textReq = VNRecognizeTextRequest()
                textReq.recognitionLevel = .fast
                textReq.recognitionLanguages = ["zh-Hans", "en-US"]
                textReq.usesLanguageCorrection = false
                let ocrHandler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                if (try? ocrHandler.perform([textReq])) != nil,
                   let textObs = textReq.results {
                    let joined = textObs
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: " ")
                    if joined.count > 200 {
                        ocrText = String(joined.prefix(200))
                    } else {
                        ocrText = joined
                    }
                }
            }
        }

        return AnalysisOutput(
            aestheticScore: aestheticScore,
            isUtility: isUtility,
            blurScore: blurScore,
            topLabels: labels,
            ocrText: ocrText,
            featurePrintData: featureData
        )
    }

    /// 轻量级拉普拉斯方差清晰度评分 (0...1)
    private static func computeSharpnessScore(cgImage: CGImage) -> Float {
        let size = 96
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var pixels = [UInt8](repeating: 0, count: size * size)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0.5
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var sum: Double = 0
        var sumSq: Double = 0
        var count = 0

        for y in 1..<(size - 1) {
            let rowOffset = y * size
            for x in 1..<(size - 1) {
                let idx = rowOffset + x
                let center = Int(pixels[idx])
                let lap = Int(pixels[idx - 1])
                    + Int(pixels[idx + 1])
                    + Int(pixels[idx - size])
                    + Int(pixels[idx + size])
                    - 4 * center
                let val = Double(lap)
                sum += val
                sumSq += val * val
                count += 1
            }
        }

        guard count > 0 else { return 0.5 }
        let mean = sum / Double(count)
        let variance = max(0, (sumSq / Double(count)) - (mean * mean))
        let normalized = min(1.0, sqrt(variance) / 42.0)
        return Float(normalized)
    }

    // MARK: - FeaturePrint 相似度聚类

    static func decodeFeaturePrint(_ data: Data?) -> VNFeaturePrintObservation? {
        guard let data else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
    }

    static func clusterSimilarAssets(
        assets: [ScannedAsset],
        threshold: Float,
        isVideoMode: Bool
    ) -> [SimilarGroup] {
        let candidates = assets
            .filter { $0.isVideo == isVideoMode && $0.featurePrintData != nil }
            .sorted { $0.creationTimestamp > $1.creationTimestamp }

        guard candidates.count >= 2 else { return [] }

        var fpMap: [Int: VNFeaturePrintObservation] = [:]
        fpMap.reserveCapacity(candidates.count)
        for (i, item) in candidates.enumerated() {
            if let fp = decodeFeaturePrint(item.featurePrintData) {
                fpMap[i] = fp
            }
        }

        var parent = Array(0..<candidates.count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root {
                parent[root] = parent[parent[root]]
                root = parent[root]
            }
            return root
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        // 1. 时间滑窗对比（连拍与相近时间保存）
        let windowCount = isVideoMode ? 12 : 18
        for i in 0..<candidates.count {
            guard let fpI = fpMap[i] else { continue }
            let upper = min(candidates.count, i + windowCount)
            for j in (i + 1)..<upper {
                guard let fpJ = fpMap[j] else { continue }
                if isVideoMode && abs(candidates[i].duration - candidates[j].duration) > 5.0 {
                    continue
                }
                var dist: Float = 999
                if (try? fpI.computeDistance(&dist, to: fpJ)) != nil, dist <= threshold {
                    union(i, j)
                }
            }
        }

        // 2. 跨时间同尺寸桶对比（抓不同时间重复保存的动漫壁纸/表情包）
        if !isVideoMode {
            var sizeBuckets: [String: [Int]] = [:]
            for (idx, item) in candidates.enumerated() {
                let key = "\(item.pixelWidth)x\(item.pixelHeight)"
                sizeBuckets[key, default: []].append(idx)
            }
            for (_, indices) in sizeBuckets where indices.count >= 2 && indices.count <= 400 {
                for a in 0..<indices.count {
                    let i = indices[a]
                    guard let fpI = fpMap[i] else { continue }
                    let maxCompare = min(indices.count, a + 25)
                    for b in (a + 1)..<maxCompare {
                        let j = indices[b]
                        if find(i) == find(j) { continue }
                        guard let fpJ = fpMap[j] else { continue }
                        var dist: Float = 999
                        if (try? fpI.computeDistance(&dist, to: fpJ)) != nil, dist <= threshold * 0.92 {
                            union(i, j)
                        }
                    }
                }
            }
        }

        var groupsDict: [Int: [ScannedAsset]] = [:]
        for i in 0..<candidates.count {
            let root = find(i)
            groupsDict[root, default: []].append(candidates[i])
        }

        var groups: [SimilarGroup] = []
        for (_, members) in groupsDict where members.count >= 2 {
            let sorted = members.sorted { $0.qualityScore > $1.qualityScore }
            guard let best = sorted.first else { continue }
            let reclaimable = sorted.dropFirst().reduce(Int64(0)) { $0 + $1.fileSize }
            groups.append(
                SimilarGroup(
                    id: best.id,
                    bestAssetId: best.id,
                    assetIds: sorted.map { $0.id },
                    isVideoGroup: isVideoMode,
                    totalReclaimableBytes: reclaimable
                )
            )
        }

        return groups.sorted { $0.totalReclaimableBytes > $1.totalReclaimableBytes }
    }

    static func findSimilarTo(
        targetId: String,
        in assets: [ScannedAsset],
        maxResults: Int = 60
    ) -> [ScannedAsset] {
        guard let target = assets.first(where: { $0.id == targetId }),
              let targetFP = decodeFeaturePrint(target.featurePrintData) else {
            return []
        }

        var scored: [(ScannedAsset, Float)] = []
        for item in assets where !item.isVideo && item.id != targetId {
            guard let fp = decodeFeaturePrint(item.featurePrintData) else { continue }
            var dist: Float = 999
            if (try? targetFP.computeDistance(&dist, to: fp)) != nil, dist < 0.85 {
                scored.append((item, dist))
            }
        }
        return scored.sorted { $0.1 < $1.1 }.prefix(maxResults).map { $0.0 }
    }
}
