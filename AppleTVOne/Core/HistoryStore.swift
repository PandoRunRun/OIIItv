import Foundation
import Combine

struct PlaybackHistoryItem: Codable, Identifiable, Hashable {
    var id: String { "\(kind)_\(targetId)" }
    let targetId: String
    let kind: String // "vod" | "live"
    let title: String
    let collectionId: String?
    let thumbnail: String?
    var watchedAt: Date
    var lastPositionSeconds: Double?
}

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    private static let storageKey = "playback_history_items_v1"
    private static let maxItems = 60

    @Published private(set) var items: [PlaybackHistoryItem] = []

    private init() {
        load()
    }

    func record(target: PlaybackTarget, collectionId: String? = nil, positionSeconds: Double? = nil) {
        let now = Date()
        var next = items
        if let idx = next.firstIndex(where: { $0.targetId == target.id && $0.kind == target.kind }) {
            let existing = next.remove(at: idx)
            let updated = PlaybackHistoryItem(
                targetId: target.id,
                kind: target.kind,
                title: target.title,
                collectionId: collectionId ?? existing.collectionId,
                thumbnail: target.artworkURL ?? existing.thumbnail,
                watchedAt: now,
                lastPositionSeconds: positionSeconds ?? existing.lastPositionSeconds
            )
            next.insert(updated, at: 0)
        } else {
            let entry = PlaybackHistoryItem(
                targetId: target.id,
                kind: target.kind,
                title: target.title,
                collectionId: collectionId,
                thumbnail: target.artworkURL,
                watchedAt: now,
                lastPositionSeconds: positionSeconds
            )
            next.insert(entry, at: 0)
        }

        if next.count > Self.maxItems {
            next = Array(next.prefix(Self.maxItems))
        }
        items = next
        save()
    }

    func remove(item: PlaybackHistoryItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearAll() {
        items = []
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([PlaybackHistoryItem].self, from: data) else {
            return
        }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}
