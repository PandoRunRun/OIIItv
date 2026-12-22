import SwiftUI

struct PlaybackContainerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var auth: AuthStore

    let target: PlaybackTarget

    @StateObject private var panelState = PlayerPanelState()

    @State private var activeEngine: PlayerEngineType = .native
    @State private var activeMediaId: String = ""
    @State private var activeShowTitle: String = ""
    @State private var activeEpisodeTitle: String = ""
    @State private var activeSubtitle: String?
    @State private var activeArtworkURL: String?
    @State private var activeDurationText: String?

    @State private var didAutoFallback = false
    @State private var playbackReady = false
    @State private var isPlayerBuffering = false
    @State private var resolvedURL: URL?
    @State private var resolvedSessionId: String?
    @State private var resolvedBalance: Int?
    @State private var metadata: MgtvStreamMetadata?
    @State private var liveStats = LiveStreamStats()
    @State private var isLoading = true
    @State private var errorMessage: String?

    // Software mode swipe-down drawer (native mode uses AVPlayerViewController.customInfoViewControllers)
    @State private var showSoftwareDrawer = false
    @State private var softwareDrawerTab: SoftwareDrawerTab = .episodes

    // Netflix / Disney+-style Next Episode countdown state
    @State private var nextCountdownSeconds: Int?
    @State private var nextCountdownProgress: Double = 0
    @State private var nextCountdownDismissed = false
    @State private var countdownTimer: Timer?

    private enum SoftwareDrawerTab: String, CaseIterable {
        case episodes = "分集"
        case info = "详情"
    }

    private var playlist: [MgtvEpisodeItem] {
        target.playlist ?? []
    }

    private var nextEpisode: MgtvEpisodeItem? {
        guard target.kind == "vod", !playlist.isEmpty else { return nil }
        guard let idx = playlist.firstIndex(where: { $0.videoId == activeMediaId }),
              idx + 1 < playlist.count else {
            return nil
        }
        return playlist[idx + 1]
    }

    private var isCountdownVisible: Bool {
        nextCountdownSeconds != nil && nextEpisode != nil && !isLoading && errorMessage == nil
    }

    private var isDirectStream: Bool {
        target.directStreamURL != nil
    }

    private var streamHeaders: [String: String] {
        // Only Mango CDN streams require AptvPlayer UA; direct HLS music TV streams use default headers.
        isDirectStream ? [:] : APIClient.cdnPlaybackHeaders
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let url = resolvedURL {
                Group {
                    switch activeEngine {
                    case .native:
                        NativeAVPlayerView(
                            url: url,
                            showTitle: activeShowTitle,
                            episodeTitle: activeEpisodeTitle.isEmpty ? nil : activeEpisodeTitle,
                            headers: streamHeaders,
                            panelState: panelState,
                            onSelectEpisode: { ep in
                                switchToEpisode(ep)
                            },
                            onSelectCamera: { cam in
                                switchToCamera(cam)
                            },
                            onSelectTvChannel: { ch in
                                switchToTvChannel(ch)
                            },
                            onPlaybackReady: {
                                playbackReady = true
                                isPlayerBuffering = false
                                errorMessage = nil
                            },
                            onStatsUpdate: { stats in
                                mergeStats(stats)
                            },
                            onTimeUpdate: { current, duration in
                                handleTimeUpdate(current: current, duration: duration)
                            },
                            onError: { err in
                                handlePlaybackError(err)
                            }
                        )
                    case .software:
                        SoftwareKSPlayerView(
                            url: url,
                            title: activeShowTitle,
                            headers: streamHeaders,
                            onPlaybackReady: {
                                playbackReady = true
                                isPlayerBuffering = false
                                errorMessage = nil
                            },
                            onBufferingChange: { buffering in
                                isPlayerBuffering = buffering
                            },
                            onStatsUpdate: { stats in
                                mergeStats(stats)
                            },
                            onTimeUpdate: { current, duration in
                                handleTimeUpdate(current: current, duration: duration)
                            },
                            onError: { err in
                                handlePlaybackError(err)
                            }
                        )
                    }
                }
                .id("\(url.absoluteString)-\(activeEngine.rawValue)")
                .ignoresSafeArea()
            }

            // Software decode mode swipe-down tabbed panel (hidden by default)
            if activeEngine == .software && showSoftwareDrawer {
                VStack {
                    softwareInfoDrawer
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                }
                .padding(.horizontal, 56)
                .padding(.top, 36)
            }

            // Netflix / Disney+-style bottom-right Next Episode countdown fill button
            if isCountdownVisible, let next = nextEpisode, let remaining = nextCountdownSeconds {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        NextEpisodeCountdownButton(
                            nextEpisodeTitle: next.title,
                            secondsLeft: remaining,
                            progress: nextCountdownProgress,
                            onPlayNow: {
                                switchToEpisode(next)
                            }
                        )
                    }
                    .padding(.trailing, 72)
                    .padding(.bottom, 64)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if isLoading {
                ProgressView("正在解析")
                    .controlSize(.large)
                    .tint(.white)
            } else if (!playbackReady || isPlayerBuffering), errorMessage == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            if let errorMessage, !isLoading {
                errorOverlay(message: errorMessage)
            }
        }
        .animation(.easeOut(duration: 0.24), value: showSoftwareDrawer)
        .animation(.easeOut(duration: 0.24), value: isCountdownVisible)
        .modifier(SoftwareMoveCommandModifier(enabled: activeEngine == .software) { direction in
            switch direction {
            case .down:
                showSoftwareDrawer = true
            case .up:
                showSoftwareDrawer = false
            default:
                break
            }
        })
        .onExitCommand(perform: shouldInterceptExit ? {
            if isCountdownVisible {
                cancelNextCountdown(dismissedByUser: true)
            } else if activeEngine == .software && showSoftwareDrawer {
                showSoftwareDrawer = false
            } else {
                dismiss()
            }
        } : nil)
        .onAppear {
            // Route all live video streams (Music TV + Mango HLG live) through KSPlayer
            // for disguised .jpeg HLS segment support, HLG compatibility, and D-pad Down drawer control.
            activeEngine = (target.kind == "live") ? .software : auth.preferredEngine
            activeMediaId = target.id
            activeShowTitle = target.showTitle ?? target.title
            activeEpisodeTitle = target.episodeTitle ?? (target.subtitle ?? "")
            activeSubtitle = target.subtitle
            activeArtworkURL = target.artworkURL
            activeDurationText = target.durationText
            softwareDrawerTab = (target.kind == "live" && ((target.cameras?.count ?? 0) > 1 || (target.tvChannels?.count ?? 0) > 1)) || !playlist.isEmpty ? .episodes : .info
            syncPanelState()
            HistoryStore.shared.record(target: target)
            if let direct = target.directStreamURL, let directURL = URL(string: direct) {
                resolvedSessionId = nil
                resolvedBalance = nil
                resolvedURL = directURL
                playbackReady = false
                isPlayerBuffering = true
                isLoading = false
                errorMessage = nil
                syncPanelState()
            } else {
                Task { await resolveAndPlay(mediaId: target.id) }
            }
        }
        .onDisappear {
            stopCountdownTimer()
            if !playbackReady,
               let sessionId = resolvedSessionId,
               let cookie = auth.cookieHeader {
                Task {
                    await APIClient.shared.refund(sessionId: sessionId, cookieHeader: cookie)
                }
            }
        }
    }

    private var shouldInterceptExit: Bool {
        isCountdownVisible || (activeEngine == .software && showSoftwareDrawer) || activeEngine == .software || isLoading || errorMessage != nil
    }

    private var softwareInfoDrawer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                if target.kind == "live", (target.tvChannels?.count ?? 0) > 1 {
                    drawerTabButton(title: "频道", tab: .episodes)
                } else if target.kind == "live", (target.cameras?.count ?? 0) > 1 {
                    drawerTabButton(title: "机位", tab: .episodes)
                } else if !playlist.isEmpty {
                    drawerTabButton(title: "分集", tab: .episodes)
                }
                drawerTabButton(title: "详情", tab: .info)

                Spacer()

                Text("上滑或按返回收起")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.45))
            }

            if softwareDrawerTab == .episodes {
                if target.kind == "live", (target.tvChannels?.count ?? 0) > 1 {
                    PlayerTvChannelsTabView(state: panelState) { ch in
                        showSoftwareDrawer = false
                        switchToTvChannel(ch)
                    }
                } else if target.kind == "live", (target.cameras?.count ?? 0) > 1 {
                    PlayerCamerasTabView(state: panelState) { cam in
                        switchToCamera(cam)
                    }
                } else if !playlist.isEmpty {
                    PlayerEpisodesTabView(state: panelState) { ep in
                        showSoftwareDrawer = false
                        switchToEpisode(ep)
                    }
                } else {
                    PlayerInfoTabView(state: panelState)
                }
            } else {
                PlayerInfoTabView(state: panelState)
            }
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 12)
        .liquidGlassSurface(cornerRadius: 28)
    }

    private func drawerTabButton(title: String, tab: SoftwareDrawerTab) -> some View {
        let selected = (softwareDrawerTab == tab)
        return Button {
            softwareDrawerTab = tab
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 12)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(selected ? Color.white.opacity(0.32) : Color.white.opacity(0.10))
    }

    private func errorOverlay(message: String) -> some View {
        VStack(spacing: 18) {
            Text(message)
                .font(.title3)
                .foregroundStyle(.white)
            HStack(spacing: 16) {
                if activeEngine == .native, resolvedURL != nil {
                    Button("切换软解重试") {
                        errorMessage = nil
                        activeEngine = .software
                        syncPanelState()
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                }
                Button("重新解析") {
                    Task { await resolveAndPlay(mediaId: activeMediaId.isEmpty ? target.id : activeMediaId) }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                Button("返回") {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(32)
        .liquidGlassSurface(cornerRadius: 28)
    }

    private var resolutionBadge: String? {
        let w = liveStats.width ?? metadata?.width
        let h = liveStats.height ?? metadata?.height
        guard let w, let h, w > 0, h > 0 else { return nil }
        if w >= 3800 || h >= 2100 { return "4K" }
        if w >= 1900 || h >= 1060 { return "1080P" }
        if w >= 1260 || h >= 700 { return "720P" }
        return "\(w)×\(h)"
    }

    private var bitrateBadge: String? {
        if let mbps = liveStats.bitrateMbps, mbps > 0 {
            return String(format: "%.1f Mbps", mbps)
        }
        if let mbps = metadata?.bitrate, mbps > 0 {
            return String(format: "%.1f Mbps", mbps)
        }
        return nil
    }

    private func syncPanelState() {
        panelState.isLive = (target.kind == "live")
        panelState.showTitle = activeShowTitle
        panelState.episodeTitle = activeEpisodeTitle
        panelState.releaseDate = activeSubtitle
        panelState.durationText = activeDurationText
        panelState.showDescription = target.showDescription
        panelState.artworkURL = activeArtworkURL
        panelState.currentMediaId = activeMediaId
        panelState.episodes = playlist
        panelState.cameras = target.cameras ?? []
        panelState.tvChannels = target.tvChannels ?? []
        panelState.balance = resolvedBalance
        panelState.resolutionBadge = resolutionBadge
        panelState.bitrateBadge = bitrateBadge
        panelState.codec = liveStats.codec
        panelState.engineLabel = activeEngine.shortLabel
    }

    private func mergeStats(_ incoming: LiveStreamStats) {
        if let w = incoming.width { liveStats.width = w }
        if let h = incoming.height { liveStats.height = h }
        if let b = incoming.bitrateMbps, b > 0 { liveStats.bitrateMbps = b }
        if let c = incoming.codec { liveStats.codec = c }
        syncPanelState()
    }

    private func switchToEpisode(_ ep: MgtvEpisodeItem) {
        guard ep.videoId != activeMediaId else { return }
        stopCountdownTimer()
        nextCountdownSeconds = nil
        nextCountdownProgress = 0
        nextCountdownDismissed = false

        activeMediaId = ep.videoId
        activeEpisodeTitle = ep.title
        activeSubtitle = ep.releaseDate
        activeArtworkURL = ep.thumbnail
        activeDurationText = ep.duration
        didAutoFallback = false
        syncPanelState()

        let updatedTarget = PlaybackTarget(
            id: ep.videoId,
            kind: "vod",
            title: "\(activeShowTitle)  \(ep.title)",
            subtitle: ep.releaseDate,
            artworkURL: ep.thumbnail,
            showTitle: activeShowTitle,
            episodeTitle: ep.title,
            showDescription: target.showDescription,
            durationText: ep.duration,
            playlist: playlist
        )
        HistoryStore.shared.record(target: updatedTarget)
        Task { await resolveAndPlay(mediaId: ep.videoId) }
    }

    private func switchToCamera(_ cam: MgtvCameraInfo) {
        guard cam.cameraId != activeMediaId else { return }
        activeMediaId = cam.cameraId
        didAutoFallback = false
        syncPanelState()
        Task { await resolveAndPlay(mediaId: cam.cameraId) }
    }

    private func switchToTvChannel(_ ch: MusicTvChannelItem) {
        guard ch.id != activeMediaId, let url = URL(string: ch.streamUrl) else { return }
        activeMediaId = ch.id
        activeShowTitle = ch.name
        activeEpisodeTitle = ""
        activeSubtitle = nil
        activeArtworkURL = ch.artworkUrl
        didAutoFallback = false
        playbackReady = false
        isPlayerBuffering = true
        errorMessage = nil
        liveStats = LiveStreamStats()
        resolvedURL = url
        isLoading = false
        syncPanelState()
    }

    private func handleTimeUpdate(current: Double, duration: Double) {
        guard playbackReady, !isLoading, errorMessage == nil else { return }
        guard let next = nextEpisode, !nextCountdownDismissed else { return }

        // Duration-aware ending window
        let triggerWindow: Double?
        if duration >= 1200 {
            triggerWindow = 90
        } else if duration >= 300 {
            triggerWindow = 30
        } else {
            triggerWindow = nil
        }

        guard let window = triggerWindow else { return }
        let remaining = duration - current
        if remaining <= window && remaining >= 0 && nextCountdownSeconds == nil {
            startNextCountdown(targetEpisode: next)
        }
    }

    private func startNextCountdown(targetEpisode: MgtvEpisodeItem) {
        stopCountdownTimer()
        let total = 10
        nextCountdownSeconds = total
        nextCountdownProgress = 0
        withAnimation(.linear(duration: Double(total))) {
            nextCountdownProgress = 1.0
        }

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            Task { @MainActor in
                guard let current = self.nextCountdownSeconds else {
                    timer.invalidate()
                    return
                }
                if current <= 1 {
                    timer.invalidate()
                    self.countdownTimer = nil
                    self.switchToEpisode(targetEpisode)
                } else {
                    self.nextCountdownSeconds = current - 1
                }
            }
        }
    }

    private func cancelNextCountdown(dismissedByUser: Bool) {
        stopCountdownTimer()
        nextCountdownSeconds = nil
        nextCountdownProgress = 0
        if dismissedByUser {
            nextCountdownDismissed = true
        }
    }

    private func stopCountdownTimer() {
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    private func resolveAndPlay(mediaId: String) async {
        guard let cookie = auth.cookieHeader else {
            auth.signOut()
            dismiss()
            return
        }

        isLoading = true
        errorMessage = nil
        playbackReady = false
        liveStats = LiveStreamStats()
        syncPanelState()

        let requestTitle = activeEpisodeTitle.isEmpty
            ? activeShowTitle
            : "\(activeShowTitle)  \(activeEpisodeTitle)"

        do {
            let res = try await APIClient.shared.resolvePlayback(
                kind: target.kind,
                id: mediaId,
                title: requestTitle,
                cookieHeader: cookie
            )
            guard let url = URL(string: res.playbackUrl) else {
                errorMessage = "返回的播放地址无效"
                isLoading = false
                return
            }
            resolvedSessionId = res.sessionId
            resolvedBalance = res.balance
            metadata = res.metadata
            resolvedURL = url
            isLoading = false
            syncPanelState()
        } catch APIError.unauthorized {
            isLoading = false
            auth.signOut()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func handlePlaybackError(_ message: String) {
        if activeEngine == .native && !didAutoFallback {
            didAutoFallback = true
            activeEngine = .software
            errorMessage = nil
            syncPanelState()
            return
        }
        if activeEngine == .software {
            showSoftwareDrawer = true
        }
        errorMessage = message
    }
}

private struct SoftwareMoveCommandModifier: ViewModifier {
    let enabled: Bool
    let action: (MoveCommandDirection) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onMoveCommand(perform: action)
        } else {
            content
        }
    }
}

private struct NextEpisodeCountdownButton: View {
    let nextEpisodeTitle: String
    let secondsLeft: Int
    let progress: Double
    let onPlayNow: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Text(nextEpisodeTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.82))
                .lineLimit(1)
                .frame(maxWidth: 420, alignment: .trailing)

            Button(action: onPlayNow) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))

                    GeometryReader { geo in
                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(0, geo.size.width * progress))
                    }
                    .clipShape(Capsule())

                    HStack(spacing: 10) {
                        Image(systemName: "forward.end.fill")
                            .font(.subheadline.weight(.semibold))
                        Text("下一集 · \(secondsLeft)s")
                            .font(.headline.monospacedDigit())
                    }
                    .foregroundStyle(progress > 0.48 ? Color.black : Color.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                }
                .fixedSize()
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(isFocused ? 0.95 : 0.28), lineWidth: isFocused ? 2.5 : 1)
                )
                .scaleEffect(isFocused ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.16), value: isFocused)
            }
            .buttonStyle(CleanMediaButtonStyle())
            .focused($isFocused)
        }
    }
}
