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

// MARK: - Live Directory (Music TV + Radio)

struct LiveDirectoryResponse: Decodable {
    let tvChannels: [MusicTvChannelItem]
    let radioGroups: [RadioStationGroup]
}

struct MusicTvChannelItem: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String?
    let streamUrl: String
    let artworkUrl: String
    var localAssetName: String? = nil
}

struct RadioStationGroup: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let stations: [RadioStationItem]
}

struct RadioStationItem: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String?
    let streamUrl: String
    let artworkUrl: String
    let nowPlayingEndpoint: String?
}

struct RadioNowPlayingResponse: Decodable {
    let status: String
    let title: String?
    let artist: String?
    let artworkUrl: String?
}

enum LiveDirectoryDefaults {
    static let tvChannels: [MusicTvChannelItem] = [
        MusicTvChannelItem(
            id: "tv.apple_music_tv",
            name: "Apple Music TV",
            subtitle: "全天候音乐视频直播",
            streamUrl: "https://chinamobile.bilibili.li/p/875f8b63-fea9-5492-ad96-1f1dbe21f888",
            artworkUrl: "https://applemusic.one/tv/apple_music_tv.jpg",
            localAssetName: "tv_apple_music_tv"
        ),
        MusicTvChannelItem(
            id: "tv.mtv_biggest_pop",
            name: "MTV Biggest Pop",
            subtitle: "全球流行热单",
            streamUrl: "https://chinamobile.bilibili.li/p/57db0d31-28d7-52f3-a778-aaa05ab047a1",
            artworkUrl: "https://applemusic.one/tv/mtv_biggest_pop.jpg",
            localAssetName: "tv_mtv_biggest_pop"
        ),
        MusicTvChannelItem(
            id: "tv.mtv_spankin_new",
            name: "MTV Spankin' New",
            subtitle: "最新首发 MV",
            streamUrl: "https://chinamobile.bilibili.li/p/d1b0d264-0e55-585d-8e63-8f163d8230db",
            artworkUrl: "https://applemusic.one/tv/mtv_spankin_new.jpg",
            localAssetName: "tv_mtv_spankin_new"
        ),
        MusicTvChannelItem(
            id: "tv.vevo_pop",
            name: "Vevo Pop",
            subtitle: "流行音乐现场与 MV",
            streamUrl: "https://chinamobile.bilibili.li/p/932bd583-f9dc-5194-ac8c-ab0aeb78e466",
            artworkUrl: "https://applemusic.one/tv/vevo_pop.jpg",
            localAssetName: "tv_vevo_pop"
        ),
        MusicTvChannelItem(
            id: "tv.vevo_rock",
            name: "Vevo Rock",
            subtitle: "经典与现代摇滚",
            streamUrl: "https://chinamobile.bilibili.li/p/a6129503-4388-5d76-976c-b3081163fdba",
            artworkUrl: "https://applemusic.one/tv/vevo_rock.jpg",
            localAssetName: "tv_vevo_rock"
        ),
        MusicTvChannelItem(
            id: "tv.vevo_2k",
            name: "Vevo 2K",
            subtitle: "千禧年代金曲",
            streamUrl: "https://chinamobile.bilibili.li/p/1b3206da-28ee-51a1-9dee-fb02b9f0e9a2",
            artworkUrl: "https://applemusic.one/tv/vevo_2k.jpg",
            localAssetName: "tv_vevo_2k"
        ),
    ]

