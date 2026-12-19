import SwiftUI

struct ShowDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let collectionId: String
    let initialTitle: String
    let initialPoster: String?

    @State private var info: MgtvShowInfo?
    @State private var artwork: MgtvArtwork?
    @State private var episodes: [MgtvEpisodeItem] = []
    @State private var onlyMain = true
    @State private var newestFirst = true
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var activeTarget: PlaybackTarget?
    @FocusState private var focusedEpisodeId: String?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 36, alignment: .top),
        count: 4
    )

    private static let varietyClipsKeywords = [
        "超前营业", "超前聚会", "超前彩蛋", "plus版", "plus",
        "加更", "后花园", "特别企划", "花絮",
        "预告", "宣传片", "特辑", "直拍", "纯享", "精编", "慢直播",
    ]

    private var chronologicalEpisodes: [MgtvEpisodeItem] {
        var filtered = episodes
        if onlyMain {
            let hasQi = episodes.contains { $0.title.contains("期") }
            filtered = episodes.filter { ep in
                guard ep.isIntact == "1" else { return false }
                let cleaned = ep.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = cleaned.lowercased()
                if Self.varietyClipsKeywords.contains(where: { lower.contains($0) }) {
                    return false
                }
                if hasQi {
                    return cleaned.range(of: "^(第\\d+[期集]|先导|正片)", options: .regularExpression) != nil
                }
                return true
            }
            if filtered.isEmpty {
                filtered = episodes
            }
        }
        return filtered
    }

    private var displayedEpisodes: [MgtvEpisodeItem] {
        let base = chronologicalEpisodes
        return newestFirst ? Array(base.reversed()) : base
    }

    private func makePlaybackTarget(for ep: MgtvEpisodeItem) -> PlaybackTarget {
        let seriesName = info?.title ?? initialTitle
        let epDisplay = displayEpisodeTitle(ep.title)
        let showStory: String? = {
            if let s = info?.story?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s
            }
            if let d = info?.description.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
                return d
            }
            return nil
        }()
        return PlaybackTarget(
            id: ep.videoId,
            kind: "vod",
            title: "\(seriesName)  \(epDisplay)",
            subtitle: ep.releaseDate,
            artworkURL: ep.thumbnail,
            showTitle: seriesName,
            episodeTitle: epDisplay,
            showDescription: showStory,
            durationText: ep.duration,
            playlist: chronologicalEpisodes
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvas.ignoresSafeArea()

            if let backdrop = artwork?.backdrop ?? initialPoster,
               let url = URL(string: normalizeURL(backdrop)) {
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: .infinity, maxHeight: 560)
                .clipped()
                .opacity(0.30)
                .overlay(
                    LinearGradient(
                        colors: [.clear, AppTheme.canvas.opacity(0.85), AppTheme.canvas],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .ignoresSafeArea()
            }

            if isLoading {
                VStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Spacer()
                }
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Spacer()
                    Text(errorMessage)
                        .foregroundStyle(AppTheme.textSecondary)
                    Button("重试") {
                        Task { await loadEpisodes() }
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 36) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(info?.title ?? initialTitle)
                                .font(.largeTitle.weight(.semibold))
                                .foregroundStyle(.white)

                            if let desc = info?.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.body)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(3)
                                    .frame(maxWidth: 920, alignment: .leading)
                            }

                            if let first = displayedEpisodes.first {
                                HStack(spacing: 18) {
                                    Button {
                                        activeTarget = makePlaybackTarget(for: first)
                                    } label: {
                                        Label("播放最新", systemImage: "play.fill")
                                            .font(.headline)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.capsule)
                                    .tint(.white)
                                    .foregroundStyle(.black)
                                }
                                .padding(.top, 8)
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.top, 70)

                        VStack(alignment: .leading, spacing: 20) {
                            HStack(spacing: 16) {
                                Text("\(onlyMain ? "正片" : "全部") (\(displayedEpisodes.count))")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)

                                Spacer()

                                Button(onlyMain ? "看全部" : "只看正片") {
                                    onlyMain.toggle()
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)

                                Button(newestFirst ? "最新优先" : "最早优先") {
                                    newestFirst.toggle()
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                            }
                            .padding(.horizontal, 60)

                            LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                                ForEach(displayedEpisodes) { ep in
                                    EpisodeCardButton(
                                        episode: ep,
                                        displayTitle: displayEpisodeTitle(ep.title)
                                    ) {
                                        activeTarget = makePlaybackTarget(for: ep)
                                    }
                                    .focused($focusedEpisodeId, equals: ep.videoId)
                                }
                            }
                            .padding(.horizontal, 60)
                            .padding(.vertical, 12)
                        }
                    }
                    .padding(.bottom, 80)
                }
            }
        }
        .fullScreenCover(item: $activeTarget) { target in
            PlaybackContainerView(target: target)
        }
        .onExitCommand {
            if activeTarget != nil {
                activeTarget = nil
            } else {
                dismiss()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && activeTarget == nil && focusedEpisodeId == nil {
                focusedEpisodeId = displayedEpisodes.first?.videoId
            }
        }
        .task {
            await loadEpisodes()
        }
    }

    private func displayEpisodeTitle(_ epTitle: stringFallback) -> String {
        let baseTitle = info?.title ?? initialTitle
        if epTitle == "正片" { return baseTitle }
        if epTitle.hasPrefix("正片") { return "\(baseTitle) \(epTitle.dropFirst(2))" }
        return epTitle
    }

    private func loadEpisodes() async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await APIClient.shared.fetchEpisodes(collectionId: collectionId, page: 1)
            info = res.info
            artwork = res.artwork
            episodes = res.items
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

private typealias stringFallback = String

private struct EpisodeCardButton: View {
    let episode: MgtvEpisodeItem
    let displayTitle: String
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    AppTheme.cardFallback
                    if let url = URL(string: normalizeURL(episode.thumbnail)) {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            Color.white.opacity(0.04)
                        }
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
                    text: displayTitle,
                    isActive: isFocused,
                    containerWidth: 360
                )
                .padding(.horizontal, 8)
                .padding(.top, 16)

                Text((episode.releaseDate?.isEmpty == false ? episode.releaseDate! : " "))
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

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}
