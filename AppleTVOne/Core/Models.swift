import Foundation

// MARK: - Auth

struct TvLoginCodeResponse: Decodable {
    let deviceCode: String
    let userCode: String
    let verifyUrl: String
    let expiresIn: Int
}

struct TvPollResponse: Decodable {
    let status: String // "pending" | "approved" | "expired"
    let cookieName: String?
    let cookieValue: String?
    let user: TvUser?
}

struct TvUser: Codable, Equatable {
    let userId: String
    let email: String?
    let role: String?
}

struct AuthSessionResponse: Decodable {
    let configured: Bool
    let authenticated: Bool
    let userId: String?
    let email: String?
    let role: String?
}

// MARK: - MGTV Catalog

struct MgtvHomeResponse: Decodable {
    let sections: [MgtvHomeSection]
}

struct MgtvHomeSection: Decodable, Identifiable {
    let id: String
    let title: String
    let channelId: String
    let sort: String
    let items: [MgtvCatalogItem]
}

struct MgtvCatalogItem: Decodable, Identifiable, Hashable {
    var id: String { collectionId }
    let collectionId: String
    let title: String
    let thumbnail: String
    let thumbnailH: String?
    let isVip: Bool
    let kind: [String]?
}

struct MgtvSearchResponse: Decodable {
    let q: String
    let items: [MgtvSearchItem]
    let trending: [String]?
}

struct MgtvSearchItem: Decodable, Identifiable, Hashable {
    var id: String { collectionId }
    let collectionId: String
    let title: String
    let thumbnail: String?
}

struct MgtvEpisodesResponse: Decodable {
    let collectionId: String
    let page: Int
    let info: MgtvShowInfo?
    let items: [MgtvEpisodeItem]
    let artwork: MgtvArtwork?
    let hasMore: Bool?
}

struct MgtvShowInfo: Decodable {
    let title: String
    let description: String
    let story: String?
    let isVip: Bool
}

struct MgtvArtwork: Decodable {
    let backdrop: String?
    let poster: String?
    let logo: String?
}

struct MgtvEpisodeItem: Decodable, Identifiable, Hashable {
    var id: String { videoId }
    let videoId: String
    let title: String
    let thumbnail: String
    let isVip: Bool
    let duration: String?
    let releaseDate: String?
    let isIntact: String?

    /// Converts raw Mango durations like "82:38" or "104:22" into human-readable "1:22:38" / "1:44:22".
    var formattedDuration: String? {
        guard let raw = duration?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return Self.formatDurationString(raw)
    }

    static func formatDurationString(_ raw: String) -> String {
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return raw }
        let totalMinutes = parts[0]
        let seconds = parts[1]
        if totalMinutes >= 60 {
            let hours = totalMinutes / 60
            let mins = totalMinutes % 60
            return String(format: "%d:%02d:%02d", hours, mins, seconds)
        }
        return String(format: "%d:%02d", totalMinutes, seconds)
    }
}

struct MgtvLiveResponse: Decodable {
    let channels: [MgtvLiveChannel]
}

struct MgtvLiveChannel: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let available: Bool
}

struct MgtvLiveEventsResponse: Decodable {
    let code: Int?
    let count: Int?
    let events: [MgtvLiveEvent]?
}

struct MgtvCameraInfo: Decodable, Identifiable, Hashable {
    var id: String { cameraId }
    let cameraId: String
    let cameraName: stringAlias
    let isMain: Bool
    let chatRoomId: String?
    let vipStatus: String?
    let cameraMode: Int?
    let cameraImage: String?
}

typealias stringAlias = String

struct MgtvLiveEvent: Decodable, Identifiable, Hashable {
    var id: String { activityId }
    let activityId: String
    let title: String
    let subTitle: String?
    let status: String // "living" | "upcoming"
    let startTime: String?
    let endTime: String?
    let poster: String?
    let rightCorner: String?
    let mainCameraId: String?
    let cameras: [MgtvCameraInfo]?

    var resolvedMainCameraId: String {
        if let main = mainCameraId, !main.isEmpty { return main }
        if let mainCam = cameras?.first(where: { $0.isMain }) { return mainCam.cameraId }
        return cameras?.first?.cameraId ?? activityId
    }
}

// MARK: - Playback Resolve

struct MgtvResolveRequest: Encodable {
    let kind: String // "vod" | "live"
    let id: String
    let title: String
}

struct MgtvResolveResponse: Decodable {
    let playbackUrl: String
    let sessionId: String
    let balance: Int?
    let cost: Int?
    let m3u8Success: Bool?
    let metadata: MgtvStreamMetadata?
    let purchased: Bool?
}

struct MgtvStreamMetadata: Decodable {
    let width: Int?
    let height: Int?
    let bitrate: Double?
}

// MARK: - Player

enum PlayerEngineType: String, CaseIterable, Identifiable {
    case native = "native"
    case software = "software"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .native: return "原生硬解 (AVPlayer)"
        case .software: return "软解兼容 (FFmpeg)"
        }
    }

    var shortLabel: String {
        switch self {
        case .native: return "原生"
        case .software: return "软解"
        }
    }
}

struct ShowRoute: Hashable {
    let collectionId: String
    let title: String
    let poster: String?
}

struct PlaybackTarget: Identifiable, Hashable {
    let id: String
    let kind: String // "vod" | "live"
    let title: String
    let subtitle: String?
    let artworkURL: String?
    var cameras: [MgtvCameraInfo]? = nil
    var showTitle: String? = nil
    var episodeTitle: String? = nil
    var showDescription: String? = nil
    var durationText: String? = nil
    var playlist: [MgtvEpisodeItem]? = nil
}
