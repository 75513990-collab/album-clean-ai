import SwiftUI
import Photos

struct CleanDashboardView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var showSettingsSheet = false

    private var totalCount: Int {
        max(1, store.totalPhotosCount + store.totalVideosCount)
    }

    private var scanProgress: Double {
        min(1.0, Double(store.scannedCount) / Double(totalCount))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.authStatus == .denied || store.authStatus == .restricted {
                        permissionCard
                    }

                    scanOverviewCard

                    if !store.statusBanner.isEmpty {
                        Text(store.statusBanner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    categoryGrid
                }
                .padding()
                .padding(.bottom, store.selectedToDelete.isEmpty ? 20 : 90)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("相册智清")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettingsSheet) {
                SettingsSheet()
                    .environmentObject(store)
            }
        }
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("需要完整相册权限")
                .font(.headline)
            Text("请在系统设置中允许访问所有照片，才能帮你在本地分析 7000+ 张照片和视频。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var scanOverviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本地 AI 离线扫描")
                        .font(.headline)
                    Text("照片 \(store.totalPhotosCount) 张 · 视频 \(store.totalVideosCount) 个")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.freedBytesTotal > 0 {
                    Text("已释放 \(ByteFormatter.string(from: store.freedBytesTotal))")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }
            }

            ProgressView(value: scanProgress)
                .tint(.indigo)

            HStack {
                Text("已分析 \(store.scannedCount) / \(store.totalPhotosCount + store.totalVideosCount) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("可省约 \(ByteFormatter.string(from: store.estimatedReclaimableBytes))")
                    .font(.caption.bold())
                    .foregroundStyle(.indigo)
            }

            HStack(spacing: 10) {
                if store.isScanning {
                    Button {
                        store.pauseScan()
                    } label: {
                        Label("暂停扫描", systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        store.startOrResumeScan()
                    } label: {
                        Label(store.scannedCount == 0 ? "开始 AI 整理" : "继续增量扫描", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var categoryGrid: some View {
        VStack(spacing: 12) {
            NavigationLink {
                SimilarGroupsView()
            } label: {
                let totalRedundant = store.similarPhotoGroups.reduce(0) { $0 + $1.redundantIds.count }
                let totalBytes = store.similarPhotoGroups.reduce(Int64(0)) { $0 + $1.totalReclaimableBytes }
                DashboardRowCard(
                    icon: "square.stack.3d.down.right.fill",
                    color: .blue,
                    title: "相似连拍只留最佳",
                    subtitle: "\(store.similarPhotoGroups.count) 组相似 · AI 已挑好「留」和「删」",
                    badgeText: totalRedundant > 0 ? "可删 \(totalRedundant) 张 · \(ByteFormatter.string(from: totalBytes))" : "待扫描"
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                JunkReviewView()
            } label: {
                let junk = store.junkCandidates
                let bytes = junk.reduce(Int64(0)) { $0 + $1.fileSize }
                DashboardRowCard(
                    icon: "trash.slash.fill",
                    color: .orange,
                    title: "AI 判废图（糊片 / 实用废图 / 截图）",
                    subtitle: "过一眼取消误杀，剩下一键清",
                    badgeText: junk.isEmpty ? "暂无废图" : "\(junk.count) 张 · \(ByteFormatter.string(from: bytes))"
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                VideoCleanerView()
            } label: {
                let videos = store.allVideosSortedBySize
                let bytes = videos.reduce(Int64(0)) { $0 + $1.fileSize }
                DashboardRowCard(
                    icon: "video.badge.checkmark",
                    color: .purple,
                    title: "视频瘦身（重复 / 3秒误拍 / 大体积）",
                    subtitle: "按大小排序，先砍最占空间的视频",
                    badgeText: "\(videos.count) 个 · 共 \(ByteFormatter.string(from: bytes))"
                )
            }
            .buttonStyle(.plain)

            quickSelectActions
        }
    }

    private var quickSelectActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("一键预选（先勾好，点底栏「复核」再确认删）")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            HStack(spacing: 10) {
                Button {
                    store.selectAllSimilarRedundant()
                } label: {
                    Text("全选相似多余图")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }

                Button {
                    store.selectAllJunkCandidates()
                } label: {
                    Text("全选 AI 废图")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(.top, 4)
    }
}

struct DashboardRowCard: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String
    let badgeText: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(badgeText)
                    .font(.caption.bold())
                    .foregroundStyle(color)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SettingsSheet: View {
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("识别设置") {
                    Toggle("扫描所有照片中的文字 (全量 OCR)", isOn: $store.runFullOCR)
                    Text("默认仅对截图和实用图识别文字以加快 7000 张图首扫速度；开启后普通照片里的字也能搜到。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("缓存与索引") {
                    HStack {
                        Text("已缓存索引数量")
                        Spacer()
                        Text("\(store.scannedCount) 项")
                            .foregroundStyle(.secondary)
                    }
                    Button("清除本地缓存并重新全量扫描", role: .destructive) {
                        store.clearCacheAndRescan()
                        dismiss()
                    }
                }

                Section("隐私说明") {
                    Text("本 App 无任何联网分析、无广告、无内购。所有 AI 美学评分、相似聚类、文字识别全部在你的 iPhone 本地完成。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
