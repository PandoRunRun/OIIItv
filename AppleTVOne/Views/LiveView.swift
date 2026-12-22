import SwiftUI

struct LiveView: View {
    @State private var events: [MgtvLiveEvent] = []
    @State private var mgtvChannels: [MgtvLiveChannel] = []
    @State private var tvChannels: [MusicTvChannelItem] = LiveDirectoryDefaults.tvChannels
    @State private var radioGroups: [RadioStationGroup] = LiveDirectoryDefaults.radioGroups
    @State private var isLoadingMgtv = true
    @State private var activeTarget: PlaybackTarget?
    @State private var activeRadioRequest: RadioPlaybackRequest?

    private let videoColumns = Array(
        repeating: GridItem(.flexible(), spacing: 36, alignment: .top),
        count: 3
    )

    private var allRadioStations: [RadioStationItem] {
        radioGroups.flatMap { $0.stations }
    }

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 52) {
                    // Header
                    HStack {
                        Text("直播与广播")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await loadAll(forceRefresh: true) }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                                .font(.callout.weight(.medium))
                                .padding(.horizontal, 6)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                    .padding(.horizontal, 60)
                    .padding(.top, 36)

                    // 1. Mango live events (only shown when active/upcoming exist)
                    if !events.isEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("正在直播与预告")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))
                                .padding(.horizontal, 60)

                            LazyVGrid(columns: videoColumns, alignment: .leading, spacing: 40) {
                                ForEach(events) { event in
                                    LiveEventCardButton(event: event) {
                                        activeTarget = PlaybackTarget(
                                            id: event.resolvedMainCameraId,
                                            kind: "live",
                                            title: event.title,
                                            subtitle: event.startTime,
                                            artworkURL: event.poster,
                                            cameras: event.cameras
                                        )
                                    }
                                }
                            }
                            .padding(.horizontal, 60)
                        }
                        .focusSection()
                    }

                    // 2. Music TV Channels (16:9 clean official covers)
                    if !tvChannels.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            Text("音乐电视频道")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))
                                .padding(.horizontal, 60)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 36) {
                                    ForEach(tvChannels) { channel in
                                        MusicTvChannelCardButton(channel: channel) {
                                            activeTarget = PlaybackTarget(
                                                id: channel.id,
                                                kind: "live",
                                                title: channel.name,
                                                subtitle: nil,
                                                artworkURL: channel.artworkUrl,
                                                showTitle: channel.name,
                                                episodeTitle: nil,
                                                directStreamURL: channel.streamUrl,
                                                tvChannels: tvChannels
                                            )
                                        }
                                    }
                                }
                                .padding(.horizontal, 60)
                                .padding(.vertical, 20)
                            }
                            .focusSection()
                        }
                    }

                    // 3. Radio Groups (1:1 square artwork cards matching Apple Music)
                    ForEach(radioGroups) { group in
                        VStack(alignment: .leading, spacing: 18) {
                            Text(group.title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))
                                .padding(.horizontal, 60)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 32) {
                                    ForEach(group.stations) { station in
                                        RadioStationCardButton(station: station) {
                                            activeRadioRequest = RadioPlaybackRequest(
                                                initialStation: station,
                                                allStations: allRadioStations
                                            )
                                        }
                                    }
                                }
                                .padding(.horizontal, 60)
                                .padding(.vertical, 20)
                            }
                            .focusSection()
                        }
                    }

                    // 4. Mango TV channels (if available)
                    if !mgtvChannels.isEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("芒果电视频道")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 60)

                            LazyVGrid(columns: videoColumns, alignment: .leading, spacing: 32) {
                                ForEach(mgtvChannels) { channel in
                                    LiveChannelCardButton(channel: channel) {
                                        activeTarget = PlaybackTarget(
                                            id: channel.id,
                                            kind: "live",
                                            title: channel.name,
                                            subtitle: nil,
                                            artworkURL: nil
                                        )
                                    }
                                }
                            }
                            .padding(.horizontal, 60)
                        }
                        .focusSection()
                    } else if isLoadingMgtv {
                        HStack(spacing: 12) {
                            ProgressView()
                                .scaleEffect(0.75)
                                .tint(.white.opacity(0.6))
                            Text("正在同步芒果直播场次…")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .padding(.horizontal, 60)
                    }
                }
                .padding(.bottom, 80)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $activeTarget) { target in
            PlaybackContainerView(target: target)
        }
        .fullScreenCover(item: $activeRadioRequest) { request in
            RadioNowPlayingView(request: request)
        }
        .task {
            await loadAll(forceRefresh: false)
        }
    }

    private func loadAll(forceRefresh: Bool) async {
        isLoadingMgtv = true
        async let directoryTask = APIClient.shared.fetchLiveDirectory()
        async let eventsTask = try? APIClient.shared.fetchLiveEvents(includeUpcoming: true, forceRefresh: forceRefresh)
        async let channelsTask = try? APIClient.shared.fetchLiveChannels()

        let dir = await directoryTask
        tvChannels = dir.tvChannels
        radioGroups = dir.radioGroups

        if let loadedEvents = await eventsTask {
            events = loadedEvents
        }
        if let loadedChannels = await channelsTask {
            mgtvChannels = loadedChannels
        }
        isLoadingMgtv = false
    }
}

