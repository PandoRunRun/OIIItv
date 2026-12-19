import Foundation
import Combine

@MainActor
final class AuthStore: ObservableObject {
    private static let cookieNameKey = "tv_session_cookie_name"
    private static let cookieValueKey = "tv_session_cookie_value"
    private static let userKey = "tv_session_user"

    @Published private(set) var isAuthenticated: Bool = false
    @Published private(set) var currentUser: TvUser?
    @Published private(set) var isCheckingSession: Bool = true
    @Published var preferredEngine: PlayerEngineType {
        didSet {
            UserDefaults.standard.set(preferredEngine.rawValue, forKey: "preferred_player_engine")
        }
    }

    var cookieHeader: String? {
        guard let name = KeychainStore.load(forKey: Self.cookieNameKey),
              let value = KeychainStore.load(forKey: Self.cookieValueKey) else {
            return nil
        }
        return "\(name)=\(value)"
    }

    init() {
        let savedEngine = UserDefaults.standard.string(forKey: "preferred_player_engine") ?? PlayerEngineType.native.rawValue
        self.preferredEngine = PlayerEngineType(rawValue: savedEngine) ?? .native

        if let rawUser = KeychainStore.load(forKey: Self.userKey),
           let data = rawUser.data(using: .utf8),
           let user = try? JSONDecoder().decode(TvUser.self, from: data) {
            self.currentUser = user
        }
        self.isAuthenticated = (cookieHeader != nil)
    }

    func validateSessionOnLaunch() async {
        defer { isCheckingSession = false }
        guard let cookie = cookieHeader else {
            isAuthenticated = false
            return
        }
        do {
            let res = try await APIClient.shared.checkSession(cookieHeader: cookie)
            if res.authenticated, let userId = res.userId {
                let user = TvUser(userId: userId, email: res.email, role: res.role)
                currentUser = user
                persistUser(user)
                isAuthenticated = true
            } else {
                signOut()
            }
        } catch {
            // Keep existing token if offline/network hiccup
        }
    }

    func saveSession(cookieName: String, cookieValue: String, user: TvUser) {
        KeychainStore.save(cookieName, forKey: Self.cookieNameKey)
        KeychainStore.save(cookieValue, forKey: Self.cookieValueKey)
        persistUser(user)
        currentUser = user
        isAuthenticated = true
    }

    func signOut() {
        KeychainStore.delete(forKey: Self.cookieNameKey)
        KeychainStore.delete(forKey: Self.cookieValueKey)
        KeychainStore.delete(forKey: Self.userKey)
        currentUser = nil
        isAuthenticated = false
    }

    private func persistUser(_ user: TvUser) {
        if let data = try? JSONEncoder().encode(user),
           let str = String(data: data, encoding: .utf8) {
            KeychainStore.save(str, forKey: Self.userKey)
        }
    }
}
