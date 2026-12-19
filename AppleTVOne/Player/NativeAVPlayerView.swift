import SwiftUI
import AVKit
import AVFoundation

struct LiveStreamStats: Equatable {
    var width: Int?
    var height: Int?
    var bitrateMbps: Double?
    var codec: String?
}

@MainActor
final class PlayerPanelState: ObservableObject {
    @Published var isLive: Bool = false
    @Published var showTitle: String = ""
    @Published var episodeTitle: String = ""
    @Published var releaseDate: String?
    @Published var durationText: String?
    @Published var showDescription: String?
    @Published var artworkURL: String?
    @Published var currentMediaId: String = ""
    @Published var episodes: [MgtvEpisodeItem] = []
    @Published var cameras: [MgtvCameraInfo] = []
    @Published var balance: Int?
    @Published var resolutionBadge: String?
    @Published var bitrateBadge: String?
    @Published var codec: String?
    @Published var engineLabel: String = "原生"
}

struct NativeAVPlayerView: UIViewControllerRepresentable {
    let url: URL
    let showTitle: String
    let episodeTitle: String?
    let headers: [String: String]
    let panelState: PlayerPanelState
    let onSelectEpisode: (MgtvEpisodeItem) -> Void
    let onSelectCamera: (MgtvCameraInfo) -> Void
    let onPlaybackReady: () -> Void
    let onStatsUpdate: (LiveStreamStats) -> Void
    let onTimeUpdate: (Double, Double) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPlaybackReady: onPlaybackReady,
            onStatsUpdate: onStatsUpdate,
            onTimeUpdate: onTimeUpdate,
            onError: onError
        )
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = false

        let asset = AVURLAsset(
            url: url,
            options: [
                "AVURLAssetHTTPHeaderFieldsKey": headers,
            ]
        )
        let item = AVPlayerItem(asset: asset)

        // Apple tvOS HIG: Series name above scrubber, episode title below scrubber
        var meta: [AVMetadataItem] = []
        let titleItem = AVMutableMetadataItem()
        titleItem.identifier = .commonIdentifierTitle
        titleItem.value = Self.truncated(showTitle, maxLength: 36) as NSString
        titleItem.extendedLanguageTag = "und"
        meta.append(titleItem)

        if let episodeTitle, !episodeTitle.isEmpty {
            let subItem = AVMutableMetadataItem()
            subItem.identifier = .commonIdentifierDescription
            subItem.value = Self.truncated(episodeTitle, maxLength: 56) as NSString
            subItem.extendedLanguageTag = "und"
            meta.append(subItem)
        }
        item.externalMetadata = meta

        let player = AVPlayer(playerItem: item)
        controller.player = player

        // Build native swipe-down info tabs (tvOS Info Bar)
        var infoControllers: [UIViewController] = []

        if panelState.isLive, panelState.cameras.count > 1 {
            let camerasVC = UIHostingController(
                rootView: PlayerCamerasTabView(state: panelState, onSelect: onSelectCamera)
            )
            camerasVC.title = "机位"
            camerasVC.preferredContentSize = CGSize(width: 1920, height: 220)
            camerasVC.view.backgroundColor = .clear
            infoControllers.append(camerasVC)
        } else if !panelState.episodes.isEmpty {
            let episodesVC = UIHostingController(
                rootView: PlayerEpisodesTabView(state: panelState, onSelect: onSelectEpisode)
            )
            episodesVC.title = "分集"
            episodesVC.preferredContentSize = CGSize(width: 1920, height: 340)
            episodesVC.view.backgroundColor = .clear
            infoControllers.append(episodesVC)
        }

        let infoVC = UIHostingController(
            rootView: PlayerInfoTabView(state: panelState)
        )
        infoVC.title = "简介"
        infoVC.preferredContentSize = CGSize(width: 1920, height: 300)
        infoVC.view.backgroundColor = .clear
        infoControllers.append(infoVC)

        controller.customInfoViewControllers = infoControllers

        context.coordinator.observe(player: player, item: item)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate(player: uiViewController.player)
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    private static func truncated(_ raw: String, maxLength: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        return String(trimmed.prefix(maxLength - 1)) + "…"
    }

    final class Coordinator {
        private var statusObserver: NSKeyValueObservation?
        private var sizeObserver: NSKeyValueObservation?
        private var errorObserver: NSObjectProtocol?
        private var statsTimer: Timer?
        private var timeObserverToken: Any?
        private var didReportReady = false
        private weak var observedItem: AVPlayerItem?

        private let onPlaybackReady: () -> Void
        private let onStatsUpdate: (LiveStreamStats) -> Void
        private let onTimeUpdate: (Double, Double) -> Void
        private let onError: (String) -> Void

        init(
            onPlaybackReady: @escaping () -> Void,
            onStatsUpdate: @escaping (LiveStreamStats) -> Void,
            onTimeUpdate: @escaping (Double, Double) -> Void,
            onError: @escaping (String) -> Void
        ) {
            self.onPlaybackReady = onPlaybackReady
            self.onStatsUpdate = onStatsUpdate
            self.onTimeUpdate = onTimeUpdate
            self.onError = onError
        }

        func observe(player: AVPlayer, item: AVPlayerItem) {
            observedItem = item

            statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard let self else { return }
                DispatchQueue.main.async {
                    switch item.status {
                    case .readyToPlay:
                        if !self.didReportReady {
                            self.didReportReady = true
                            self.onPlaybackReady()
                        }
                        self.emitStats(from: item)
                    case .failed:
                        let msg = item.error?.localizedDescription ?? "原生解码失败"
                        self.onError(msg)
                    default:
                        break
                    }
                }
            }

            sizeObserver = item.observe(\.presentationSize, options: [.new]) { [weak self] item, _ in
                DispatchQueue.main.async {
                    self?.emitStats(from: item)
                }
            }

            statsTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                guard let self, let item = self.observedItem else { return }
                DispatchQueue.main.async {
                    self.emitStats(from: item)
                }
            }

            let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
            timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak item] time in
                guard let self, let item else { return }
                let current = CMTimeGetSeconds(time)
                let duration = CMTimeGetSeconds(item.duration)
                if current.isFinite && duration.isFinite && duration > 0 {
                    self.onTimeUpdate(current, duration)
                }
            }

            errorObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self?.onError(err?.localizedDescription ?? "播放中断")
            }
        }

        private func emitStats(from item: AVPlayerItem) {
            var stats = LiveStreamStats()

            let size = item.presentationSize
            if size.width > 0 && size.height > 0 {
                stats.width = Int(size.width.rounded())
                stats.height = Int(size.height.rounded())
            }

            if let lastEvent = item.accessLog()?.events.last {
                let indicated = lastEvent.indicatedBitrate
                let observed = lastEvent.observedBitrate
                let bps = indicated > 0 ? indicated : observed
                if bps > 0 {
                    stats.bitrateMbps = (bps / 1_000_000.0 * 10.0).rounded() / 10.0
                }
            }

            if let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.assetTrack,
               let desc = track.formatDescriptions.first {
                let subType = CMFormatDescriptionGetMediaSubType(desc as! CMFormatDescription)
                switch subType {
                case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha:
                    stats.codec = "HEVC"
                case kCMVideoCodecType_H264:
                    stats.codec = "H.264"
                case kCMVideoCodecType_AV1:
                    stats.codec = "AV1"
                default:
                    break
                }
            }

            if stats.width != nil || stats.bitrateMbps != nil || stats.codec != nil {
                onStatsUpdate(stats)
            }
        }

        func invalidate(player: AVPlayer?) {
            if let token = timeObserverToken, let player {
                player.removeTimeObserver(token)
                timeObserverToken = nil
            }
            statsTimer?.invalidate()
            statsTimer = nil
            statusObserver?.invalidate()
            statusObserver = nil
            sizeObserver?.invalidate()
            sizeObserver = nil
            if let errorObserver {
                NotificationCenter.default.removeObserver(errorObserver)
                self.errorObserver = nil
            }
        }
    }
}

