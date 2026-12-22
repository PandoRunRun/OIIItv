import SwiftUI
import AVFoundation
import MediaPlayer
import UIKit

struct RadioPlaybackRequest: Identifiable, Hashable {
    var id: String { initialStation.id }
    let initialStation: RadioStationItem
    let allStations: [RadioStationItem]
}

@MainActor
final class RadioPlayerController: NSObject, ObservableObject {
    @Published var currentStation: RadioStationItem
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = true
    @Published var nowPlayingTitle: String?
    @Published var nowPlayingArtist: String?
    @Published var nowPlayingArtworkURL: String?
    @Published var errorMessage: String?

    let allStations: [RadioStationItem]
    private var player: AVPlayer?
    private var timeControlObserver: NSKeyValueObservation?
    private var statusObserver: NSKeyValueObservation?
    private var pollTask: Task<Void, Never>?
    private var cachedArtworkURL: String?
    private var cachedMPArtwork: MPMediaItemArtwork?

    init(initialStation: RadioStationItem, allStations: [RadioStationItem]) {
        self.currentStation = initialStation
        self.allStations = allStations.isEmpty ? [initialStation] : allStations
        super.init()
        configureAudioSession()
        configureRemoteCommands()
        play(station: initialStation)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        // Live radio: only allow play / pause / toggle. No fake seek or skip buttons.
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false

        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
    }

