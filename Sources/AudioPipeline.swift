import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation

let researchRoot: URL = {
    if Bundle.main.object(forInfoDictionaryKey: "CloudIIIStandalone") as? Bool == true {
        return RuntimeSetup.root
    }
    if let configured = ProcessInfo.processInfo.environment["CLOUD_III_RESEARCH_ROOT"], !configured.isEmpty {
        return URL(fileURLWithPath: configured, isDirectory: true)
    }
    let adjacent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Research", isDirectory: true)
    // Prefer the runtime beside the app after moving the complete project.
    if FileManager.default.isExecutableFile(atPath: adjacent.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wine").path),
       FileManager.default.fileExists(atPath: adjacent.appendingPathComponent("Tools/dts-stream.exe").path) {
        return adjacent
    }
    if let configured = Bundle.main.object(forInfoDictionaryKey: "CloudIIIResearchRoot") as? String {
        return URL(fileURLWithPath: configured, isDirectory: true)
    }
    return adjacent
}()

struct AudioFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func propertyAddress(_ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func checkAudio(_ status: OSStatus, _ action: String) throws {
    if status != noErr { throw AudioFailure(message: "\(action)失败（\(status)）") }
}

func audioString(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = propertyAddress(selector)
    var value: CFString?
    var size = UInt32(MemoryLayout<CFString?>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
    }
    return status == noErr ? value as String? : nil
}

func defaultOutput() -> AudioObjectID {
    var address = propertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
    var id: AudioObjectID = 0
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return id
}

func selectDefaultOutput(_ id: AudioObjectID) throws {
    var address = propertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
    var value = id
    try checkAudio(AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                              0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value), "切换耳机输出")
}

struct HeadphoneDevice: Identifiable, Hashable {
    let id: AudioObjectID
    let name: String
    let uid: String
    enum Connection: Hashable {
        case cloudIII, analog, usb, bluetooth
    }
    let connection: Connection

    var isPrimary: Bool { connection == .cloudIII || connection == .analog }
    var title: String { connection == .analog ? "外接耳机（3.5 mm）" : name }
    var connectionLabel: String {
        switch connection {
        case .cloudIII: return "Cloud III USB 声卡"
        case .analog: return "Mac 3.5 mm 耳机口"
        case .usb: return "USB 音频"
        case .bluetooth: return "蓝牙音频"
        }
    }
}

private func audioUInt32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
    var address = propertyAddress(selector, scope)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
}

private func hasStereoOutput(_ id: AudioObjectID) -> Bool {
    var address = propertyAddress(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeOutput)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr,
          size >= MemoryLayout<AudioBufferList>.size else { return false }
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { buffer.deallocate() }
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer) == noErr else { return false }
    let outputs = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
    return outputs.reduce(0) { $0 + Int($1.mNumberChannels) } >= 2
}

func headphoneDevices() -> [HeadphoneDevice] {
    var address = propertyAddress(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard ids.withUnsafeMutableBytes({ AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!) }) == noErr else { return [] }
    let devices: [HeadphoneDevice] = ids.compactMap { id in
        guard let name = audioString(id, kAudioObjectPropertyName),
              let uid = audioString(id, kAudioDevicePropertyDeviceUID),
              let transport = audioUInt32(id, kAudioDevicePropertyTransportType),
              audioUInt32(id, kAudioDevicePropertyDeviceIsAlive) != 0,
              hasStereoOutput(id) else { return nil }
        if transport == kAudioDeviceTransportTypeUSB {
            let connection: HeadphoneDevice.Connection = name.localizedCaseInsensitiveContains("HyperX Cloud III") ? .cloudIII : .usb
            return HeadphoneDevice(id: id, name: name, uid: uid, connection: connection)
        }
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
            return HeadphoneDevice(id: id, name: name, uid: uid, connection: .bluetooth)
        }
        guard transport == kAudioDeviceTransportTypeBuiltIn else { return nil }
        let scope = kAudioDevicePropertyScopeOutput
        let jack = audioUInt32(id, kAudioDevicePropertyJackIsConnected, scope: scope)
        let source = audioUInt32(id, kAudioDevicePropertyDataSource, scope: scope)
        // Some Macs expose a distinct headphone device; others share one device
        // between speakers and the headphone jack and expose an active source.
        let dedicatedJack = uid == "BuiltInHeadphoneOutputDevice" || name == "External Headphones"
        let headphoneSource = source == 0x6864706E || source == 0x68647068 // 'hdpn' or 'hdph'
        guard jack != 0, dedicatedJack || headphoneSource || jack == 1 else { return nil }
        return HeadphoneDevice(id: id, name: name, uid: uid, connection: .analog)
    }
    return devices.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
}

