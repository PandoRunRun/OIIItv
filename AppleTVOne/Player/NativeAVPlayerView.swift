import SwiftUI
import AVKit
import AVFoundation

struct LiveStreamStats: Equatable {
    var width: Int?
    var height: Int?
    var bitrateMbps: Double?
    var codec: String?
}

struct NativeAVPlayerView: UIViewControllerRepresentable {
    let url: URL
    let title: String
    let subtitle: String?
    let headers: [String: String]
    let onPlaybackReady: () -> Void
    let onStatsUpdate: (LiveStreamStats) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPlaybackReady: onPlaybackReady,
            onStatsUpdate: onStatsUpdate,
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

        // Native tvOS HIG: set externalMetadata so title renders directly above the scrubber bar
        var meta: [AVMetadataItem] = []
        let titleItem = AVMutableMetadataItem()
        titleItem.identifier = .commonIdentifierTitle
        titleItem.value = Self.truncatedTitle(title) as NSString
        titleItem.extendedLanguageTag = "und"
        meta.append(titleItem)

        if let subtitle, !subtitle.isEmpty {
            let subItem = AVMutableMetadataItem()
            subItem.identifier = .commonIdentifierDescription
            subItem.value = subtitle as NSString
            subItem.extendedLanguageTag = "und"
            meta.append(subItem)
        }
        item.externalMetadata = meta

        let player = AVPlayer(playerItem: item)
        controller.player = player

        context.coordinator.observe(item: item)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        uiViewController.player?.pause()
        uiViewController.player = nil
        coordinator.invalidate()
    }

    private static func truncatedTitle(_ raw: String, maxLength: Int = 36) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        return String(trimmed.prefix(maxLength - 1)) + "…"
    }

    final class Coordinator {
        private var statusObserver: NSKeyValueObservation?
        private var sizeObserver: NSKeyValueObservation?
        private var errorObserver: NSObjectProtocol?
        private var statsTimer: Timer?
        private var didReportReady = false
        private weak var observedItem: AVPlayerItem?

        private let onPlaybackReady: () -> Void
        private let onStatsUpdate: (LiveStreamStats) -> Void
        private let onError: (String) -> Void

        init(
            onPlaybackReady: @escaping () -> Void,
            onStatsUpdate: @escaping (LiveStreamStats) -> Void,
            onError: @escaping (String) -> Void
        ) {
            self.onPlaybackReady = onPlaybackReady
            self.onStatsUpdate = onStatsUpdate
            self.onError = onError
        }

        func observe(item: AVPlayerItem) {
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

        func invalidate() {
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