    func play(station: RadioStationItem) {
        currentStation = station
        nowPlayingTitle = nil
        nowPlayingArtist = nil
        nowPlayingArtworkURL = nil
        cachedArtworkURL = nil
        cachedMPArtwork = nil
        errorMessage = nil
        isBuffering = true

        pollTask?.cancel()
        statusObserver?.invalidate()
        timeControlObserver?.invalidate()

        guard let url = URL(string: station.streamUrl) else {
            errorMessage = "电台流地址无效"
            isBuffering = false
            return
        }

        // Do NOT attach AVPlayerItemMetadataOutput for external stations:
        // streams like HIT FM embed noisy ID3/PRIV tags that cause bogus titles.
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        self.player = avPlayer

        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.errorMessage = nil
                case .failed:
                    self.isBuffering = false
                    self.errorMessage = item.error?.localizedDescription ?? "电台播放失败"
                default:
                    break
                }
            }
        }

        timeControlObserver = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = (player.timeControlStatus == .playing)
                self.isBuffering = (player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                self.updateSystemNowPlaying()
            }
        }

        avPlayer.play()
        updateSystemNowPlaying()
        fetchNowPlayingArtworkIfNeeded(urlString: station.artworkUrl)
        startNowPlayingPollingIfNeeded(for: station)
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateSystemNowPlaying()
    }

    func resume() {
        player?.play()
        isPlaying = true
        updateSystemNowPlaying()
    }

    func stopAndCleanup() {
        pollTask?.cancel()
        pollTask = nil
        statusObserver?.invalidate()
        timeControlObserver?.invalidate()
        player?.pause()
        player = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func startNowPlayingPollingIfNeeded(for station: RadioStationItem) {
        guard let endpoint = station.nowPlayingEndpoint, !endpoint.isEmpty else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                if let info = await APIClient.shared.fetchRadioNowPlaying(endpoint: endpoint),
                   info.status == "playing" {
                    await MainActor.run {
                        guard let self, self.currentStation.id == station.id else { return }
                        if let title = info.title, !title.isEmpty {
                            self.nowPlayingTitle = title
                        }
                        self.nowPlayingArtist = info.artist
                        if let art = info.artworkUrl, !art.isEmpty {
                            let upgraded = Self.upgradeArtworkSize(art)
                            if self.nowPlayingArtworkURL != upgraded {
                                self.nowPlayingArtworkURL = upgraded
                                self.fetchNowPlayingArtworkIfNeeded(urlString: upgraded)
                            }
                        }
                        self.updateSystemNowPlaying()
                    }
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func fetchNowPlayingArtworkIfNeeded(urlString: String) {
        guard urlString != cachedArtworkURL, let url = URL(string: urlString) else { return }
        cachedArtworkURL = urlString
        Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else {
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            await MainActor.run {
                guard let self, self.cachedArtworkURL == urlString else { return }
                self.cachedMPArtwork = artwork
                self.updateSystemNowPlaying()
            }
        }
    }

    private static func upgradeArtworkSize(_ raw: String) -> String {
        raw.replacingOccurrences(of: "/600x600bb.", with: "/800x800bb.")
    }

    private func updateSystemNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlayingTitle ?? currentStation.name,
            MPMediaItemPropertyArtist: nowPlayingArtist ?? currentStation.name,
            MPMediaItemPropertyAlbumTitle: currentStation.name,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork = cachedMPArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

struct RadioNowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: RadioPlayerController
    @State private var showStationStrip = false

    init(request: RadioPlaybackRequest) {
        _controller = StateObject(
            wrappedValue: RadioPlayerController(
                initialStation: request.initialStation,
                allStations: request.allStations
            )
        )
    }

    private var displayArtworkURL: String {
        controller.nowPlayingArtworkURL ?? controller.currentStation.artworkUrl
    }

    private var isShowingDynamicTrack: Bool {
        controller.nowPlayingTitle != nil && controller.currentStation.nowPlayingEndpoint != nil
    }

    var body: some View {
        ZStack {
            // Full-screen blurred artwork backdrop matching Apple Music on tvOS
            Color.black.ignoresSafeArea()

            if let url = URL(string: displayArtworkURL) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .blur(radius: 100)
                            .saturation(1.3)
                            .opacity(0.65)
                            .ignoresSafeArea()
                    }
                }
                .id("bg-\(displayArtworkURL)")
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.7), value: displayArtworkURL)
            }

            LinearGradient(
                colors: [Color.black.opacity(0.22), Color.black.opacity(0.58)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 40) {
                Spacer(minLength: 32)

                HStack(alignment: .center, spacing: 88) {
                    // Left: Apple Music-style square artwork with breathing scale on play/pause
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                        if let url = URL(string: displayArtworkURL) {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                default:
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .font(.system(size: 84, weight: .light))
                                        .foregroundStyle(.white.opacity(0.32))
                                }
                            }
                            .id("art-\(displayArtworkURL)")
                        }
                    }
                    .frame(width: 540, height: 540)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(
                        color: Color.black.opacity(controller.isPlaying ? 0.58 : 0.30),
                        radius: controller.isPlaying ? 46 : 22,
                        x: 0,
                        y: controller.isPlaying ? 28 : 12
                    )
                    .scaleEffect(controller.isPlaying ? 1.0 : 0.88)
                    .animation(.spring(response: 0.45, dampingFraction: 0.80), value: controller.isPlaying)
                    .animation(.easeInOut(duration: 0.5), value: displayArtworkURL)

                    // Right: Pure Apple Music live radio info & minimal controls (NO fake skip/seek)
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 9, height: 9)
                                Text("LIVE")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .tracking(1.4)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.18), in: Capsule())

                            if controller.isBuffering {
                                ProgressView()
                                    .scaleEffect(0.75)
                                    .tint(.white)
                            }
                        }

                        Text(isShowingDynamicTrack ? (controller.nowPlayingTitle ?? controller.currentStation.name) : controller.currentStation.name)
                            .font(.system(size: 48, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)

                        if isShowingDynamicTrack, let artist = controller.nowPlayingArtist, !artist.isEmpty {
                            Text(artist)
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)

                            Text(controller.currentStation.name)
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.56))
                        }

                        if let err = controller.errorMessage {
                            Text(err)
                                .font(.callout)
                                .foregroundStyle(.red.opacity(0.9))
                                .padding(.top, 4)
                        }

                        // Minimal Apple Music live controls: Play/Pause + Switch Station only
                        HStack(spacing: 18) {
                            Button {
                                controller.togglePlayPause()
                            } label: {
                                Label(
                                    controller.isPlaying ? "暂停" : "播放",
                                    systemImage: controller.isPlaying ? "pause.fill" : "play.fill"
                                )
                                .font(.headline)
                                .padding(.horizontal, 18)
                                .frame(height: 58)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(.white)
                            .foregroundStyle(.black)

                            Button {
                                showStationStrip.toggle()
                            } label: {
                                Label("切换电台", systemImage: "dot.radiowaves.left.and.right")
                                    .font(.headline.weight(.medium))
                                    .padding(.horizontal, 14)
                                    .frame(height: 58)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                        .padding(.top, 20)
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                }
                .padding(.horizontal, 80)

                if showStationStrip {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 24) {
                                ForEach(controller.allStations) { station in
                                    let isCurrent = (station.id == controller.currentStation.id)
                                    VStack(alignment: .leading, spacing: 8) {
                                        Button {
                                            controller.play(station: station)
                                        } label: {
                                            ZStack(alignment: .bottomLeading) {
                                                Color.white.opacity(0.08)
                                                if let url = URL(string: station.artworkUrl) {
                                                    AsyncImage(url: url) { phase in
                                                        if case .success(let image) = phase {
                                                            image.resizable().scaledToFill()
                                                        }
                                                    }
                                                }
                                                if isCurrent {
                                                    Image(systemName: "waveform")
                                                        .font(.system(size: 16, weight: .bold))
                                                        .symbolEffect(.variableColor.iterative)
                                                        .foregroundStyle(.white)
                                                        .padding(8)
                                                        .background(Color.black.opacity(0.68), in: Circle())
                                                        .padding(8)
                                                }
                                            }
                                            .frame(width: 152, height: 152)
                                            .clipped()
                                        }
                                        .buttonStyle(.card)

                                        Text(station.name)
                                            .font(.caption.weight(isCurrent ? .semibold : .regular))
                                            .foregroundStyle(isCurrent ? .white : .white.opacity(0.75))
                                            .lineLimit(1)
                                            .frame(width: 152, alignment: .leading)
                                    }
                                    .id(station.id)
                                }
                            }
                            .padding(.horizontal, 36)
                            .padding(.vertical, 24)
                        }
                        .focusSection()
                        .modifier(NativeGlassPanelModifier(cornerRadius: 28))
                        .padding(.horizontal, 60)
                        .onAppear {
                            proxy.scrollTo(controller.currentStation.id, anchor: .center)
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Spacer(minLength: 28)
            }
        }
        .animation(.easeOut(duration: 0.25), value: showStationStrip)
        .onMoveCommand { direction in
            if direction == .down {
                showStationStrip = true
            } else if direction == .up {
                showStationStrip = false
            }
        }
        .onPlayPauseCommand {
            controller.togglePlayPause()
        }
        .onExitCommand {
            if showStationStrip {
                showStationStrip = false
            } else {
                dismiss()
            }
        }
        .onDisappear {
            controller.stopAndCleanup()
        }
    }
}
