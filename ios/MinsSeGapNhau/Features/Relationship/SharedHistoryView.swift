import SwiftUI

struct SharedHistoryView: View {
    @EnvironmentObject private var backend: CloudflareBackend
    @State private var items: [SharedHistoryItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var realtimeSubscription: SharedRealtimeSubscription?

    private var repository: CloudflareSharedSpaceRepository? {
        guard backend.currentUserID != nil, let client = backend.client else { return nil }
        return CloudflareSharedSpaceRepository(client: client)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    if isLoading && items.isEmpty {
                        ProgressView("Đang tải lịch sử…")
                            .tint(AppTheme.burgundy)
                            .padding(.top, 50)
                    } else if items.isEmpty {
                        ContentUnavailableView(
                            "Chưa có lịch sử",
                            systemImage: "clock.arrow.circlepath",
                            description: Text(errorMessage ?? "Những lần thay đổi ngày gặp lại và ngày bắt đầu yêu sẽ xuất hiện tại đây.")
                        )
                        .padding(.top, 48)
                    } else {
                        ForEach(items) { item in
                            historyCard(item)
                        }
                    }

                    if let errorMessage, !items.isEmpty {
                        Text(errorMessage)
                            .font(AppTypography.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(18)
            }
            .background(AppTheme.ivory.ignoresSafeArea())
            .navigationTitle("Lịch sử")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadHistory() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(AppTheme.burgundy)
                    }
                    .disabled(isLoading)
                }
            }
            .task(id: backend.currentUserID) {
                await loadHistory()
                await startRealtimeUpdates()
            }
            .onDisappear {
                Task {
                    await realtimeSubscription?.cancel()
                    realtimeSubscription = nil
                }
            }
        }
    }

    private func historyCard(_ item: SharedHistoryItem) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: item.title.contains("gặp lại") ? "calendar" : "heart.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppTheme.burgundy)
                .frame(width: 42, height: 42)
                .background(AppTheme.dustyRose.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(AppTypography.secondary.weight(.semibold))
                    .foregroundStyle(AppTheme.charcoal)
                Text(item.detail)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppTheme.dustyRose)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 0.8)
        }
    }

    @MainActor
    private func loadHistory() async {
        guard let repository else {
            items = []
            errorMessage = backend.isConfigured
                ? "Đăng nhập và ghép đôi để xem lịch sử chung."
                : "Máy chủ chưa được cấu hình."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await repository.fetchHistory()
            errorMessage = nil
        } catch {
            if let sharedError = error as? SharedSpaceRepositoryError,
               case .activeCoupleRequired = sharedError {
                items = []
                await realtimeSubscription?.cancel()
                realtimeSubscription = nil
                errorMessage = "Không gian chung đã kết thúc. Lịch sử cũ không còn khả dụng."
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func startRealtimeUpdates() async {
        guard let repository, realtimeSubscription == nil else { return }
        do {
            let coupleID = try await repository.activeCoupleID()
            realtimeSubscription = try await repository.subscribeToChanges(coupleID: coupleID) {
                Task { await loadHistory() }
            }
        } catch {
            // Manual refresh remains available.
        }
    }
}