private let captureCallback: AudioDeviceIOProc = { _, _, input, _, _, _, context in
    if let context { HSCapture(OpaquePointer(context), input) }
    return noErr
}

final class AudioPipeline {
    let input: OpaquePointer
    let output: OpaquePointer
    private var convertedInput: OpaquePointer?
    let preset: EffectPreset
    private var fx: OpaquePointer?
    private var protection: OutputProtection?
    private var reference: LevelReference?
    private var outputGain: Float = 1
    var levelReady: Bool { reference.map { HSLevelReady($0.pointer) != 0 } ?? false }
    @MainActor func spectrumLevels() -> [Float] {
        guard let protection, let spectrum = protection.spectrum else { return [] }
        // The EQ already applies its own level matching before this tap.
        return spectrum.read(gain: outputGain * pow(10, protection.compensation.globalGain / 20))
    }
    var bassVisualLevel: Double {
        let amplitude = Double(HSFXBassEnergy(fx) * outputGain)
        guard amplitude > 0.002 else { return 0 }
        return min(1, max(0, (20 * log10(amplitude) + 42) / 30))
    }
    func setEQ(_ gains: [Float], bypass: Bool) {
        guard preset == .equalizer, gains.count == 10, let fx else { return }
        HSFXSetEQ(fx, gains, bypass ? 1 : 0)
    }
    var matchingGainDB: Float { preset == .equalizer ? HSFXEQGainDB(fx) : protection?.compensation.globalGain ?? 0 }
    func setGain(_ gain: Float) { outputGain = gain; protection?.setGain(gain) }
    private var environmentNode: AVAudioEnvironmentNode?
    private var reverbNode: AVAudioUnitReverb?
    private var orbitTimer: Timer?
    private var sourceAngle: Float = 0
    func setAmount(_ value: Float) { if let fx { HSFXSetAmount(fx, value) } }
    func setAngle(_ degrees: Float) {
        sourceAngle = degrees
        guard preset == .surround, let source else { return }
        let radians = degrees * .pi / 180
        source.position = AVAudio3DPoint(x: sin(radians), y: 0, z: -cos(radians))
    }
    let device: HeadphoneDevice
    let engine = AVAudioEngine()
    let worker = Process()
    let inputPipe = Pipe()
    let outputPipe = Pipe()
    let errorPipe = Pipe()
    private var source: AVAudioSourceNode?
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var ioProc: AudioDeviceIOProcID?
    private var oldOutput: AudioObjectID = 0
    func inheritOutputHistory(from previous: AudioPipeline) {
        oldOutput = previous.oldOutput
        previous.oldOutput = 0
    }
    var sourcePosition: [Float] {
        guard let source else { return [] }
        return [source.position.x, source.position.y, source.position.z]
    }
    private var stopped = false
    private var startedCapture = false
    // Startup and UI state are coordinated on the main queue. Only the blocking
    // HAL setup runs on a worker while it owns the aggregate and callback IDs.
    private(set) static var captureStartPending = false
    private var startingCapture = false
    private var ready = false
    private var errorText = ""
    private var logData = Data()
    private var notification: NSObjectProtocol?
    private let errorLock = NSLock()
    var onReady: (() -> Void)?
    var onFailure: ((String) -> Void)?

    init(device: HeadphoneDevice, gain: Float, preset: EffectPreset = .dts) throws {
        guard let input = HSCreateQueue(), let output = HSCreateQueue() else {
            throw AudioFailure(message: "无法分配音频缓冲区")
        }
        self.input = input; self.output = output; self.device = device; self.preset = preset
        HSSetGain(output, 1)
        outputGain = gain
        guard let meter = LevelReference() else { throw AudioFailure(message: "无法分配响度缓冲区") }
        reference = meter
    }

    deinit {
        stop()
        HSDestroyQueue(input); HSDestroyQueue(output)
        if let convertedInput { HSDestroyQueue(convertedInput) }
        if let fx { HSFXDestroy(fx) }
    }