// MARK: - Shared Swipe-Down Tab Views

struct PlayerEpisodesTabView: View {
    @ObservedObject var state: PlayerPanelState
    let onSelect: (MgtvEpisodeItem) -> Void

    @FocusState private var focusedEpisodeId: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 28) {
                    ForEach(state.episodes) { ep in
                        let isCurrent = (ep.videoId == state.currentMediaId)
                        Button {
                            onSelect(ep)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack(alignment: .bottomLeading) {
                                    AppTheme.cardFallback
                                    if let url = URL(string: normalizeURL(ep.thumbnail)) {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            default:
                                                Color.white.opacity(0.05)
                                            }
                                        }
                                    }

                                    if isCurrent {
                                        Text("播放中")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Color.white, in: Capsule())
                                            .padding(10)
                                    }
                                }
                                .frame(width: 288, height: 162)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            focusedEpisodeId == ep.videoId
                                                ? Color.white
                                                : (isCurrent ? Color.white.opacity(0.65) : Color.white.opacity(0.10)),
                                            lineWidth: focusedEpisodeId == ep.videoId ? 3 : 1.5
                                        )
                                )
                                .scaleEffect(focusedEpisodeId == ep.videoId ? 1.06 : 1.0)
                                .animation(.easeOut(duration: 0.16), value: focusedEpisodeId)

                                Text(ep.title)
                                    .font(.system(size: 19, weight: isCurrent ? .semibold : .medium))
                                    .foregroundStyle(isCurrent ? .white : Color.white.opacity(0.86))
                                    .lineLimit(1)
                                    .frame(width: 288, alignment: .leading)
                                    .padding(.top, 12)

                                HStack(spacing: 10) {
                                    if let date = ep.releaseDate, !date.isEmpty {
                                        Text(date)
                                    }
                                    if let duration = ep.duration, !duration.isEmpty {
                                        Text(duration)
                                    }
                                }
                                .font(.system(size: 15))
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(width: 288, alignment: .leading)
                                .padding(.top, 4)
                            }
                        }
                        .buttonStyle(CleanMediaButtonStyle())
                        .focused($focusedEpisodeId, equals: ep.videoId)
                        .id(ep.videoId)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 28)
            }
            .onAppear {
                let targetId = state.currentMediaId
                guard !targetId.isEmpty else { return }
                proxy.scrollTo(targetId, anchor: .center)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    focusedEpisodeId = targetId
                }
            }
            .onChange(of: state.currentMediaId) { _, newId in
                guard !newId.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

struct PlayerCamerasTabView: View {
    @ObservedObject var state: PlayerPanelState
    let onSelect: (MgtvCameraInfo) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(state.cameras) { cam in
                    let selected = (state.currentMediaId == cam.cameraId)
                    Button {
                        onSelect(cam)
                    } label: {
                        Text(cam.isMain ? "\(cam.cameraName)（主机位）" : cam.cameraName)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(selected ? Color.white.opacity(0.32) : Color.white.opacity(0.10))
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 36)
        }
    }
}

