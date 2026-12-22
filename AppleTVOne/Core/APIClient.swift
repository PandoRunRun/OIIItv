import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized
    case httpError(status: Int, code: String?)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "接口地址无效"
        case .unauthorized:
            return "登录已过期，请重新扫码"
        case .httpError(let status, let code):
            switch code {
            case "insufficient_balance": return "能量余额不足"
            case "paid_content_blocked": return "该内容需单片付费"
            case "video_not_found": return "片源不存在或已下架"
            case "auth_expired": return "上游凭证已过期"
            case "live_not_started": return "直播尚未开始"
            case "live_ended": return "直播已结束"
            case "live_offline": return "当前暂无直播流"
            default: return "请求失败 (\(status))"
            }
        case .decodingError:
            return "数据解析失败"
        }
    }
}

final class APIClient {
    static let shared = APIClient()

    // Base URL defaults to production; can be overridden via UserDefaults for local dev.
    var baseURL: String {
        get {
            let stored = UserDefaults.standard.string(forKey: "api_base_url")?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            return "https://applemusic.one"
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "api_base_url")
        }
    }

    /// Direct CDN header matching Mango OTT playback expectations
    static let cdnPlaybackHeaders: [String: String] = [
        "User-Agent": "AptvPlayer/1.5.4",
    ]

    private let session: URLSession
    private let decoder: JSONDecoder

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
        self.decoder = JSONDecoder()
    }

    private func buildRequest(path: String, method: String = "GET", body: Data? = nil, cookieHeader: String? = nil) throws -> URLRequest {
        guard let url = URL(string: "\(baseURL)\(path)") else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("AppleTV-tvOS/1.0", forHTTPHeaderField: "User-Agent")

        if let cookieHeader, !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.httpError(status: -1, code: nil)
        }
        if http.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            let errObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let code = errObj?["error"] as? String
            throw APIError.httpError(status: http.statusCode, code: code)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingError
        }
    }

    // MARK: - Auth Endpoints

    func createTvLoginCode() async throws -> TvLoginCodeResponse {
        let req = try buildRequest(path: "/api/auth/tv/code", method: "POST")
        return try await perform(req)
    }

    func pollTvLoginCode(deviceCode: String) async throws -> TvPollResponse {
        let data = try JSONEncoder().encode(["deviceCode": deviceCode])
        let req = try buildRequest(path: "/api/auth/tv/poll", method: "POST", body: data)
        return try await perform(req)
    }

    func checkSession(cookieHeader: String) async throws -> AuthSessionResponse {
        let req = try buildRequest(path: "/api/auth/session", cookieHeader: cookieHeader)
        return try await perform(req)
    }

    // MARK: - MGTV Catalog Endpoints

    func fetchHome() async throws -> [MgtvHomeSection] {
        let req = try buildRequest(path: "/api/mgtv/home")
        let res: MgtvHomeResponse = try await perform(req)
        return res.sections
    }

    func search(query: String) async throws -> MgtvSearchResponse {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let req = try buildRequest(path: "/api/mgtv/search?q=\(encoded)")
        return try await perform(req)
    }

    func fetchEpisodes(collectionId: String, page: Int = 1) async throws -> MgtvEpisodesResponse {
        let encoded = collectionId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? collectionId
        let req = try buildRequest(path: "/api/mgtv/episodes?collectionId=\(encoded)&page=\(page)")
        return try await perform(req)
    }

    func fetchLiveChannels() async throws -> [MgtvLiveChannel] {
        let req = try buildRequest(path: "/api/mgtv/live")
        let res: MgtvLiveResponse = try await perform(req)
        return res.channels
    }

    func fetchLiveEvents(includeUpcoming: Bool = true, forceRefresh: Bool = false) async throws -> [MgtvLiveEvent] {
        var queryItems: [String] = []
        if includeUpcoming { queryItems.append("upcoming=1") }
        if forceRefresh { queryItems.append("refresh=1") }
        let suffix = queryItems.isEmpty ? "" : "?" + queryItems.joined(separator: "&")
        let req = try buildRequest(path: "/api/mgtv/live/events\(suffix)")
        let res: MgtvLiveEventsResponse = try await perform(req)
        return res.events ?? []
    }

    func fetchLiveDirectory() async -> LiveDirectoryResponse {
        do {
            let req = try buildRequest(path: "/api/live/directory")
            let res: LiveDirectoryResponse = try await perform(req)
            // Keep bundled local 16:9 covers attached when IDs match
            let localMap = Dictionary(uniqueKeysWithValues: LiveDirectoryDefaults.tvChannels.compactMap { ch in
                ch.localAssetName.map { (ch.id, $0) }
            })
            let mergedTV = res.tvChannels.map { ch -> MusicTvChannelItem in
                var copy = ch
                if copy.localAssetName == nil { copy.localAssetName = localMap[ch.id] }
                return copy
            }
            return LiveDirectoryResponse(
                tvChannels: mergedTV.isEmpty ? LiveDirectoryDefaults.tvChannels : mergedTV,
                radioGroups: res.radioGroups.isEmpty ? LiveDirectoryDefaults.radioGroups : res.radioGroups
            )
        } catch {
            return LiveDirectoryResponse(
                tvChannels: LiveDirectoryDefaults.tvChannels,
                radioGroups: LiveDirectoryDefaults.radioGroups
            )
        }
    }

    func fetchRadioNowPlaying(endpoint: String) async -> RadioNowPlayingResponse? {
        let sep = endpoint.contains("?") ? "&" : "?"
        let busted = "\(endpoint)\(sep)_=\(Int(Date().timeIntervalSince1970 * 1000))"
        guard let url = URL(string: busted) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 8)
        req.setValue("no-cache, no-store, must-revalidate", forHTTPHeaderField: "Cache-Control")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return try? decoder.decode(RadioNowPlayingResponse.self, from: data)
    }

    func resolvePlayback(kind: String, id: String, title: String, cookieHeader: String) async throws -> MgtvResolveResponse {
        let payload = MgtvResolveRequest(kind: kind, id: id, title: title)
        let data = try JSONEncoder().encode(payload)
        let req = try buildRequest(path: "/api/mgtv/resolve", method: "POST", body: data, cookieHeader: cookieHeader)
        return try await perform(req)
    }

    func refund(sessionId: String, cookieHeader: String) async {
        guard !sessionId.isEmpty, !sessionId.hasPrefix("free-") else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["sessionId": sessionId])
        guard let req = try? buildRequest(path: "/api/mgtv/refund", method: "POST", body: body, cookieHeader: cookieHeader) else { return }
        _ = try? await session.data(for: req)
    }
}
