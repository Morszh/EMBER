import Foundation

enum RepeatMode: String, Codable, CaseIterable {
    case off, all, one
    var symbol: String { self == .one ? "repeat.1" : "repeat" }
    var next: RepeatMode { switch self { case .off: return .all; case .all: return .one; case .one: return .off } }
}

struct PlayQueue {
    private(set) var ids: [UUID] = []
    private(set) var index = 0
    var current: UUID? { ids.indices.contains(index) ? ids[index] : nil }
    mutating func reset(_ tracks: [UUID], selected: UUID, shuffle: Bool) {
        let unique = tracks.reduce(into: [UUID]()) { if !$0.contains($1) { $0.append($1) } }
        if shuffle && unique.contains(selected) {
            ids = [selected] + unique.filter { $0 != selected }.shuffled(); index = 0
        } else { ids = unique; index = ids.firstIndex(of: selected) ?? 0 }
    }
    mutating func advance(mode: RepeatMode, automatic: Bool) -> UUID? {
        guard !ids.isEmpty else { return nil }
        if automatic && mode == .one { return current }
        if index + 1 < ids.count { index += 1; return current }
        if mode == .all { index = 0; return current }
        return nil
    }
    mutating func previous() -> UUID? {
        guard !ids.isEmpty else { return nil }
        index = max(0, index - 1); return current
    }
}
