import SwiftUI

struct HistoryView: View {
    @ObservedObject private var history = HistoryStore.shared
    @State private var activeTarget: PlaybackTarget?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 36, alignment: .top),
        count: 4
    )

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            if history.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.white.opacity(0.28))
                    Text("暂无播放记录")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                        HStack {
                            Text("播放历史 (\(history.items.count))")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))

                            Spacer()

                            Button("清空历史", role: .destructive) {
                                history.clearAll()
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                        .padding(.horizontal, 60)
                        .padding(.top, 32)

                        LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                            ForEach(history.items) { item in
                                HistoryCardButton(item: item) {
                                    activeTarget = PlaybackTarget(
                                        id: item.targetId,
                                        kind: item.kind,
                                        title: item.title,
                                        subtitle: nil,
                                        artworkURL: item.thumbnail
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.bottom, 60)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $activeTarget) { target in
            PlaybackContainerView(target: target)
        }
    }
}

private struct HistoryCardButton: View {
    let item: PlaybackHistoryItem
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    AppTheme.cardFallback
                    if let raw = item.thumbnail, let url = URL(string: normalizeURL(raw)) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Image(systemName: item.kind == "live" ? "dot.radiowaves.left.and.right" : "film")
                                    .font(.title)
                                    .foregroundStyle(.white.opacity(0.25))
                            }
                        }
                    } else {
                        Image(systemName: item.kind == "live" ? "dot.radiowaves.left.and.right" : "film")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.25))
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            isFocused ? Color.white.opacity(0.9) : Color.white.opacity(0.08),
                            lineWidth: isFocused ? 3 : 1
                        )
                )
                .shadow(
                    color: Color.black.opacity(isFocused ? 0.6 : 0.2),
                    radius: isFocused ? 20 : 8,
                    x: 0,
                    y: isFocused ? 12 : 4
                )
                .scaleEffect(isFocused ? 1.06 : 1.0)
                .animation(.easeOut(duration: 0.16), value: isFocused)

                MarqueeTitleView(
                    text: item.title,
                    isActive: isFocused,
                    containerWidth: 360
                )
                .padding(.horizontal, 8)
                .padding(.top, 16)

                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(isFocused ? Color.white.opacity(0.78) : AppTheme.textSecondary)
                    .frame(height: 22, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
            }
        }
        .buttonStyle(CleanMediaButtonStyle())
        .focused($isFocused)
        .zIndex(isFocused ? 1 : 0)
    }

    private var subtitleText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "zh_CN")
        let rel = formatter.localizedString(for: item.watchedAt, relativeTo: Date())
        return item.kind == "live" ? "直播 · \(rel)" : rel
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}
