import SwiftUI

struct VideoCleanerView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var mode: VideoMode = .largest
    @State private var detailAsset: ScannedAsset?

    enum VideoMode: String, CaseIterable, Identifiable {
        case largest = "大体积排行"
        case similar = "相似重复"
        case short = "3秒误拍"
        case recording = "屏幕录制"
        var id: String { rawValue }
    }

    private var listItems: [ScannedAsset] {
        switch mode {
        case .largest: return store.allVideosSortedBySize
        case .similar: return []
        case .short: return store.shortVideos
        case .recording: return store.screenRecordings
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("分类", selection: $mode) {
                ForEach(VideoMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if mode == .similar {
                if store.similarVideoGroups.isEmpty {
                    ContentUnavailableView("暂无重复视频", systemImage: "video.slash", description: Text("未发现高度相似的视频"))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(store.similarVideoGroups) { group in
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
            } else if listItems.isEmpty {
                ContentUnavailableView("该分类下暂无视频", systemImage: "video", description: Text("换个分类看看"))
            } else {
                List {
                    ForEach(listItems) { item in
                        let isSelected = store.selectedToDelete.contains(item.id)
                        HStack(spacing: 12) {
                            Button {
                                store.toggleDeleteSelection(item.id)
                            } label: {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title2)
                                    .foregroundStyle(isSelected ? .red : .secondary)
                            }
                            .buttonStyle(.plain)

                            AssetThumbnailView(assetId: item.id, size: CGSize(width: 72, height: 72))
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .onTapGesture {
                                    detailAsset = item
                                }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(ByteFormatter.string(from: item.fileSize))
                                    .font(.headline)
                                Text("时长 \(ByteFormatter.durationString(item.duration)) · \(item.pixelWidth)x\(item.pixelHeight)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if item.isScreenRecording {
                                    Text("录屏文件")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.purple)
                                }
                            }

                            Spacer()

                            Button("播放") {
                                detailAsset = item
                            }
                            .font(.caption.bold())
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("视频瘦身")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if mode == .short || mode == .recording {
                    Button("全选当前") {
                        for item in listItems {
                            store.selectedToDelete.insert(item.id)
                        }
                    }
                    .font(.subheadline.bold())
                }
            }
        }
        .sheet(item: $detailAsset) { asset in
            AssetDetailSheet(asset: asset)
                .environmentObject(store)
        }
    }
}
