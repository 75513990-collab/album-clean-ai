import SwiftUI

struct SearchWallpaperView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var queryText: String = ""
    @State private var activePreset: PresetFilter = .all
    @State private var detailAsset: ScannedAsset?

    @State private var isAlbumPickMode: Bool = false
    @State private var pickedForAlbum: Set<String> = []
    @State private var showAlbumAlert: Bool = false
    @State private var albumNameInput: String = "动漫壁纸"
    @State private var albumToast: String = ""

    enum PresetFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case anime = "动漫 / 二次元"
        case verticalWP = "竖屏壁纸"
        case horizontalWP = "横屏壁纸"
        case textScreenshot = "含字截图"
        var id: String { rawValue }
    }

    private var filteredAssets: [ScannedAsset] {
        let base: [ScannedAsset]
        switch activePreset {
        case .all:
            base = store.allScannedAssets.filter { !$0.isVideo }
        case .anime:
            base = store.allScannedAssets.filter { $0.isAnimeLike }
        case .verticalWP:
            base = store.allScannedAssets.filter { $0.isVerticalWallpaper }
        case .horizontalWP:
            base = store.allScannedAssets.filter { $0.isHorizontalWallpaper }
        case .textScreenshot:
            base = store.allScannedAssets.filter { !$0.isVideo && !$0.ocrText.isEmpty }
        }

        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return base.sorted { $0.creationTimestamp > $1.creationTimestamp }
        }

        return base
            .compactMap { item -> (ScannedAsset, Float)? in
                let s = ChineseSearchDictionary.score(asset: item, query: trimmed)
                return s > 0 ? (item, s) : nil
            }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜中文语义或截图文字，如：动漫、猫、夜景...", text: $queryText)
                        .textInputAutocapitalization(.never)
                    if !queryText.isEmpty {
                        Button {
                            queryText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PresetFilter.allCases) { preset in
                            Button {
                                activePreset = preset
                            } label: {
                                Text(preset.rawValue)
                                    .font(.caption.bold())
                                    .foregroundStyle(activePreset == preset ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        activePreset == preset ? Color.indigo : Color(.secondarySystemBackground),
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                    .padding(.horizontal)
                }

                if !albumToast.isEmpty {
                    Text(albumToast)
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }

                if isAlbumPickMode {
                    HStack {
                        Text("已选 \(pickedForAlbum.count) 张")
                            .font(.subheadline.bold())
                        Spacer()
                        Button("全选当前") {
                            for item in filteredAssets.prefix(300) {
                                pickedForAlbum.insert(item.id)
                            }
                        }
                        .font(.caption.bold())
                        Button("存入相簿") {
                            showAlbumAlert = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(pickedForAlbum.isEmpty)
                    }
                    .padding(.horizontal)
                }

                if store.scannedCount == 0 {
                    ContentUnavailableView(
                        "相册尚未扫描",
                        systemImage: "sparkles",
                        description: Text("请先到「AI 清理」页点击开始扫描，本地建好索引即可秒搜")
                    )
                } else if filteredAssets.isEmpty {
                    ContentUnavailableView(
                        "没找到匹配图片",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("试试换个关键词，或点开某张动漫图用「以图搜图」")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(filteredAssets) { item in
                                let picked = pickedForAlbum.contains(item.id)
                                ZStack(alignment: .topTrailing) {
                                    AssetThumbnailView(assetId: item.id, size: CGSize(width: 120, height: 140))
                                        .aspectRatio(1, contentMode: .fill)
                                        .frame(minHeight: 112, maxHeight: 130)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .stroke(picked ? Color.indigo : Color.clear, lineWidth: 3)
                                        )
                                        .onTapGesture {
                                            if isAlbumPickMode {
                                                if picked { pickedForAlbum.remove(item.id) }
                                                else { pickedForAlbum.insert(item.id) }
                                            } else {
                                                detailAsset = item
                                            }
                                        }

                                    if isAlbumPickMode {
                                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(picked ? .indigo : .white)
                                            .shadow(radius: 2)
                                            .padding(6)
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .padding(.bottom, store.selectedToDelete.isEmpty ? 20 : 90)
                    }
                }
            }
            .navigationTitle("搜图与壁纸")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isAlbumPickMode ? "退出归类" : "批量归相簿") {
                        isAlbumPickMode.toggle()
                        if !isAlbumPickMode { pickedForAlbum.removeAll() }
                    }
                }
            }
            .alert("批量存入苹果相簿", isPresented: $showAlbumAlert) {
                TextField("相簿名称", text: $albumNameInput)
                Button("存入") {
                    let ids = Array(pickedForAlbum)
                    let target = albumNameInput
                    Task {
                        do {
                            try await PhotoLibraryService.shared.addAssets(ids: ids, toAlbumNamed: target)
                            albumToast = "已将 \(ids.count) 张存入「\(target)」相簿"
                            pickedForAlbum.removeAll()
                            isAlbumPickMode = false
                        } catch {
                            albumToast = "存入失败：\(error.localizedDescription)"
                        }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将选中的 \(pickedForAlbum.count) 张图片添加到系统相册的指定相簿中（不存在会自动创建）。")
            }
            .sheet(item: $detailAsset) { asset in
                AssetDetailSheet(asset: asset)
                    .environmentObject(store)
            }
        }
    }
}
