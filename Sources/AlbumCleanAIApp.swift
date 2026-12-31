import SwiftUI

@main
struct AlbumCleanAIApp: App {
    @StateObject private var store = ScanStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
                .task {
                    await store.prepareAuthorizationAndCounts()
                }
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var store: ScanStore
    @State private var selectedTab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                CleanDashboardView()
                    .tabItem {
                        Label("AI 清理", systemImage: "sparkles.rectangle.stack")
                    }
                    .tag(0)

                SearchWallpaperView()
                    .tabItem {
                        Label("搜图与壁纸", systemImage: "magnifyingglass.circle")
                    }
                    .tag(1)
            }

            if !store.selectedToDelete.isEmpty {
                DeleteActionBar()
                    .padding(.bottom, 54)
                    .padding(.horizontal, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

struct DeleteActionBar: View {
    @EnvironmentObject private var store: ScanStore
    @State private var showReviewSheet = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                showReviewSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选待删 \(store.selectedToDelete.count) 项")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                    Text("预计释放 \(ByteFormatter.string(from: store.selectedDeleteBytes)) · 点此复核")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }

            Spacer()

            Button("清空") {
                store.clearDeleteSelection()
            }
            .font(.caption.bold())
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.white.opacity(0.18), in: Capsule())

            Button {
                Task { await store.executeDeleteSelected() }
            } label: {
                Text("确认删除")
                    .font(.subheadline.bold())
                    .foregroundStyle(.red)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.white, in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.red.gradient)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
        )
        .sheet(isPresented: $showReviewSheet) {
            SelectedDeleteReviewSheet()
                .environmentObject(store)
        }
    }
}
