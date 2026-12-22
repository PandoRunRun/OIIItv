import SwiftUI
import AVKit
import AVFoundation
import UIKit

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
    @Published var tvChannels: [MusicTvChannelItem] = []
    @Published var balance: Int?
    @Published var resolutionBadge: String?
    @Published var bitrateBadge: String?
    @Published var codec: String?
    @Published var engineLabel: String = "原生"

    /// Formatted description placed inside Apple's NATIVE `简介` tab (`commonIdentifierDescription`).
    var nativeInfoDescription: String {
        var metaParts: [String] = []
        if let date = releaseDate, !date.isEmpty {
            metaParts.append(date)
        }
        if let duration = durationText, !duration.isEmpty {
            metaParts.append(MgtvEpisodeItem.formatDurationString(duration))
        }
        if let res = resolutionBadge {
            metaParts.append(res)
        }
        if let bitrate = bitrateBadge {
            metaParts.append(bitrate)
        }
        if let codec {
            metaParts.append(codec)
        }
        if let balance {
            metaParts.append("能量剩余 \(balance)")
        }

        let summary = showDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let metaLine = metaParts.joined(separator: "  ·  ")

        if !summary.isEmpty && !metaLine.isEmpty {
            return "\(metaLine)\n\n\(summary)"
        }
        return !summary.isEmpty ? summary : metaLine
    }
}

struct NativeAVPlayerView: UIViewControllerRepresentable {
    let url: URL
    let showTitle: String
    let episodeTitle: String?
    let headers: [String: String]
    let panelState: PlayerPanelState
    let onSelectEpisode: (MgtvEpisodeItem) -> Void
    let onSelectCamera: (MgtvCameraInfo) -> Void
    let onSelectTvChannel: (MusicTvChannelItem) -> Void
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
        controller.transportBarIncludesTitleView = true

