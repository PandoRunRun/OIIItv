import SwiftUI

struct LiveView: View {
    @State private var events: [MgtvLiveEvent] = []
    @State private var channels: [MgtvLiveChannel] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var activeTarget: PlaybackTarget?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 36, alignment: .top),
        count: 3
    )

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Text(errorMessage)
                        .foregroundStyle(AppTheme.textSecondary)
                    Button("重试") {
                        Task { await loadLive(forceRefresh: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                }
            } else if events.isEmpty && channels.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.28))
                    Text("当前暂无直播内容")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("开播后将自动显示在此页面，也可手动刷新。")
                        .font(.callout)
                        .foregroundStyle(AppTheme.textSecondary)
                    Button("刷新") {
                        Task { await loadLive(forceRefresh: true) }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 8)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 44) {
                        HStack {
                            Text("正在直播与预告")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.95))
                            Spacer()
                            Button("刷新") {
                                Task { await loadLive(forceRefresh: true) }
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                        .padding(.horizontal, 60)
                        .padding(.top, 32)

                        if !events.isEmpty {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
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

                        if !channels.isEmpty {
                            VStack(alignment: .leading, spacing: 20) {
                                Text("电视频道")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 60)

                                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                                    ForEach(channels) { channel in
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
                        }
                    }
                    .padding(.bottom, 60)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $activeTarget) { target in
            PlaybackContainerView(target: target)
        }
        .task {
            await loadLive(forceRefresh: false)
        }
    }

    private func loadLive(forceRefresh: Bool) async {
        isLoading = true
        errorMessage = nil

        async let eventsTask = APIClient.shared.fetchLiveEvents(includeUpcoming: true, forceRefresh: forceRefresh)
        async let channelsTask = APIClient.shared.fetchLiveChannels()

        do {
            let (loadedEvents, loadedChannels) = try await (eventsTask, channelsTask)
            events = loadedEvents
            channels = loadedChannels
        } catch {
            // Try graceful partial fallback
            if let fallbackEvents = try? await APIClient.shared.fetchLiveEvents(includeUpcoming: true, forceRefresh: forceRefresh) {
                events = fallbackEvents
                channels = []
            } else if let fallbackChannels = try? await APIClient.shared.fetchLiveChannels() {
                events = []
                channels = fallbackChannels
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}

private struct LiveEventCardButton: View {
    let event: MgtvLiveEvent
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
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
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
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
                .scaleEffect(isFocused ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.16), value: isFocused)

                MarqueeTitleView(
                    text: event.title,
                    isActive: isFocused,
                    containerWidth: 460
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