    static let radioGroups: [RadioStationGroup] = [
        RadioStationGroup(
            id: "apple_music",
            title: "Apple Music 广播",
            stations: [
                RadioStationItem(id: "ra.978194965", name: "Apple Music 1", subtitle: "全球音乐社群的首选地。", streamUrl: "https://chinamobile.bilibili.li/p/449baf37-e94d-51c0-aa31-7c019d1a7d0a", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/fd/45/5b/fd455ba0-4a4d-854b-fc65-6d48f70be2f4/7da7d278-56c7-42a7-a801-d2193b71770a.png/800x800sr.jpg", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.1498155548", name: "Apple Music Hits", subtitle: "时代的背景音乐。重温经典。", streamUrl: "https://chinamobile.bilibili.li/p/e6bcfeee-8158-5d7a-af72-b3c668deb3ec", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/27/b7/ec/27b7eca8-5bb2-3c46-ca1e-be2877a3cc91/feb0dc99-412b-4688-b8d6-c0fa07059558.png/800x800sr.jpg", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.1498157166", name: "Apple Music Country", subtitle: "乡村音乐大本营。热门与传奇。", streamUrl: "https://chinamobile.bilibili.li/p/81dd61af-0030-533a-beeb-aadb224f5229", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/03/d7/3f/03d73f57-a05e-5da8-54de-1362a2f6e94c/46714416-3d53-41cf-8600-10fae38a34ab.png/800x800sr.jpg", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.1740613864", name: "Apple Música Uno", subtitle: "拉丁音乐的脉搏。现场真实律动。", streamUrl: "https://chinamobile.bilibili.li/p/089d5e94-f0ab-5840-bf72-18ba610619d2", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features211/v4/2d/23/6c/2d236c8e-2fe6-0366-e003-0973ce8b5a03/f576858e-5f68-4335-ab48-0d1665764b7a.png/800x800sr.jpg", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.1740613859", name: "Apple Music Club", subtitle: "电子、舞曲与俱乐部文化的精选推荐。", streamUrl: "https://chinamobile.bilibili.li/p/682c383b-6227-5d4e-ae9f-cdc1e2001ad9", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/84/36/c1/8436c185-7327-b5da-61f1-9a702b2880f2/b1a77fc4-7bb0-4c45-82b7-9abba33d1bdd.png/800x800sr.jpg", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.1740614260", name: "Apple Music Chill", subtitle: "轻松悠闲的旋律与慢节奏律动。", streamUrl: "https://chinamobile.bilibili.li/p/a4a14b65-cfcd-53e9-8557-30d06ed0d5f9", artworkUrl: "https://is1-ssl.mzstatic.com/image/thumb/Features221/v4/f6/17/60/f617605a-53e3-9ac0-c746-dc4adbfd046a/318b5134-8b1f-4d42-b022-ad61770c782c.png/800x800sr.jpg", nowPlayingEndpoint: nil),
            ]
        ),
        RadioStationGroup(
            id: "chinese",
            title: "华语电台",
            stations: [
                RadioStationItem(id: "ra.oiiiradio", name: "OIII Radio", subtitle: "24小时不间断流行音乐电台", streamUrl: "https://chinamobile.bilibili.li/p/a223491a-92cd-59e5-bc96-c37a3fc1af19", artworkUrl: "https://applemusic.one/radio/oiiiradio.png", nowPlayingEndpoint: "https://applemusic.one/api/radio/current"),
                RadioStationItem(id: "ra.hitfm1077", name: "HIT FM", subtitle: "台北 FM107.7", streamUrl: "https://chinamobile.bilibili.li/p/fa01aba9-8775-5388-bfa8-59abb7584bde", artworkUrl: "https://applemusic.one/radio/hitfm1077.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.uforadio", name: "飛碟聯播網", subtitle: "台北 FM92.1", streamUrl: "https://chinamobile.bilibili.li/p/2ff9ff89-06e4-53bc-b929-a7d984f0ec80", artworkUrl: "https://applemusic.one/radio/uforadio.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.myfm", name: "MY FM", subtitle: "吉隆坡 FM101.8", streamUrl: "https://chinamobile.bilibili.li/p/323d96dc-c178-5234-8458-383acd3d7f62", artworkUrl: "https://applemusic.one/radio/myfm.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.ufm1003", name: "UFM", subtitle: "新加坡 FM100.3", streamUrl: "https://chinamobile.bilibili.li/p/f46545c1-0dbe-5355-abe7-7580be8219b3", artworkUrl: "https://applemusic.one/radio/ufm1003.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.yes933", name: "YES FM", subtitle: "新加坡 FM93.3", streamUrl: "https://chinamobile.bilibili.li/p/746e3640-a105-5424-8c5f-c3fc63691566", artworkUrl: "https://applemusic.one/radio/yes933.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.hk903", name: "叱咤903", subtitle: "香港 FM90.3", streamUrl: "https://chinamobile.bilibili.li/p/a21dd9a0-0f3c-56c4-b33f-6016b65cd959", artworkUrl: "https://applemusic.one/radio/hk903.png", nowPlayingEndpoint: nil),
            ]
        ),
        RadioStationGroup(
            id: "bbc",
            title: "BBC 电台",
            stations: [
                RadioStationItem(id: "ra.bbc_world_service", name: "BBC World Service", subtitle: "全球新闻与独家视角", streamUrl: "https://chinamobile.bilibili.li/p/a9ac18fd-7f87-573d-a9cd-6e00742f3732", artworkUrl: "https://applemusic.one/radio/bbc_world_service.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_1", name: "BBC Radio 1", subtitle: "前沿流行爆款与动感节奏", streamUrl: "https://chinamobile.bilibili.li/p/b48a07cb-1d1c-5204-8602-dba2c0f617f8", artworkUrl: "https://applemusic.one/radio/bbc_radio_1.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_2", name: "BBC Radio 2", subtitle: "金牌 DJ 精选好歌", streamUrl: "https://chinamobile.bilibili.li/p/48e1c13b-aa86-5860-96bb-56c4a3a3558d", artworkUrl: "https://applemusic.one/radio/bbc_radio_2.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_3", name: "BBC Radio 3", subtitle: "探索古典音乐之旅", streamUrl: "https://chinamobile.bilibili.li/p/55eef697-9e14-5bf9-9071-f2584d2281c4", artworkUrl: "https://applemusic.one/radio/bbc_radio_3.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_4", name: "BBC Radio 4", subtitle: "深度言论广播", streamUrl: "https://chinamobile.bilibili.li/p/41c466f3-9d55-5dcc-8079-c22bdfbd3c58", artworkUrl: "https://applemusic.one/radio/bbc_radio_4.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_5", name: "BBC Radio 5 Live", subtitle: "突发新闻与体育赛事", streamUrl: "https://chinamobile.bilibili.li/p/200eef1b-8e0a-565e-9585-ce4bcf2e42f4", artworkUrl: "https://applemusic.one/radio/bbc_radio_5.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_6", name: "BBC Radio 6 Music", subtitle: "先锋独立音乐", streamUrl: "https://chinamobile.bilibili.li/p/c19a528e-b9e6-5c8f-b6c2-a89bb840a529", artworkUrl: "https://applemusic.one/radio/bbc_radio_6.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_1xtra", name: "BBC Radio 1Xtra", subtitle: "黑人音乐与潮流文化", streamUrl: "https://chinamobile.bilibili.li/p/262c25b2-92db-52e7-bb46-5557651db7b0", artworkUrl: "https://applemusic.one/radio/bbc_radio_1xtra.png", nowPlayingEndpoint: nil),
                RadioStationItem(id: "ra.bbc_radio_4extra", name: "BBC Radio 4 Extra", subtitle: "经典广播档案宝库", streamUrl: "https://chinamobile.bilibili.li/p/74161435-2c39-5662-939b-134a836e0737", artworkUrl: "https://applemusic.one/radio/bbc_radio_4extra.png", nowPlayingEndpoint: nil),
            ]
        ),
    ]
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
    var directStreamURL: String? = nil
    var tvChannels: [MusicTvChannelItem]? = nil
}