        let assetOptions: [String: Any]? = headers.isEmpty
            ? nil
            : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: assetOptions)
        let item = AVPlayerItem(asset: asset)

        let player = AVPlayer(playerItem: item)
        controller.player = player

        context.coordinator.playerItem = item
        context.coordinator.applyExternalMetadata(from: panelState, artworkData: nil)
        context.coordinator.loadArtworkIfNeeded(from: panelState.artworkURL, state: panelState)

        // Only add custom tabs that the system does NOT already provide natively.
        // The system already renders a native Liquid Glass `简介` (Info) tab from `item.externalMetadata`.
        var infoControllers: [UIViewController] = []

        if panelState.isLive, panelState.tvChannels.count > 1 {
            let tvVC = UIHostingController(
                rootView: PlayerTvChannelsTabView(state: panelState, onSelect: onSelectTvChannel)
            )
            tvVC.title = "频道"
            tvVC.preferredContentSize = CGSize(width: 1920, height: 320)
            tvVC.view.backgroundColor = .clear
            infoControllers.append(tvVC)
        } else if panelState.isLive, panelState.cameras.count > 1 {
            let camerasVC = UIHostingController(
                rootView: PlayerCamerasTabView(state: panelState, onSelect: onSelectCamera)
            )
            camerasVC.title = "机位"
            camerasVC.preferredContentSize = CGSize(width: 1920, height: 150)
            camerasVC.view.backgroundColor = .clear
            infoControllers.append(camerasVC)
        } else if !panelState.episodes.isEmpty {
            let episodesVC = UIHostingController(
                rootView: PlayerEpisodesTabView(state: panelState, onSelect: onSelectEpisode)
            )
            episodesVC.title = "分集"
            episodesVC.preferredContentSize = CGSize(width: 1920, height: 356)
            episodesVC.view.backgroundColor = .clear
            infoControllers.append(episodesVC)
        }

        controller.customInfoViewControllers = infoControllers

        context.coordinator.observe(player: player, item: item)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        // Keep Apple's native `简介` tab live-updated with real bitrate/resolution/balance
        context.coordinator.applyExternalMetadata(from: panelState, artworkData: context.coordinator.cachedArtworkData)
        context.coordinator.loadArtworkIfNeeded(from: panelState.artworkURL, state: panelState)
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate(player: uiViewController.player)
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    final class Coordinator {
        weak var playerItem: AVPlayerItem?
        var cachedArtworkURL: String?
        var cachedArtworkData: Data?
        private var lastMetadataSignature: String = ""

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

        @MainActor
        func applyExternalMetadata(from state: PlayerPanelState, artworkData: Data?) {
            guard let item = playerItem else { return }
            let descText = state.nativeInfoDescription
            let signature = "\(state.showTitle)|\(state.episodeTitle)|\(descText)|\(state.releaseDate ?? "")|\(artworkData?.count ?? 0)"
            guard signature != lastMetadataSignature else { return }
            lastMetadataSignature = signature

            var meta: [AVMetadataItem] = []

            // Title above scrubber & native Info panel heading
            let titleItem = AVMutableMetadataItem()
            titleItem.identifier = .commonIdentifierTitle
            titleItem.value = Self.truncated(state.showTitle, maxLength: 40) as NSString
            titleItem.extendedLanguageTag = "und"
            meta.append(titleItem)

            // Subtitle below scrubber (exact SDK key per AVPlayerViewController.h)
            if !state.episodeTitle.isEmpty, state.episodeTitle != state.showTitle {
                let subItem = AVMutableMetadataItem()
                subItem.identifier = .iTunesMetadataTrackSubTitle
                subItem.value = Self.truncated(state.episodeTitle, maxLength: 60) as NSString
                subItem.extendedLanguageTag = "und"
                meta.append(subItem)
            }

            // Native Info panel body description (includes synopsis + specs + energy balance)
            if !descText.isEmpty {
                let descItem = AVMutableMetadataItem()
                descItem.identifier = .commonIdentifierDescription
                descItem.value = descText as NSString
                descItem.extendedLanguageTag = "und"
                meta.append(descItem)
            }

            // Release date inside native Info panel (must be strict ISO-8601 so tvOS doesn't misparse as a number like "12185")
            if let date = state.releaseDate, date.count == 10, date.contains("-") {
                let dateItem = AVMutableMetadataItem()
                dateItem.identifier = .iTunesMetadataReleaseDate
                dateItem.value = "\(date)T00:00:00Z" as NSString
                dateItem.extendedLanguageTag = "und"
                meta.append(dateItem)
            }

            // Artwork inside native Info panel
            if let artworkData {
                let artItem = AVMutableMetadataItem()
                artItem.identifier = .commonIdentifierArtwork
                artItem.dataType = kCMMetadataBaseDataType_JPEG as String
                artItem.value = artworkData as NSData
                meta.append(artItem)
            }

            item.externalMetadata = meta
        }

        @MainActor
        func loadArtworkIfNeeded(from rawURL: String?, state: PlayerPanelState) {
            guard let rawURL, !rawURL.isEmpty, rawURL != cachedArtworkURL else { return }
            let normalized: String
            if rawURL.hasPrefix("//") {
                normalized = "https:\(rawURL)"
            } else if rawURL.hasPrefix("http://") {
                normalized = rawURL.replacingOccurrences(of: "http://", with: "https://")
            } else {
                normalized = rawURL
            }
            guard let url = URL(string: normalized) else { return }
            cachedArtworkURL = rawURL
            Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let uiImage = UIImage(data: data),
                      let jpeg = uiImage.jpegData(compressionQuality: 0.85) else {
                    return
                }
                await MainActor.run {
                    guard let self else { return }
                    self.cachedArtworkData = jpeg
                    self.applyExternalMetadata(from: state, artworkData: jpeg)
                }
            }
        }

        private static func truncated(_ raw: String, maxLength: Int) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count > maxLength else { return trimmed }
            return String(trimmed.prefix(maxLength - 1)) + "…"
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
                // Only use indicatedBitrate (stream manifest bitrate); observedBitrate spikes to 400+ Mbps on local buffer bursts.
                let bps = lastEvent.indicatedBitrate
                if bps > 0 && bps < 200_000_000 {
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

// MARK: - Native Liquid Glass Background (UIKit UIGlassEffect on tvOS 26+)

struct NativeGlassPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 28

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(tvOS 26.0, *) {
            content
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        #else
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        #endif
    }
}

// MARK: - Custom Info Tab Views

struct PlayerEpisodesTabView: View {
    @ObservedObject var state: PlayerPanelState
    let onSelect: (MgtvEpisodeItem) -> Void

