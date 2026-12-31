import SwiftUI

struct JunkReviewView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var filterMode: JunkFilter = .all
    @State private var detailAsset: ScannedAsset?

    enum JunkFilter: String, CaseIterable, Identifiable {
        case all = "全部废图"
        case blur = "糊片"
        case utility = "实用废图/截图"
        var id: String { rawValue }
    }

    private var displayedItems: [ScannedAsset] {
        switch filterMode {
        case .all: return store.junkCandidates
        case .blur: return store.blurCandidates
        case .utility: return store.utilityCandidates
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        VStack(spacing: 0) {
            Picker("类型", selection: $filterMode) {
                ForEach(JunkFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if displayedItems.isEmpty {
                ContentUnavailableView(
                    "暂无待清理废图",
                    systemImage: "checkmark.seal",
                    description: Text("AI 没有发现符合条件的废图")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(displayedItems) { item in
                            let isSelected = store.selectedToDelete.contains(item.id)
                            ZStack(alignment: .topTrailing) {
                                AssetThumbnailView(assetId: item.id, size: CGSize(width: 120, height: 120))
                                    .aspectRatio(1, contentMode: .fill)
                                    .frame(minHeight: 112, maxHeight: 130)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(isSelected ? Color.red : Color.clear, lineWidth: 3)
                                    )
                                    .onTapGesture {
                                        store.toggleDeleteSelection(item.id)
                                    }

                                VStack {
                                    HStack {
                                        if let reason = item.junkReasons.first {
                                            Text(reason)
                                                .font(.caption2.bold())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.65), in: Capsule())
                                        }
                                        Spacer()
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(isSelected ? .red : .white)
                                            .shadow(radius: 2)
                                    }
                                    Spacer()
                                    HStack {
                                        Text(ByteFormatter.string(from: item.fileSize))
                                            .font(.caption2)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(.black.opacity(0.55), in: Capsule())
                                        Spacer()
                                        Button {
                                            detailAsset = item
                                        } label: {
                                            Image(systemName: "arrow.up.left.and.arrow.down.right.circle.fill")
                                                .foregroundStyle(.white)
                                                .shadow(radius: 2)
                                        }
                                    }
                                }
                                .padding(5)
                            }
                        }
                    }
                    .padding(8)
                    .padding(.bottom, store.selectedToDelete.isEmpty ? 20 : 90)
                }
            }
        }
        .navigationTitle("AI 判废图")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("全选当前") {
                    for item in displayedItems {
                        store.selectedToDelete.insert(item.id)
                    }
                }
                .font(.subheadline.bold())
            }
        }
        .sheet(item: $detailAsset) { asset in
            AssetDetailSheet(asset: asset)
                .environmentObject(store)
        }
    }
}