    func prepare() throws {
        guard preset != .dts || device.isPrimary else {
            throw AudioFailure(message: "DTS 空间仅用于飓风三。其他设备可以使用原生音效。")
        }
        if preset != .dts {
            guard let processor = HSFXCreate(Int32(preset.rawValue)) else { throw AudioFailure(message: "无法准备音效") }
            fx = processor
            try startCapture { [self] in
                startNativeThread()
                ready = true
                onReady?()
            }
            return
        }
        let wine = researchRoot.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wine")
        let workerName = "dts-stream.exe"
        let executable = RuntimeSetup.isStandalone
            ? Bundle.main.resourceURL!.appendingPathComponent(workerName)
            : researchRoot.appendingPathComponent("Tools/" + workerName)
        guard FileManager.default.isExecutableFile(atPath: wine.path), FileManager.default.fileExists(atPath: executable.path) else {
            throw AudioFailure(message: "运行环境尚未准备好，请先导入官方安装器")
        }
        worker.executableURL = wine
        worker.arguments = [executable.path]
        var environment = ProcessInfo.processInfo.environment
        environment["WINEPREFIX"] = researchRoot.appendingPathComponent("Tools/wine-prefix").path
        environment["WINEDEBUG"] = "-all"
        environment["WINEDLLOVERRIDES"] = "mscoree,mshtml="
        worker.environment = environment
        worker.standardInput = inputPipe
        worker.standardOutput = outputPipe
        worker.standardError = errorPipe
        errorPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else { return }
            self.consumeLog(data)
        }
        worker.terminationHandler = { [weak self] process in
            guard let self, HSIsRunning(self.input) else { return }
            DispatchQueue.main.async { self.onFailure?("音效处理已退出（\(process.terminationStatus)），已恢复原声") }
        }
        try worker.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self, !self.ready, !self.stopped else { return }
            self.onFailure?("音效准备超时，请关闭后重试")
        }
    }

    private func consumeLog(_ data: Data) {
        errorLock.lock()
        logData.append(data)
        if logData.count > 100_000 { logData.removeFirst(logData.count - 100_000) }
        errorText += String(decoding: data, as: UTF8.self)
        if errorText.count > 16_000 { errorText = String(errorText.suffix(16_000)) }
        let failure = errorText.contains("accepted=0") || errorText.contains("error=")
        let becameReady = !ready && errorText.contains("ready=1")
        if becameReady { ready = true }
        errorLock.unlock()
        if failure {
            DispatchQueue.main.async { [weak self] in self?.onFailure?("DTS 参数初始化失败，已恢复原声") }
        } else if becameReady {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.stopped else { return }
                do {
                    try self.startCapture { [self] in
                        self.startPipeThreads()
                        self.onReady?()
                    }
                } catch { self.onFailure?(error.localizedDescription) }
            }
        }
    }

    private func startNativeThread() {
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            var left = [Float](repeating: 0, count: 1024), right = [Float](repeating: 0, count: 1024)
            while HSIsRunning(input) {
                let available = left.withUnsafeMutableBufferPointer { l in
                    right.withUnsafeMutableBufferPointer { r in HSPopPlanar(convertedInput ?? input, l.baseAddress!, r.baseAddress!, 1024) }
                }
                if !available { usleep(500); continue }
                left.withUnsafeMutableBufferPointer { l in
                    right.withUnsafeMutableBufferPointer { r in
                        if let reference { HSLevelReference(reference.pointer, l.baseAddress!, r.baseAddress!, 1024) }
                        HSFXProcess(fx, l.baseAddress!, r.baseAddress!, 1024)
                        _ = HSPushPlanar(output, l.baseAddress!, r.baseAddress!, 1024)
                    }
                }
            }
        }
    }

    private func startPipeThreads() {
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            var l = [Float](repeating: 0, count: 1024)
            var r = l
            while HSIsRunning(input) {
                let available = l.withUnsafeMutableBufferPointer { left in
                    r.withUnsafeMutableBufferPointer { right in HSPopPlanar(convertedInput ?? input, left.baseAddress!, right.baseAddress!, 1024) }
                }
                if !available { usleep(1000); continue }
                if let reference {
                    l.withUnsafeBufferPointer { left in r.withUnsafeBufferPointer { right in
                        HSLevelReference(reference.pointer, left.baseAddress!, right.baseAddress!, 1024)
                    } }
                }
                do {
                    try l.withUnsafeBytes { try inputPipe.fileHandleForWriting.write(contentsOf: Data($0)) }
                    try r.withUnsafeBytes { try inputPipe.fileHandleForWriting.write(contentsOf: Data($0)) }
                } catch { break }
            }
        }
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            var framer = PlanarPCMFramer()
            do {
                while HSIsRunning(output) {
                    guard let data = try outputPipe.fileHandleForReading.read(upToCount: 8192), !data.isEmpty else { break }
                    framer.append(data) { left, right in
                        _ = HSPushPlanar(output, left, right, 1024)
                    }
                }
            } catch { }
            if HSIsRunning(output) {
                DispatchQueue.main.async { [weak self] in self?.onFailure?("音频通道已断开，已恢复原声") }
            }
        }
    }

    private func startCapture(onStarted: @escaping () -> Void) throws {
        guard !Self.captureStartPending else {
            throw AudioFailure(message: "系统仍在准备上一次音频采集，请稍后再试")
        }
        guard headphoneDevices().contains(device) else { throw AudioFailure(message: "耳机已断开") }
        oldOutput = defaultOutput()
        if oldOutput != device.id { try selectDefaultOutput(device.id) }
        // Open playback before translating our PID, so Core Audio has registered
        // this process and the tap can reliably exclude its own output.
        guard let unit = engine.outputNode.audioUnit else { throw AudioFailure(message: "无法打开耳机输出") }
        var outputID = device.id
        try checkAudio(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                            0, &outputID, UInt32(MemoryLayout<AudioObjectID>.size)), "连接耳机")
        let stereo = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        guard let reference else { throw AudioFailure(message: "响度匹配未准备好") }
        let protection = try OutputProtection(engine: engine, meter: reference, matchingEnabled: preset != .natural && preset != .equalizer)
        self.protection = protection
        protection.setGain(outputGain)
        let queue = output
        let binaural = preset.binaural
        let sourceFormat = binaural ? AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)! : stereo
        let node = AVAudioSourceNode(format: sourceFormat) { _, _, count, buffers in
            if binaural { HSRenderMono(queue, buffers, count) }
            else { HSRender(queue, buffers, count) }
            return noErr
        }
        source = node
        engine.attach(node)
        if binaural {
            let environment = AVAudioEnvironmentNode()
            environment.outputType = .headphones
            environment.distanceAttenuationParameters.rolloffFactor = 0
            environment.reverbParameters.enable = false
            engine.attach(environment)
            engine.connect(node, to: environment, format: sourceFormat)
            engine.connect(environment, to: protection.bus, format: stereo)
            node.renderingAlgorithm = .HRTFHQ
            node.position = AVAudio3DPoint(x: 0, y: 0, z: -1)
            environmentNode = environment
            setAngle(sourceAngle)
            if preset == .orbit {
                let began = Date()
                orbitTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                    guard let self, let source = self.source else { return }
                    let angle = Float(Date().timeIntervalSince(began)) * .pi / 10
                    source.position = AVAudio3DPoint(x: sin(angle), y: 0, z: -cos(angle))
                }
            }
        } else if preset == .cinema {
            let reverb = AVAudioUnitReverb()
            reverb.loadFactoryPreset(.mediumRoom)
            reverb.wetDryMix = 7
            engine.attach(reverb)
            engine.connect(node, to: reverb, format: stereo)
            engine.connect(reverb, to: protection.bus, format: stereo)
            reverbNode = reverb
        } else {
            engine.connect(node, to: protection.bus, format: stereo)
        }
        protection.startMatching()
        engine.prepare()
        try engine.start()
        var pid = getpid()
        var processID: AudioObjectID = 0
        var address = propertyAddress(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        try checkAudio(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                 UInt32(MemoryLayout<pid_t>.size), &pid, &size, &processID), "识别应用音频")
        guard processID != 0 else { throw AudioFailure(message: "无法排除应用自身音频，已停止以防回声") }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [processID])
        description.name = "Cloud III DTS System Audio"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try checkAudio(AudioHardwareCreateProcessTap(description, &tap), "获取系统音频")
        var format = AudioStreamBasicDescription()
        address = propertyAddress(kAudioTapPropertyFormat)
        size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try checkAudio(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "读取系统音频格式")
        guard format.mSampleRate.isFinite, (8_000...192_000).contains(format.mSampleRate),
              format.mFormatID == kAudioFormatLinearPCM,
              format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mChannelsPerFrame == 2 else {
            throw AudioFailure(message: "无法读取此输出格式，请在“音频 MIDI 设置”中选择双声道")
        }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Cloud III DTS Capture",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                             kAudioSubTapDriftCompensationKey: true]],
        ]
        let resampler = format.mSampleRate == 48000 ? nil : try CaptureResampler(sampleRate: format.mSampleRate)
        if resampler != nil {
            guard let queue = HSCreateQueue() else { throw AudioFailure(message: "无法分配采样率转换缓冲区") }
            convertedInput = queue
        }

        let aggregateSettings = settings as CFDictionary
        startingCapture = true
        Self.captureStartPending = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var deviceID: AudioObjectID = 0
            var callback: AudioDeviceIOProcID?
            var errorMessage: String?
            var didStart = false
            do {
                try checkAudio(AudioHardwareCreateAggregateDevice(aggregateSettings, &deviceID), "建立音频通道")
                if HSIsRunning(input) {
                    try checkAudio(AudioDeviceCreateIOProcID(deviceID, captureCallback, UnsafeMutableRawPointer(input), &callback), "建立音频读取")
                }
                if HSIsRunning(input), let callback {
                    try checkAudio(AudioDeviceStart(deviceID, callback), "开始系统音频处理")
                    didStart = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            let result = (deviceID: deviceID, callback: callback, started: didStart, error: errorMessage)
            DispatchQueue.main.async { [self] in
                aggregate = result.deviceID
                ioProc = result.callback
                startingCapture = false
                Self.captureStartPending = false
                startedCapture = result.started
                if stopped {
                    finishStop()
                    return
                }
                guard startedCapture else {
                    onFailure?(result.error ?? "系统音频采集未启动")
                    return
                }
                finishCaptureStart(resampler: resampler)
                onStarted()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.startingCapture, !self.stopped else { return }
            self.onFailure?("系统音频采集启动超时，请检查系统音频录制权限后重试")
        }
    }

    private func finishCaptureStart(resampler: CaptureResampler?) {
        if let resampler, let convertedInput {
            DispatchQueue.global(qos: .userInteractive).async { [self] in
                do {
                    while HSIsRunning(input) {
                        if try !resampler.convertAvailable(from: input, to: convertedInput) { usleep(500) }
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, !self.stopped else { return }
                        self.onFailure?("采样率转换失败，已恢复原声")
                    }
                }
            }
        }
        notification = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                               object: engine, queue: .main) { [weak self] _ in
            guard let self, self.startedCapture, !self.stopped else { return }
            self.onFailure?("输出设备发生变化，已恢复原声，请重新开启")
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        orbitTimer?.invalidate(); orbitTimer = nil
        HSSetRunning(input, false); HSSetRunning(output, false)
        // An outstanding AudioDeviceStart still owns the callback IDs.
        if !startingCapture { finishStop() }
    }

    private func finishStop() {
        if let notification { NotificationCenter.default.removeObserver(notification) }
        if aggregate != 0 {
            if let ioProc {
                if startedCapture { AudioDeviceStop(aggregate, ioProc) }
                AudioDeviceDestroyIOProcID(aggregate, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
        engine.stop()
        protection?.stop()
        if oldOutput != 0, oldOutput != device.id, defaultOutput() == device.id {
            try? selectDefaultOutput(oldOutput)
        }
        errorPipe.fileHandleForReading.readabilityHandler = nil
        try? inputPipe.fileHandleForWriting.close()
        try? outputPipe.fileHandleForReading.close()
        worker.terminationHandler = nil
        if worker.isRunning { worker.terminate() }
        if let environment = worker.environment,
           environment["WINEPREFIX"] == researchRoot.appendingPathComponent("Tools/wine-prefix").path {
            let server = Process()
            server.executableURL = researchRoot.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wineserver")
            server.arguments = ["-k"]
            server.environment = environment
            server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
            try? server.run()
        }
        errorLock.lock()
        let log = logData
        errorLock.unlock()
        try? log.write(to: researchRoot.appendingPathComponent("Evidence/app-worker.log"))
    }
}
