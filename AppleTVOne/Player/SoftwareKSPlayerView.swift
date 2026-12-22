import SwiftUI
import KSPlayer

struct SoftwareKSPlayerView: UIViewRepresentable {
    let url: URL
    let title: String
    let headers: [String: String]
    let onPlaybackReady: () -> Void
    let onBufferingChange: (Bool) -> Void
    let onStatsUpdate: (LiveStreamStats) -> Void
    let onTimeUpdate: (Double, Double) -> Void
    let onError: (String) -> Void

    func makeUIView(context: Context) -> UIView {
        // Force KSPlayer to use the FFmpeg software decode engine (KSMEPlayer)
        KSOptions.firstPlayerType = KSMEPlayer.self
        KSOptions.secondPlayerType = nil

        let options = KSOptions()
        if !headers.isEmpty {
            if let ua = headers["User-Agent"] {
                options.userAgent = ua
            }
            options.appendHeader(headers)
        }
        // Use stock KSPlayer defaults; only allow disguised .jpeg HLS segments required by bilibili.li.
        options.formatContextOptions["allowed_extensions"] = "ALL"
        options.formatContextOptions["allowed_segment_extensions"] = "ALL"
        options.formatContextOptions["extension_picky"] = "0"

        let layer = KSPlayerLayer(
            url: url,
            isAutoPlay: true,
            options: options,
            delegate: context.coordinator
        )
        context.coordinator.playerLayer = layer
        return layer.player.view ?? UIView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.playerLayer?.pause()
        coordinator.playerLayer?.delegate = nil
        coordinator.playerLayer = nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPlaybackReady: onPlaybackReady,
            onBufferingChange: onBufferingChange,
            onStatsUpdate: onStatsUpdate,
            onTimeUpdate: onTimeUpdate,
            onError: onError
        )
    }

    final class Coordinator: NSObject, KSPlayerLayerDelegate {
        var playerLayer: KSPlayerLayer?
        private let onPlaybackReady: () -> Void
        private let onBufferingChange: (Bool) -> Void
        private let onStatsUpdate: (LiveStreamStats) -> Void
        private let onTimeUpdate: (Double, Double) -> Void
        private let onError: (String) -> Void
        private var didReportReady = false

        init(
            onPlaybackReady: @escaping () -> Void,
            onBufferingChange: @escaping (Bool) -> Void,
            onStatsUpdate: @escaping (LiveStreamStats) -> Void,
            onTimeUpdate: @escaping (Double, Double) -> Void,
            onError: @escaping (String) -> Void
        ) {
            self.onPlaybackReady = onPlaybackReady
            self.onBufferingChange = onBufferingChange
            self.onStatsUpdate = onStatsUpdate
            self.onTimeUpdate = onTimeUpdate
            self.onError = onError
        }

        func player(layer: KSPlayerLayer, state: KSPlayerState) {
            DispatchQueue.main.async {
                switch state {
                case .preparing, .buffering:
                    self.onBufferingChange(true)
                case .bufferFinished, .readyToPlay:
                    self.onBufferingChange(false)
                    if !self.didReportReady {
                        self.didReportReady = true
                        self.onPlaybackReady()
                    }
                    self.emitStats(from: layer)
                case .error:
                    self.onBufferingChange(false)
                    self.onError("播放器无法播放当前流")
                default:
                    break
                }
            }
        }

        func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
            DispatchQueue.main.async {
                self.emitStats(from: layer)
                if currentTime.isFinite && totalTime.isFinite && totalTime > 0 {
                    self.onTimeUpdate(currentTime, totalTime)
                }
            }
        }

        func player(layer: KSPlayerLayer, finish error: Error?) {
            if let error {
                DispatchQueue.main.async {
                    self.onError(error.localizedDescription)
                }
            }
        }

        func player(layer: KSPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {}

        private func emitStats(from layer: KSPlayerLayer) {
            var stats = LiveStreamStats()
            let size = layer.player.naturalSize
            if size.width > 0 && size.height > 0 {
                stats.width = Int(size.width.rounded())
                stats.height = Int(size.height.rounded())
            }
            if stats.width != nil {
                onStatsUpdate(stats)
            }
        }
    }
}
