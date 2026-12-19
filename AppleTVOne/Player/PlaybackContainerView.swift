import SwiftUI

struct PlaybackContainerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var auth: AuthStore

    let target: PlaybackTarget

    @State private var activeEngine: PlayerEngineType = .native
    @State private var activeMediaId: String = ""
    @State private var didAutoFallback = false
    @State private var playbackReady = false
    @State private var resolvedURL: URL?
    @State private var resolvedSessionId: String?
    @State private var resolvedBalance: Int?
    @State private var metadata: MgtvStreamMetadata?
    @State private var liveStats = LiveStreamStats()
    @State private var isLoading = true
    @State private var errorMessage: String?
    // Hidden by default like Infuse — swipe Down / press Down to open the Info drawer
    @State private var showInfoDrawer = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let url = resolvedURL {
                Group {
                    switch activeEngine {
                    case .native:
                        NativeAVPlayerView(
                            url: url,
                            title: target.title,
                            subtitle: target.subtitle,
                            headers: APIClient.cdnPlaybackHeaders,
                            onPlaybackReady: {
                                playbackReady = true
                                errorMessage = nil
                            },
                            onStatsUpdate: { stats in
                                mergeStats(stats)
                            },
                            onError: { err in
                                handlePlaybackError(err)
                            }
                        )
                    case .software:
                        SoftwareKSPlayerView(
                            url: url,
                            title: target.title,
                            headers: APIClient.cdnPlaybackHeaders,
                            onPlaybackReady: {
                                playbackReady = true
                                errorMessage = nil
                            },
                            onStatsUpdate: { stats in
                                mergeStats(stats)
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

            // Infuse-style swipe-down top info panel (hidden by default)
            if showInfoDrawer {
                VStack {
                    infoDrawer
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                }
                .padding(.horizontal, 56)
                .padding(.top, 40)
            }

            if isLoading {
                ProgressView("正在解析")
                    .controlSize(.large)
                    .tint(.white)
            }

            if let errorMessage, !isLoading {
                errorOverlay(message: errorMessage)
            }
        }
        .animation(.easeOut(duration: 0.24), value: showInfoDrawer)
        .onMoveCommand { direction in
            switch direction {
            case .down:
                showInfoDrawer = true
            case .up:
                showInfoDrawer = false
            default:
                break
            }
        }
        .onExitCommand(perform: (showInfoDrawer || activeEngine == .software || isLoading || errorMessage != nil) ? {
            if showInfoDrawer {
                showInfoDrawer = false
            } else {
                dismiss()
            }
        } : nil)
        .onAppear {
            activeEngine = auth.preferredEngine
            activeMediaId = target.id
            HistoryStore.shared.record(target: target)
            Task { await resolveAndPlay(mediaId: target.id) }
        }
        .onDisappear {
            if !playbackReady,
               let sessionId = resolvedSessionId,
               let cookie = auth.cookieHeader {
                Task {
                    await APIClient.shared.refund(sessionId: sessionId, cookieHeader: cookie)
                }
            }
        }
    }

    private var infoDrawer: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 28) {
                // Left: 16:9 episode artwork
                ZStack {
                    AppTheme.cardFallback
                    if let raw = target.artworkURL, let url = URL(string: normalizeURL(raw)) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Image(systemName: target.kind == "live" ? "dot.radiowaves.left.and.right" : "film")
                                    .font(.title2)
                                    .foregroundStyle(.white.opacity(0.3))
                            }
                        }
                    } else {
                        Image(systemName: target.kind == "live" ? "dot.radiowaves.left.and.right" : "film")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.3))
                    }
                }
                .frame(width: 240, height: 135)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )

                // Center: Title, release date, credits balance, live technical specs
                VStack(alignment: .leading, spacing: 12) {
                    Text(target.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    HStack(spacing: 18) {
                        if let subtitle = target.subtitle, !subtitle.isEmpty {
                            Label(subtitle, systemImage: "calendar")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary)
                        }

                        if let balance = resolvedBalance {
                            Label("能量剩余 \(balance)", systemImage: "bolt.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.88))
                        }
                    }

                    HStack(spacing: 10) {
                        if let resBadge = resolutionBadge {
                            SpecBadge(text: resBadge, highlighted: resBadge == "4K")
                        }
                        if let bitrateText = bitrateBadge {
                            SpecBadge(text: bitrateText)
                        }
                        if let codec = liveStats.codec {
                            SpecBadge(text: codec)
                        }
                        SpecBadge(text: activeEngine.shortLabel)
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 24)

                // Right: Capsule engine switcher + close hint
                VStack(alignment: .trailing, spacing: 14) {
                    HStack(spacing: 10) {
                        ForEach(PlayerEngineType.allCases) { engine in
                            Button {
                                errorMessage = nil
                                playbackReady = false
                                activeEngine = engine
                                auth.preferredEngine = engine
                            } label: {
                                Text(engine.shortLabel)
                                    .font(.subheadline.weight(activeEngine == engine ? .semibold : .regular))
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(activeEngine == engine ? Color.white.opacity(0.32) : Color.white.opacity(0.08))
                        }
                    }

                    Text("上滑或按返回收起")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }

            // Multi-camera selector for live events
            if target.kind == "live", let cams = target.cameras, cams.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        Text("机位")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.trailing, 4)

                        ForEach(cams) { cam in
                            let selected = (activeMediaId == cam.cameraId)
                            Button {
                                guard !selected else { return }
                                activeMediaId = cam.cameraId
                                didAutoFallback = false
                                Task { await resolveAndPlay(mediaId: cam.cameraId) }
                            } label: {
                                Text(cam.isMain ? "\(cam.cameraName)（主机位）" : cam.cameraName)
                                    .font(.subheadline.weight(selected ? .semibold : .regular))
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(selected ? Color.white.opacity(0.32) : Color.white.opacity(0.10))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(28)
        .liquidGlassSurface(cornerRadius: 28)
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

    private func mergeStats(_ incoming: LiveStreamStats) {
        if let w = incoming.width { liveStats.width = w }
        if let h = incoming.height { liveStats.height = h }
        if let b = incoming.bitrateMbps, b > 0 { liveStats.bitrateMbps = b }
        if let c = incoming.codec { liveStats.codec = c }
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

        do {
            let res = try await APIClient.shared.resolvePlayback(
                kind: target.kind,
                id: mediaId,
                title: target.title,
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
            return
        }
        showInfoDrawer = true
        errorMessage = message
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

private struct SpecBadge: View {
    let text: String
    var highlighted: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(highlighted ? Color.black : Color.white.opacity(0.9))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                highlighted ? Color.white : Color.white.opacity(0.14),
                in: Capsule()
            )
    }
}
