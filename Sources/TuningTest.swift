import Foundation

@main enum TuningTest {
    static func main() {
        let domain = "EQTests." + UUID().uuidString
        let store = UserDefaults(suiteName: domain)!
        defer { store.removePersistentDomain(forName: domain) }
        var library = TuningLibrary.load(from: store)
        library.adjust(2, 10)
        library.adjust(3, -1.6)
        library.adjust(5, .nan)
        library.saveAs("  自用  ")
        library.saveAs("自用")
        library.saveAs("  ")
        precondition(library.saved.count == 1 && !library.modified)
        library.adjust(2, -5)
        library.persist(in: store)
        var restored = TuningLibrary.load(from: store)
        precondition(restored.modified && restored.gains[2] == -5)
        restored.select("自用")
        precondition(restored.gains[2] == 9 && restored.gains[3] == -1.5 && restored.gains[5] == 0)
        restored.adjust(0, 2)
        restored.overwrite()
        restored.select("平直")
        restored.select("自用")
        precondition(restored.gains[0] == 2)
        restored.deleteSelected()
        precondition(restored.saved.isEmpty && restored.gains[0] == 2)
        print("EQ library: save, restore, update, delete, duplicate and invalid values passed")
    }
}
