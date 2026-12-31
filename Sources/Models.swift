import Foundation

struct ScannedAsset: Identifiable, Codable, Hashable {
    let id: String
    let isVideo: Bool
    let creationTimestamp: TimeInterval
    let pixelWidth: Int
    let pixelHeight: Int
    let fileSize: Int64
    let duration: Double
    let isScreenshot: Bool
    let isFavorite: Bool
    let isScreenRecording: Bool
    let aestheticScore: Float
    let isUtility: Bool
    let blurScore: Float
    let topLabels: [String]
    let ocrText: String
    let featurePrintData: Data?

    var aspectRatio: Double {
        guard pixelHeight > 0 else { return 1.0 }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    /// 综合质量分：用于相似组挑“最佳保留图”
    var qualityScore: Float {
        let favBonus: Float = isFavorite ? 0.45 : 0.0
        let utilPenalty: Float = isUtility ? -0.35 : 0.0
        let mp = Float(min(pixelWidth * pixelHeight, 12_000_000)) / 12_000_000.0
        return aestheticScore * 0.55 + blurScore * 0.35 + mp * 0.20 + favBonus + utilPenalty
    }

    var isVerticalWallpaper: Bool {
        !isVideo && !isScreenshot && pixelHeight >= 1080 && pixelHeight > pixelWidth && (Double(pixelHeight) / Double(max(pixelWidth, 1))) >= 1.6
    }

    var isHorizontalWallpaper: Bool {
        !isVideo && !isScreenshot && pixelWidth >= 1280 && pixelWidth > pixelHeight && (Double(pixelWidth) / Double(max(pixelHeight, 1))) >= 1.5
    }

    var isAnimeLike: Bool {
        if isVideo { return false }
        let animeKeywords = ["illustration", "cartoon", "comics", "drawing", "art", "graphic", "poster", "painting", "sketch", "animation"]
        let matched = topLabels.contains { label in
            let lower = label.lowercased()
            return animeKeywords.contains { lower.contains($0) }
        }
        return matched && !isScreenshot
    }

    var isJunkCandidate: Bool {
        if isVideo || isFavorite { return false }
        if blurScore < 0.22 { return true }
        if isUtility && aestheticScore < 0.05 { return true }
        if aestheticScore < -0.25 { return true }
        if isScreenshot && ocrText.isEmpty && aestheticScore < 0.0 { return true }
        return false
    }

    var junkReasons: [String] {
        var reasons: [String] = []
        if blurScore < 0.22 { reasons.append("糊片") }
        if isUtility { reasons.append("实用废图") }
        if aestheticScore < -0.25 { reasons.append("低美感") }
        if isScreenshot { reasons.append("截图") }
        return reasons
    }
}

struct SimilarGroup: Identifiable, Hashable {
    let id: String
    let bestAssetId: String
    let assetIds: [String]
    let isVideoGroup: Bool
    let totalReclaimableBytes: Int64

    var redundantIds: [String] {
        assetIds.filter { $0 != bestAssetId }
    }
}

enum CleanupSensitivity: String, CaseIterable, Identifiable {
    case strict = "严格"
    case balanced = "标准"
    case loose = "宽松"

    var id: String { rawValue }

    var distanceThreshold: Float {
        switch self {
        case .strict: return 0.42
        case .balanced: return 0.54
        case .loose: return 0.65
        }
    }

    var hint: String {
        switch self {
        case .strict: return "只抓几乎一模一样的连拍"
        case .balanced: return "推荐，精准抓同场景重复"
        case .loose: return "放宽范围，抓同角度相似图"
        }
    }
}

enum ByteFormatter {
    static func string(from bytes: Int64) -> String {
        if bytes <= 0 { return "0 MB" }
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.2f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 0.1 {
            return String(format: "%.1f MB", mb)
        }
        let kb = Double(bytes) / 1024.0
        return String(format: "%.0f KB", kb)
    }

