import Foundation

struct TuningLibrary: Codable {
    struct Profile: Codable, Identifiable {
        let name: String
        var gains: [Float]
        var id: String { name }
    }
    static let defaults = [
        Profile(name: "平直", gains: Array(repeating: 0, count: 10)),
        Profile(name: "贴耳人声", gains: [-1.5, -1, 0, 0.5, 1, 1.5, 2, 0.5, -1, -1]),
        Profile(name: "低频下潜", gains: [4, 3.5, 2, 0, -1, 0, 0.5, 1, 0.5, 0]),
        Profile(name: "明亮细节", gains: [0, 0.5, 0, -1, -0.5, 0, 1, 1.5, 2.5, 1.5])
    ]
    private static let key = "CloudIII.Tunings.v1"
    private(set) var saved: [Profile] = []
    private(set) var selected = defaults[0].name
    private(set) var gains = defaults[0].gains
    var profiles: [Profile] { Self.defaults + saved }
    var isCustom: Bool { saved.contains { $0.name == selected } }
    var modified: Bool { profiles.first { $0.name == selected }?.gains != gains }

    mutating func adjust(_ index: Int, _ db: Float) {
        guard gains.indices.contains(index), db.isFinite else { return }
        gains[index] = (max(-9, min(9, db)) * 2).rounded() / 2
    }
    mutating func select(_ name: String) {
        guard let profile = profiles.first(where: { $0.name == name }) else { return }
        selected = name
        gains = profile.gains
    }
    func available(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 28 && !profiles.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
    mutating func saveAs(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard available(trimmed) else { return }
        saved.append(Profile(name: trimmed, gains: gains))
        selected = trimmed
    }
    mutating func overwrite() {
        guard let index = saved.firstIndex(where: { $0.name == selected }) else { return }
        saved[index].gains = gains
    }
    mutating func deleteSelected() {
        guard isCustom else { return }
        let name = selected
        saved.removeAll { $0.name == name }
        selected = Self.defaults[0].name // keep the current sound until the user changes it
    }
    func persist(in store: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { store.set(data, forKey: Self.key) }
    }
    static func load(from store: UserDefaults = .standard) -> Self {
        guard let data = store.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.profiles.contains(where: { $0.name == value.selected }),
              Set(value.profiles.map(\.name)).count == value.profiles.count,
              ([value.gains] + value.saved.map(\.gains)).allSatisfy({ gains in
                  gains.count == 10 && gains.allSatisfy { $0.isFinite && abs($0) <= 9 }
              }) else { return Self() }
        return value
    }
}
