import SwiftUI

struct HomeView: View {
    @State private var sections: [MgtvHomeSection] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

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
                        .font(.title3)
                        .foregroundStyle(AppTheme.textSecondary)
                    Button("重试") {
                        Task { await loadHome() }
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 56) {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 18) {
                                Text(section.title)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .padding(.horizontal, 60)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 36) {
                                        ForEach(section.items) { item in
                                            LandscapeShowCardLink(
                                                title: item.title,
                                                imageURL: item.thumbnailH ?? item.thumbnail,
                                                collectionId: item.collectionId,
                                                detailPoster: item.thumbnailH ?? item.thumbnail
                                            )
                                        }
                                    }
                                    .padding(.horizontal, 60)
                                    .padding(.vertical, 20)
                                }
                                .focusSection()
                            }
                        }
                    }
                    .padding(.vertical, 40)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if sections.isEmpty {
                await loadHome()
            }
        }
    }

    private func loadHome() async {
        isLoading = true
        errorMessage = nil
        do {
            sections = try await APIClient.shared.fetchHome()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct LandscapeShowCardLink: View {
    let title: String
    let imageURL: String?
    let collectionId: String
    let detailPoster: String?

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: ShowRoute(collectionId: collectionId, title: title, poster: detailPoster)) {
                LandscapeCardArtwork(imageURL: imageURL)
            }
            .buttonStyle(.card)
            .focused($isFocused)

            MarqueeTitleView(
                text: title,
                isActive: isFocused,
                containerWidth: LandscapeCardContent.cardWidth - 16
            )
            .padding(.horizontal, 8)
            .padding(.top, 18)
            .padding(.bottom, 6)
        }
        .frame(width: LandscapeCardContent.cardWidth, alignment: .leading)
        .zIndex(isFocused ? 1 : 0)
    }
}

private struct LandscapeCardArtwork: View {
    let imageURL: String?

    var body: some View {
        ZStack {
            AppTheme.cardFallback

            if let imageURL, let url = URL(string: normalizeURL(imageURL)) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Image(systemName: "film")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.25))
                    default:
                        Color.white.opacity(0.04)
                    }
                }
            }
        }
        .frame(width: LandscapeCardContent.cardWidth, height: LandscapeCardContent.cardHeight)
        .clipped()
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

struct LandscapeCardContent: View {
    let title: String
    let imageURL: String?
    let isFocused: Bool

    static let cardWidth: CGFloat = 384
    static let cardHeight: CGFloat = 216

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                AppTheme.cardFallback

                if let imageURL, let url = URL(string: normalizeURL(imageURL)) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        case .failure:
                            Image(systemName: "film")
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.25))
                        default:
                            Color.white.opacity(0.04)
                        }
                    }
                }
            }
            .frame(width: Self.cardWidth, height: Self.cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isFocused ? Color.white.opacity(0.85) : Color.white.opacity(0.08),
                        lineWidth: isFocused ? 3 : 1
                    )
            )
            .shadow(
                color: Color.black.opacity(isFocused ? 0.55 : 0.25),
                radius: isFocused ? 22 : 10,
                x: 0,
                y: isFocused ? 14 : 6
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.18), value: isFocused)

            MarqueeTitleView(
                text: title,
                isActive: isFocused,
                containerWidth: Self.cardWidth - 16
            )
            .padding(.horizontal, 8)
            .padding(.top, 16)
            .padding(.bottom, 6)
        }
        .frame(width: Self.cardWidth, alignment: .leading)
    }

    private func normalizeURL(_ raw: String) -> String {
        if raw.hasPrefix("//") { return "https:\(raw)" }
        if raw.hasPrefix("http://") { return raw.replacingOccurrences(of: "http://", with: "https://") }
        return raw
    }
}

/// Smooth horizontal marquee title shown below 16:9 cards.
/// Only scrolls back and forth when the text overflows and the card is focused.
struct MarqueeTitleView: View {
    let text: String
    let isActive: Bool
    let containerWidth: CGFloat

    @State private var textWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var scrollTask: Task<Void, Never>?

    private var overflows: Bool {
        textWidth > containerWidth + 2
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text)
                .font(.system(size: 24, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.82))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { textWidth = proxy.size.width }
                            .onChange(of: text) { _, _ in textWidth = proxy.size.width }
                    }
                )
                .offset(x: offsetX)
        }
        .frame(width: containerWidth, height: 32, alignment: .leading)
        .clipped()
        .onChange(of: isActive) { _, active in
            updateScroll(active: active)
        }
        .onDisappear {
            scrollTask?.cancel()
            scrollTask = nil
        }
    }

    private func updateScroll(active: Bool) {
        scrollTask?.cancel()
        scrollTask = nil

        guard active && overflows else {
            withAnimation(.easeOut(duration: 0.2)) {
                offsetX = 0
            }
            return
        }

        let distance = textWidth - containerWidth
        let duration = max(1.8, Double(distance) / 48.0)

        scrollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 650_000_000)
                if Task.isCancelled { break }
                withAnimation(.linear(duration: duration)) {
                    offsetX = -distance
                }
                try? await Task.sleep(nanoseconds: UInt64((duration + 0.9) * 1_000_000_000))
                if Task.isCancelled { break }
                withAnimation(.linear(duration: duration)) {
                    offsetX = 0
                }
                try? await Task.sleep(nanoseconds: UInt64((duration + 0.6) * 1_000_000_000))
            }
        }
    }
}