private struct MusicTvChannelCardButton: View {
    let channel: MusicTvChannelItem
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                ZStack {
                    AppTheme.cardFallback
                    if let assetName = channel.localAssetName {
                        Image(assetName)
                            .resizable()
                            .scaledToFill()
                    } else if let url = URL(string: channel.artworkUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Image(systemName: "tv")
                                    .font(.title)
                                    .foregroundStyle(.white.opacity(0.28))
                            }
                        }
                    }
                }
                .frame(width: 400, height: 225)
                .clipped()
            }
            .buttonStyle(.card)
            .focused($isFocused)

            MarqueeTitleView(
                text: channel.name,
                isActive: isFocused,
                containerWidth: 384
            )
            .padding(.horizontal, 8)
            .padding(.top, 16)
        }
        .frame(width: 400, alignment: .leading)
        .zIndex(isFocused ? 1 : 0)
    }
}

private struct RadioStationCardButton: View {
    let station: RadioStationItem
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                ZStack {
                    AppTheme.cardFallback
                    if let url = URL(string: station.artworkUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.title)
                                    .foregroundStyle(.white.opacity(0.28))
                            }
                        }
                    }
                }
                .frame(width: 248, height: 248)
                .clipped()
            }
            .buttonStyle(.card)
            .focused($isFocused)

            Text(station.name)
                .font(.system(size: 22, weight: isFocused ? .semibold : .medium))
                .foregroundStyle(isFocused ? .white : .white.opacity(0.88))
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.top, 16)
        }
        .frame(width: 248, alignment: .leading)
        .zIndex(isFocused ? 1 : 0)
    }
}

private struct LiveEventCardButton: View {
    let event: MgtvLiveEvent
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                ZStack(alignment: .topLeading) {
                    AppTheme.cardFallback

                    if let raw = event.poster, let url = URL(string: normalizeURL(raw)) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.title)
                                    .foregroundStyle(.white.opacity(0.28))
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Text(event.status == "living" ? "直播中" : "预告")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(event.status == "living" ? Color.white : Color.white.opacity(0.9))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                event.status == "living" ? Color.red.opacity(0.88) : Color.black.opacity(0.55),
                                in: Capsule()
                            )

                        if let cams = event.cameras, cams.count > 1 {
                            Text("\(cams.count) 机位")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.55), in: Capsule())
                        }
                    }
                    .padding(14)
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipped()
            }
            .buttonStyle(.card)
            .focused($isFocused)

            MarqueeTitleView(
                text: event.title,
                isActive: isFocused,
                containerWidth: 460
            )
            .padding(.horizontal, 8)
            .padding(.top, 18)

            Text(subtitleText)
                .font(.caption)
                .foregroundStyle(isFocused ? Color.white.opacity(0.78) : AppTheme.textSecondary)
                .frame(height: 22, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 4)
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private var subtitleText: String {
        if let sub = event.subTitle, !sub.isEmpty { return sub }
        if let start = event.startTime, !start.isEmpty { return start }
        return " "
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

private struct LiveChannelCardButton: View {
    let channel: MgtvLiveChannel
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Text(channel.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text(channel.available ? "可播放" : "暂未开播")
                    .font(.caption)
                    .foregroundStyle(channel.available ? Color.white.opacity(0.75) : AppTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
            .padding(28)
            .liquidGlassSurface(cornerRadius: 20)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        isFocused ? Color.white.opacity(0.9) : Color.clear,
                        lineWidth: isFocused ? 3 : 0
                    )
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
            .animation(.easeOut(duration: 0.16), value: isFocused)
        }
        .buttonStyle(CleanMediaButtonStyle())
        .focused($isFocused)
        .zIndex(isFocused ? 1 : 0)
    }
}
