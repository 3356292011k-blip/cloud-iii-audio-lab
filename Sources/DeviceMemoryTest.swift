import Foundation

@main enum DeviceMemoryTest {
    @MainActor static func main() {
        let domain = "OutputTests." + UUID().uuidString
        let store = UserDefaults(suiteName: domain)!
        defer { store.removePersistentDomain(forName: domain) }
        let memory = DeviceMemory(store: store)
        memory.showOthers = true
        var legacy = TuningLibrary()
        legacy.adjust(0, 2)
        legacy.saveAs("原方案")
        legacy.adjust(0, 3.5)
        legacy.persist(in: store)
        let a = HeadphoneDevice(id: 20, name: "Same", uid: "usb:a", connection: .cloudIII)
        let b = HeadphoneDevice(id: 30, name: "Same", uid: "bt:b", connection: .bluetooth)
        let jack = HeadphoneDevice(id: 40, name: "Analog", uid: "jack", connection: .analog)
        let all = [a, b, jack]
        let controller = AudioController(store: store, outputs: all, systemID: a.id)
        precondition(controller.selectedDevice == a && controller.tuning.gains[0] == 3.5 && controller.tuning.modified)
        controller.preset = .equalizer
        controller.tuning.adjust(1, -4.5)
        controller.tuning.saveAs("我的")
        controller.tuning.adjust(1, 2.5)
        controller.comparingOriginal = true
        controller.amount = 0.38
        controller.angle = -45
        controller.gain = 0.33
        controller.selectOutput(b.id)
        precondition(controller.preset == .natural && controller.tuning.selected == "平直")
        precondition(controller.tuning.saved.count == 1 && !controller.comparingOriginal)
        controller.preset = .surround
        controller.angle = 95
        controller.amount = 0.88
        controller.tuning.adjust(1, 8)
        controller.tuning.saveAs("我的")
        controller.reconcile(all, systemID: a.id)
        precondition(controller.selectedDevice == b)
        let reopened = AudioController(store: store, outputs: all, systemID: a.id)
        precondition(reopened.selectedDevice == b && reopened.preset == .surround)
        controller.selectOutput(a.id)
        precondition(controller.tuning.selected == "我的" && controller.tuning.modified)
        precondition(controller.tuning.gains[1] == 2.5 && controller.amount == 0.38 && controller.angle == -45)
        precondition(controller.comparingOriginal && controller.preset == .equalizer && controller.gain == 0.33)
        controller.reconcile(all, systemID: b.id)
        precondition(controller.selectedDevice == b && controller.angle == 95 && controller.tuning.gains[1] == 8)
        controller.reconcile([], systemID: 0)
        precondition(controller.selectedDevice == nil)
        let reconnect = HeadphoneDevice(id: a.id, name: "New name", uid: b.uid, connection: .bluetooth)
        controller.reconcile([reconnect], systemID: reconnect.id)
        precondition(controller.preset == .surround && controller.amount == 0.88)
        controller.reconcile([a], systemID: a.id)
        precondition(controller.preset == .equalizer && controller.tuning.gains[1] == 2.5)
        controller.reconcile(all, systemID: jack.id)
        controller.preset = .subBass
        controller.addJack(" 入耳 ")
        controller.addJack("入耳")
        controller.addJack(" ")
        precondition(controller.jack.names.count == 2 && controller.preset == .natural)
        controller.preset = .music
        controller.tuning.adjust(8, -3)
        let restart = AudioController(store: store, outputs: all, systemID: jack.id)
        precondition(restart.outputTitle == "入耳" && restart.preset == .music && restart.tuning.gains[8] == -3)
        restart.selectJack(0)
        precondition(restart.preset == .subBass && restart.tuning.gains[8] == 0)
        restart.selectOutput(a.id)
        precondition(restart.preset == .equalizer && restart.tuning.gains[1] == 2.5)
        restart.tuning.select("我的")
        precondition(restart.tuning.gains[1] == -4.5)
        restart.selectOutput(b.id)
        precondition(restart.tuning.gains[1] == 8 && restart.angle == 95)
        restart.preset = .dts
        restart.selectOutput(a.id)
        restart.selectOutput(b.id)
        precondition(restart.preset == .surround)
        restart.preparing = true
        restart.selectOutput(a.id)
        precondition(restart.selectedDevice == b)
        restart.preparing = false
        precondition(!restart.active && TuningLibrary.load(from: store).gains[0] == 3.5)
        print("Device memory: legacy migration, duplicate names, drafts, independent EQ, route changes, ID reuse, analog profiles and restart passed")
    }
}
