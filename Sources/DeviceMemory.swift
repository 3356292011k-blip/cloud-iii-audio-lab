import Foundation
import CryptoKit

/// One independent snapshot per Core Audio UID. Object IDs can change on
/// reconnect or be reused for a different device, so never persist them.
struct DeviceMemory {
    struct Sound: Codable {
        var preset: EffectPreset = .natural
        var amount: Float = 0.65
        var angle: Float = 0
        var tuning = TuningLibrary()
        var comparingOriginal = false
    }
    struct Jack: Codable {
        var names = ["默认耳机"]
        var selected = 0
        func accepts(_ name: String) -> Bool {
            !name.isEmpty && name.count <= 24 && !names.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
        }
    }

    let store: UserDefaults
    private let prefix = "CloudIII.Devices.v1."
    var showOthers: Bool {
        get { store.bool(forKey: prefix + "others") }
        nonmutating set { store.set(newValue, forKey: prefix + "others") }
    }
    var lastOutput: String? {
        get { store.string(forKey: prefix + "output") }
        nonmutating set { store.set(newValue, forKey: prefix + "output") }
    }
    var lastSystem: String? {
        get { store.string(forKey: prefix + "system") }
        nonmutating set { store.set(newValue, forKey: prefix + "system") }
    }
    static func identifier(_ uid: String) -> String {
        SHA256.hash(data: Data(uid.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func jack(for key: String) -> Jack {
        guard let data = store.data(forKey: prefix + "jack." + key),
              let jack = try? JSONDecoder().decode(Jack.self, from: data),
              jack.names.indices.contains(jack.selected) else { return Jack() }
        return jack
    }
    func saveJack(_ jack: Jack, for key: String) {
        store.set(try? JSONEncoder().encode(jack), forKey: prefix + "jack." + key)
    }
    func load(_ key: String) -> Sound {
        if let data = store.data(forKey: prefix + "sound." + key),
           let value = try? JSONDecoder().decode(Sound.self, from: data),
           value.tuning.valid, (0...1).contains(value.amount), (-180...180).contains(value.angle) {
            return value
        }
        // Import the pre-upgrade library by value. Subsequent edits never
        // propagate to another device. Only the first output inherits the draft.
        var library = TuningLibrary.load(from: store)
        if store.bool(forKey: prefix + "migrated") { library.select(TuningLibrary.defaults[0].name) }
        let initial = Sound(tuning: library)
        save(initial, for: key)
        store.set(true, forKey: prefix + "migrated")
        return initial
    }
    func save(_ sound: Sound, for key: String) {
        guard let data = try? JSONEncoder().encode(sound) else { return }
        store.set(data, forKey: prefix + "sound." + key)
    }
}