    @FocusState private var focusedEpisodeId: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 24) {
                    ForEach(state.episodes) { ep in
                        let isCurrent = (ep.videoId == state.currentMediaId)
                        let isFocused = (focusedEpisodeId == ep.videoId)
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                onSelect(ep)
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    Color.white.opacity(0.08)
                                    if let url = URL(string: normalizeURL(ep.thumbnail)) {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            default:
                                                Color.white.opacity(0.06)
                                            }
                                        }
                                    }

                                    if isCurrent {
                                        Color.black.opacity(0.32)

                                        HStack(spacing: 6) {
                                            Image(systemName: "waveform")
                                                .font(.system(size: 14, weight: .bold))
                                                .symbolEffect(.variableColor.iterative)
                                            Text("正在播放")
                                                .font(.system(size: 15, weight: .semibold))
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.black.opacity(0.68), in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                                        )
                                        .padding(10)
                                    }
                                }
                                .frame(width: 312, height: 175)
                                .clipped()
                            }
                            .buttonStyle(.card)
                            .focused($focusedEpisodeId, equals: ep.videoId)

                            Text(ep.title)
                                .font(.system(size: 20, weight: isCurrent || isFocused ? .semibold : .medium))
                                .foregroundStyle(isCurrent || isFocused ? .white : .white.opacity(0.86))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(width: 312, alignment: .topLeading)
                                .padding(.top, 14)

                            HStack(spacing: 12) {
                                if let date = ep.releaseDate, !date.isEmpty {
                                    Text(date)
                                }
                                if let duration = ep.formattedDuration {
                                    Text(duration)
                                }
                            }
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white.opacity(0.58))
                            .frame(width: 312, alignment: .leading)
                            .padding(.top, 6)
                        }
                        .zIndex(isFocused ? 1 : 0)
                        .id(ep.videoId)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 30)
            }
            .focusSection()
            .defaultFocus($focusedEpisodeId, state.currentMediaId)
            .modifier(NativeGlassPanelModifier(cornerRadius: 28))
            .onAppear {
                let targetId = state.currentMediaId
                guard !targetId.isEmpty else { return }
                proxy.scrollTo(targetId, anchor: .center)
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

struct PlayerTvChannelsTabView: View {
    @ObservedObject var state: PlayerPanelState
    let onSelect: (MusicTvChannelItem) -> Void

    @FocusState private var focusedChannelId: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 24) {
                    ForEach(state.tvChannels) { ch in
                        let isCurrent = (ch.id == state.currentMediaId)
                        let isFocused = (focusedChannelId == ch.id)
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                onSelect(ch)
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    Color.white.opacity(0.08)
                                    if let assetName = ch.localAssetName {
                                        Image(assetName)
                                            .resizable()
                                            .scaledToFill()
                                    } else if let url = URL(string: ch.artworkUrl) {
                                        AsyncImage(url: url) { phase in
                                            if case .success(let image) = phase {
                                                image.resizable().scaledToFill()
                                            }
                                        }
                                    }

                                    if isCurrent {
                                        Color.black.opacity(0.32)

                                        HStack(spacing: 6) {
                                            Image(systemName: "waveform")
                                                .font(.system(size: 14, weight: .bold))
                                                .symbolEffect(.variableColor.iterative)
                                            Text("正在播放")
                                                .font(.system(size: 15, weight: .semibold))
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.black.opacity(0.68), in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                                        )
                                        .padding(10)
                                    }
                                }
                                .frame(width: 312, height: 175)
                                .clipped()
                            }
                            .buttonStyle(.card)
                            .focused($focusedChannelId, equals: ch.id)

                            Text(ch.name)
                                .font(.system(size: 20, weight: isCurrent || isFocused ? .semibold : .medium))
                                .foregroundStyle(isCurrent || isFocused ? .white : .white.opacity(0.86))
                                .lineLimit(1)
                                .frame(width: 312, alignment: .leading)
                                .padding(.top, 14)
                        }
                        .zIndex(isFocused ? 1 : 0)
                        .id(ch.id)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 30)
            }
            .focusSection()
            .defaultFocus($focusedChannelId, state.currentMediaId)
            .modifier(NativeGlassPanelModifier(cornerRadius: 28))
            .onAppear {
                if !state.currentMediaId.isEmpty {
                    proxy.scrollTo(state.currentMediaId, anchor: .center)
                }
            }
        }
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
                            .font(.system(size: 20, weight: selected ? .semibold : .regular))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(selected ? Color.white.opacity(0.32) : Color.white.opacity(0.10))
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .modifier(NativeGlassPanelModifier(cornerRadius: 28))
    }
}

/// Used only in KSPlayer software-decode fallback mode (where AVPlayerViewController's native Info tab is unavailable).
struct PlayerInfoTabView: View {
    @ObservedObject var state: PlayerPanelState

    var body: some View {
        HStack(alignment: .center, spacing: 36) {
            ZStack {
                Color.white.opacity(0.08)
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
            .frame(width: 296, height: 166)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text(state.showTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !state.episodeTitle.isEmpty, state.episodeTitle != state.showTitle {
                    Text(state.episodeTitle)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                }

                HStack(spacing: 22) {
                    if let date = state.releaseDate, !date.isEmpty {
                        Label(date, systemImage: "calendar")
                    }
                    if let duration = state.durationText, !duration.isEmpty {
                        Label(MgtvEpisodeItem.formatDurationString(duration), systemImage: "clock")
                    }
                    if let balance = state.balance {
                        Label("能量剩余 \(balance)", systemImage: "bolt.fill")
                            .foregroundStyle(.white)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let desc = state.showDescription, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(3)
                        .frame(maxWidth: 1120, alignment: .leading)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 26)
        .modifier(NativeGlassPanelModifier(cornerRadius: 28))
        .padding(.horizontal, 44)
        .padding(.vertical, 8)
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
