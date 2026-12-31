import SwiftUI

struct SimilarGroupsView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var detailAsset: ScannedAsset?

    var body: some View {
        VStack(spacing: 0) {
            sensitivityHeader

            if store.similarPhotoGroups.isEmpty {
                ContentUnavailableView(
                    "暂无相似照片组",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text(store.scannedCount == 0 ? "请先回首页点击「开始 AI 整理」" : "当前灵敏度下未发现重复或连拍照片")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(store.similarPhotoGroups) { group in
                            SimilarGroupCard(group: group) { asset in
                                detailAsset = asset
                            }
                        }
                    }
                    .padding()
                    .padding(.bottom, store.selectedToDelete.isEmpty ? 20 : 90)
                }
                .background(Color(.systemGroupedBackground))
            }
        }
        .navigationTitle("相似连拍只留最佳")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("全选推荐删") {
                    store.selectAllSimilarRedundant()
                }
                .font(.subheadline.bold())
            }
        }
        .sheet(item: $detailAsset) { asset in
            AssetDetailSheet(asset: asset)
                .environmentObject(store)
        }
    }

    private var sensitivityHeader: some View {
        VStack(spacing: 6) {
            Picker("相似度", selection: $store.sensitivity) {
                ForEach(CleanupSensitivity.allCases) { level in
                    Text(level.rawValue).tag(level)
                }
            }
            .pickerStyle(.segmented)

            Text(store.sensitivity.hint)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

struct SimilarGroupCard: View {
    @EnvironmentObject private var store: ScanStore
    let group: SimilarGroup
    let onInspect: (ScannedAsset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("相似 \(group.assetIds.count) 张 · 可省 \(ByteFormatter.string(from: group.totalReclaimableBytes))")
                    .font(.subheadline.bold())
                Spacer()
                Button("本组留最佳") {
                    for id in group.redundantIds {
                        store.selectedToDelete.insert(id)
                    }
                    store.selectedToDelete.remove(group.bestAssetId)
                }
                .font(.caption.bold())
                .buttonStyle(.bordered)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(group.assetIds, id: \.self) { id in
                        let isBest = (id == group.bestAssetId)
                        let isSelectedDelete = store.selectedToDelete.contains(id)
                        let item = store.scannedMap[id]

                        ZStack(alignment: .topLeading) {
                            AssetThumbnailView(assetId: id, size: CGSize(width: 120, height: 145))
                                .frame(width: 120, height: 145)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(
                                            isSelectedDelete ? Color.red : (isBest ? Color.green : Color.clear),
                                            lineWidth: 3
                                        )
                                )
                                .onTapGesture {
                                    store.toggleDeleteSelection(id)
                                }
                                .onLongPressGesture {
                                    if let item { onInspect(item) }
                                }

                            HStack {
                                if isBest {
                                    Text("AI 留")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.green, in: Capsule())
                                }
                                Spacer()
                                Image(systemName: isSelectedDelete ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelectedDelete ? .red : .white)
                                    .shadow(radius: 2)
                            }
                            .padding(6)

                            if let item {
                                VStack {
                                    Spacer()
                                    HStack {
                                        Text(ByteFormatter.string(from: item.fileSize))
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.black.opacity(0.6), in: Capsule())
                                        Spacer()
                                        if let item {
                                            Button {
                                                onInspect(item)
                                            } label: {
                                                Image(systemName: "magnifyingglass.circle.fill")
                                                    .foregroundStyle(.white)
                                                    .shadow(radius: 2)
                                            }
                                        }
                                    }
                                    .padding(6)
                                }
                            }
                        }
                        .frame(width: 120, height: 145)
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