    static func durationString(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}

enum ChineseSearchDictionary {
    static let map: [String: [String]] = [
        "动漫": ["illustration", "cartoon", "comics", "drawing", "art", "poster", "graphic", "animation", "painting"],
        "二次元": ["illustration", "cartoon", "comics", "drawing", "art", "poster", "graphic", "animation"],
        "插画": ["illustration", "drawing", "painting", "art", "sketch", "poster"],
        "卡通": ["cartoon", "comics", "illustration", "toy"],
        "壁纸": ["illustration", "art", "sky", "landscape", "mountain", "sunset", "night", "neon", "city", "flower"],
        "人物": ["person", "portrait", "face", "people", "human", "girl", "woman", "man", "selfie"],
        "自拍": ["selfie", "portrait", "face", "person"],
        "人像": ["portrait", "face", "person"],
        "猫": ["cat", "kitten", "feline", "pet"],
        "狗": ["dog", "puppy", "canine", "pet"],
        "宠物": ["cat", "dog", "pet", "animal"],
        "风景": ["landscape", "scenery", "mountain", "nature", "valley", "forest", "lake", "river"],
        "天空": ["sky", "cloud", "blue_sky", "sunset", "sunrise"],
        "日落": ["sunset", "sunrise", "dusk", "sky"],
        "海边": ["beach", "ocean", "sea", "coast", "water"],
        "花": ["flower", "blossom", "petal", "rose", "cherry_blossom", "plant"],
        "樱花": ["blossom", "flower", "tree", "pink"],
        "夜景": ["night", "nightscape", "neon", "city", "light", "building"],
        "城市": ["city", "building", "street", "skyscraper", "urban", "architecture"],
        "建筑": ["building", "architecture", "house", "bridge", "tower"],
        "美食": ["food", "dish", "meal", "restaurant", "cuisine", "cake", "dessert"],
        "吃": ["food", "dish", "meal", "dining", "table"],
        "火锅": ["food", "soup", "pot", "meal", "table"],
        "奶茶": ["drink", "beverage", "cup", "coffee", "tea"],
        "咖啡": ["coffee", "cup", "drink", "cafe"],
        "车": ["car", "vehicle", "automobile", "wheel", "road", "motorcycle"],
        "文档": ["document", "paper", "text", "receipt", "page", "book"],
        "发票": ["receipt", "document", "paper", "text"],
        "截图": ["screenshot", "screen", "text", "interface"],
        "二维码": ["qr", "barcode", "code", "square"],
        "雪": ["snow", "winter", "ice", "mountain"],
        "树": ["tree", "forest", "wood", "leaf", "plant"],
        "游戏": ["game", "screen", "graphic", "monitor"]
    ]

    static func score(asset: ScannedAsset, query: String) -> Float {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return 0 }
        let tokens = trimmed.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        var totalScore: Float = 0

        for token in tokens {
            var tokenMatched = false

            // 1. OCR 文本直出命中（最高权重）
            if !asset.ocrText.isEmpty && asset.ocrText.lowercased().contains(token) {
                totalScore += 3.0
                tokenMatched = true
            }

            // 2. 中文关键词映射标签
            var targetLabels: [String] = [token]
            for (cnKey, enVals) in map {
                if token.contains(cnKey) || cnKey.contains(token) {
                    targetLabels.append(contentsOf: enVals)
                }
            }

            for (idx, label) in asset.topLabels.enumerated() {
                let lowerLabel = label.lowercased()
                if targetLabels.contains(where: { lowerLabel.contains($0) }) {
                    let rankWeight = Float(max(1, 8 - idx)) * 0.25
                    totalScore += 1.0 + rankWeight
                    tokenMatched = true
                    break
                }
            }

            // 3. 特殊中文语义：壁纸/横屏/竖屏/截图
            if (token.contains("竖") || token.contains("手机壁纸")) && asset.isVerticalWallpaper {
                totalScore += 1.2
                tokenMatched = true
            }
            if (token.contains("横") || token.contains("电脑壁纸")) && asset.isHorizontalWallpaper {
                totalScore += 1.2
                tokenMatched = true
            }
            if token.contains("截图") && asset.isScreenshot {
                totalScore += 1.8
                tokenMatched = true
            }

            if !tokenMatched && tokens.count > 1 {
                totalScore -= 0.4
            }
        }

        return max(0, totalScore)
    }
}