struct PlayerInfoTabView: View {
    @ObservedObject var state: PlayerPanelState

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            ZStack {
                AppTheme.cardFallback
                if let raw = state.artworkURL, let url = URL(string: normalizeURL(raw)) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            Image(systemName: state.isLive ? "dot.radiowaves.left.and.right" : "film")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.3))
                        }
                    }
                } else {
                    Image(systemName: state.isLive ? "dot.radiowaves.left.and.right" : "film")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(width: 288, height: 162)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 12) {
                Text(state.showTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !state.episodeTitle.isEmpty, state.episodeTitle != state.showTitle {
                    Text(state.episodeTitle)
                        .font(.headline.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .lineLimit(1)
                }

                HStack(spacing: 22) {
                    if let date = state.releaseDate, !date.isEmpty {
                        Label(date, systemImage: "calendar")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    if let duration = state.durationText, !duration.isEmpty {
                        Label(duration, systemImage: "clock")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    if let balance = state.balance {
                        Label("能量剩余 \(balance)", systemImage: "bolt.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                    }
                }

                HStack(spacing: 10) {
                    if let res = state.resolutionBadge {
                        PlayerSpecBadge(text: res, highlighted: res == "4K")
                    }
                    if let bitrate = state.bitrateBadge {
                        PlayerSpecBadge(text: bitrate)
                    }
                    if let codec = state.codec {
                        PlayerSpecBadge(text: codec)
                    }
                    PlayerSpecBadge(text: state.engineLabel)
                }
                .padding(.top, 2)

                if let desc = state.showDescription, !desc.isEmpty {
                    Text(desc)
                        .font(.callout)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(3)
                        .frame(maxWidth: 1100, alignment: .leading)
                        .padding(.top, 4)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 60)
        .padding(.vertical, 32)
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

struct PlayerSpecBadge: View {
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
