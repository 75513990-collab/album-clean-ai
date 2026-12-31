import SwiftUI
import Photos
import AVKit
import AVFoundation

struct AssetThumbnailView: View {
    let assetId: String
    let size: CGSize

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color(.tertiarySystemFill))
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: assetId) {
            let map = PhotoLibraryService.shared.fetchAssetMap(for: [assetId])
            if let asset = map[assetId] {
                let scale = UIScreen.main.scale
                let target = CGSize(width: size.width * scale, height: size.height * scale)
                image = await PhotoLibraryService.shared.requestDisplayImage(for: asset, targetSize: target)
            }
        }
    }
}

struct AssetDetailSheet: View {
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss
    let asset: ScannedAsset

    @State private var fullImage: UIImage?
    @State private var player: AVPlayer?
    @State private var similarMatches: [ScannedAsset] = []
    @State private var showingSimilarGrid = false

    private var isMarkedDelete: Bool {
        store.selectedToDelete.contains(asset.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if asset.isVideo {
                        if let player {
                            VideoPlayer(player: player)
                                .frame(height: 320)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        } else {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.black.opacity(0.1))
                                .frame(height: 260)
                                .overlay(ProgressView("加载视频中..."))
                        }
                    } else if let fullImage {
                        Image(uiImage: fullImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 400)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color(.secondarySystemBackground))
                            .frame(height: 300)
                            .overlay(ProgressView())
                    }

                    HStack(spacing: 10) {
                        Button {
                            store.toggleDeleteSelection(asset.id)
                        } label: {
                            Label(
                                isMarkedDelete ? "已标待删（点此保留）" : "加入待删清单",
                                systemImage: isMarkedDelete ? "arrow.uturn.backward.circle.fill" : "trash.circle.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isMarkedDelete ? .green : .red)

                        if !asset.isVideo {
                            Button {
                                similarMatches = VisionAnalyzer.findSimilarTo(targetId: asset.id, in: store.allScannedAssets)
                                showingSimilarGrid = true
                            } label: {
                                Label("以图搜同类", systemImage: "sparkle.magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("AI 分析详情")
                            .font(.headline)
                        Text("分辨率：\(asset.pixelWidth) x \(asset.pixelHeight) · 大小：\(ByteFormatter.string(from: asset.fileSize))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "美学评分：%.2f · 清晰度：%.2f · 实用废图：%@", asset.aestheticScore, asset.blurScore, asset.isUtility ? "是" : "否"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !asset.topLabels.isEmpty {
                            Text("识别标签：\(asset.topLabels.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !asset.ocrText.isEmpty {
                            Text("识别文字：\(asset.ocrText)")
                                .font(.caption)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    if showingSimilarGrid {
                        Divider()
                        Text("全相册相似图（\(similarMatches.count) 张）")
                            .font(.headline)
                        let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                        LazyVGrid(columns: cols, spacing: 6) {
                            ForEach(similarMatches) { m in
                                let del = store.selectedToDelete.contains(m.id)
                                ZStack(alignment: .topTrailing) {
                                    AssetThumbnailView(assetId: m.id, size: CGSize(width: 110, height: 110))
                                        .aspectRatio(1, contentMode: .fill)
                                        .frame(height: 110)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .onTapGesture {
                                            store.toggleDeleteSelection(m.id)
                                        }
                                    Image(systemName: del ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(del ? .red : .white)
                                        .padding(4)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(asset.isVideo ? "视频详情" : "照片详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                let map = PhotoLibraryService.shared.fetchAssetMap(for: [asset.id])
                guard let phAsset = map[asset.id] else { return }
                if asset.isVideo {
                    if let av = await PhotoLibraryService.shared.requestAVAsset(for: phAsset) {
                        player = AVPlayer(playerItem: AVPlayerItem(asset: av))
                    }
                } else {
                    fullImage = await PhotoLibraryService.shared.requestDisplayImage(
                        for: phAsset,
                        targetSize: CGSize(width: 1200, height: 1200)
                    )
                }
            }
            .onDisappear {
                player?.pause()
            }
        }
    }
}

struct SelectedDeleteReviewSheet: View {
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss

    private var selectedItems: [ScannedAsset] {
        store.selectedToDelete
            .compactMap { store.scannedMap[$0] }
            .sorted { $0.fileSize > $1.fileSize }
    }

    private let cols = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            VStack {
                if selectedItems.isEmpty {
                    ContentUnavailableView("待删清单为空", systemImage: "tray", description: Text("还没有选中要删除的照片或视频"))
                } else {
                    ScrollView {
                        LazyVGrid(columns: cols, spacing: 6) {
                            ForEach(selectedItems) { item in
                                ZStack(alignment: .topTrailing) {
                                    AssetThumbnailView(assetId: item.id, size: CGSize(width: 120, height: 120))
                                        .aspectRatio(1, contentMode: .fill)
                                        .frame(height: 118)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .onTapGesture {
                                            store.toggleDeleteSelection(item.id)
                                        }
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                        .background(Color.white, in: Circle())
                                        .padding(4)
                                }
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .navigationTitle("复核待删 (\(selectedItems.count) 项)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("确认删除", role: .destructive) {
                        Task {
                            await store.executeDeleteSelected()
                            dismiss()
                        }
                    }
                    .disabled(selectedItems.isEmpty)
                }
            }
        }
    }
}
