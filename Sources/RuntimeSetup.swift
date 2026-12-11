import Foundation
import AppKit
import CryptoKit

// Public downloads contain our bridge and setup code only. Each user supplies
// the original installer; third-party runtime files remain on their own Mac.
enum RuntimeSetup {
    static let isStandalone = Bundle.main.object(forInfoDictionaryKey: "CloudIIIStandalone") as? Bool == true
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cloud III Audio Lab/Runtime-v1", isDirectory: true)
        for directory in ["Evidence", "Tools", "Outputs"] {
            try? FileManager.default.createDirectory(at: base.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        return base
    }
    static var isReady: Bool { ready(at: root) }
    static func ready(at root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent("ready-v1").path)
        && FileManager.default.isExecutableFile(atPath: root.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wine").path)
        && FileManager.default.fileExists(atPath: root.appendingPathComponent("Tools/dts-stream.exe").path)
        && FileManager.default.fileExists(atPath: root.appendingPathComponent("Extracted/DTS/AudioDTS/dtstech64.dll").path)
        && FileManager.default.fileExists(atPath: root.appendingPathComponent("Tools/wine-prefix/drive_c/windows/system32/kernel32.dll").path)
    }
    static func failure(_ message: String) -> NSError {
        NSError(domain: "CloudIIIRuntime", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func verify(_ url: URL, _ hash: String) throws {
        guard digest(try Data(contentsOf: url, options: .mappedIfSafe)) == hash else {
            throw failure("文件版本或 SHA-256 不匹配，请使用指定版本的官方文件")
        }
    }
    static func run(_ executable: String, _ arguments: [String], output: URL? = nil, environment: [String: String]? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        var handle: FileHandle?
        if let output {
            FileManager.default.createFile(atPath: output.path, contents: nil)
            handle = try FileHandle(forWritingTo: output)
            process.standardOutput = handle
        } else { process.standardOutput = FileHandle.nullDevice }
        process.standardError = FileHandle.nullDevice
        defer { try? handle?.close() }
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw failure("准备工具执行失败（\(process.terminationStatus)），请检查网络或安装文件后重试") }
    }
    struct Reader {
        let data: Data
        var offset = 0
        mutating func bytes(_ count: Int) throws -> Data {
            guard count >= 0, offset >= 0, offset <= data.count, count <= data.count - offset else { throw failure("安装器数据不完整") }
            defer { offset += count }
            return data.subdata(in: offset..<offset+count)
        }
        mutating func number(_ width: Int = 4) throws -> Int {
            let bytes = try self.bytes(width)
            return bytes.enumerated().reduce(0) { $0 | (Int($1.element) << ($1.offset * 8)) }
        }
        mutating func seven() throws -> Int {
            var value = 0
            for shift in stride(from: 0, to: 35, by: 7) {
                let byte = try number(1); value |= (byte & 127) << shift
                if byte < 128 { return value }
            }
            throw failure("无效资源长度")
        }
        mutating func string(_ encoding: String.Encoding = .utf8) throws -> String {
            let count = try seven()
            guard let text = String(data: try bytes(count), encoding: encoding) else { throw failure("无效资源名称") }
            return text
        }
    }
    static func setupPayload(_ installer: URL, manifest: [String: Any]) throws -> Data {
        let info = manifest["installer"] as! [String: Any]
        try verify(installer, info["sha256"] as! String)
        var pe = Reader(data: try Data(contentsOf: installer, options: .mappedIfSafe))
        pe.offset = 60; let header = try pe.number()
        pe.offset = header + 6; let count = try pe.number(2)
        guard count > 0, count < 100 else { throw failure("无效安装器节表") }
        pe.offset = header + 20; let optionalSize = try pe.number(2)
        let sectionStart = header + 24 + optionalSize
        let rva = info["resources_rva"] as! Int
        var base: Int?
        for index in 0..<count {
            pe.offset = sectionStart + index * 40 + 8
            let size = try pe.number(), address = try pe.number(), rawSize = try pe.number(), pointer = try pe.number()
            if address <= rva && rva < address + min(size, rawSize) { base = pointer + rva - address; break }
        }
        guard let base else { throw failure("找不到安装资源") }
        let container = info["container"] as! [String: Any]
        pe.offset = base + (container["declared_offset"] as! Int)
        let length = try pe.number()
        guard length == container["data_length"] as! Int else { throw failure("安装资源长度不匹配") }
        let blob = try pe.bytes(length)
        guard digest(blob) == container["data_sha256"] as! String else { throw failure("安装资源校验失败") }
        var reader = Reader(data: blob)
        guard try reader.number() == 0xBEEFCACE else { throw failure("无效资源头") }
        let version = try reader.number(), skip = try reader.number()
        reader.offset += skip
        let layout = try reader.number(), resources = try reader.number(), types = try reader.number()
        guard version == 1, layout == 2, resources < 100000, types < 100000 else { throw failure("不支持的资源格式") }
        for _ in 0..<types { _ = try reader.string() }
        reader.offset = (reader.offset + 7) & ~7
        reader.offset += resources * 4
        var positions: [Int] = []
        for _ in 0..<resources { positions.append(try reader.number()) }
        let dataStart = try reader.number(), namesStart = reader.offset
        for position in positions {
            reader.offset = namesStart + position
            let name = try reader.string(.utf16LittleEndian), offset = try reader.number()
            if name != "Setup" { continue }
            reader.offset = dataStart + offset
            let type = try reader.seven()
            guard type == 32 || type == 33 else { throw failure("不支持的安装资源类型") }
            let size = try reader.number()
            return try reader.bytes(size)
        }
        throw failure("安装资源缺失")
    }
    // Optional archive and destination arguments make the exact public setup
    // path testable with local pinned archives, without downloading them again.
    static func install(installer: URL, archive: URL? = nil, destination: URL? = nil, resources: URL? = nil) throws {
        let fm = FileManager.default, target = destination ?? root
        let resources = resources ?? Bundle.main.resourceURL!
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent("runtime_manifest.json"))) as! [String: Any]
        let wine = manifest["wine"] as! [String: Any]
        let temporary = fm.temporaryDirectory.appendingPathComponent("CloudIII-" + UUID().uuidString)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temporary) }
        let setup = temporary.appendingPathComponent("setup.zip"), msix = temporary.appendingPathComponent("setup.msix")
        try setupPayload(installer, manifest: manifest).write(to: setup)
        try run("/usr/bin/unzip", ["-p", setup.path, "Setup_2.39.0.0_x64.msix"], output: msix)
        let staged = temporary.appendingPathComponent("Runtime")
        for directory in ["Extracted/DTS/AudioDTS/HyperX03F0089D", "Tools/wine", "Tools/wine-prefix/dosdevices", "Tools/wine-prefix/drive_c", "Evidence", "Outputs"] {
            try fm.createDirectory(at: staged.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        for name in ["dtstech64.dll", "HyperX03F0089D/dts-postprocessing_03F0089D.lic", "HyperX03F0089D/dts_apo4_hpxv2_oem_config_03F0089D.xml"] {
            try run("/usr/bin/unzip", ["-p", msix.path, "Assets/Native/AudioDTS/" + name], output: staged.appendingPathComponent("Extracted/DTS/AudioDTS/" + name))
        }
        try verify(staged.appendingPathComponent("Extracted/DTS/AudioDTS/dtstech64.dll"), "fea3cf4011f73beeecfb98e6dbd87bcdd365d9f0e2f3a647f1e7149c143fb1b1")
        let downloaded = temporary.appendingPathComponent("wine.tar.xz")
        if archive == nil {
            try run("/usr/bin/curl", ["-fLsS", "--connect-timeout", "30", "--max-time", "1200", "--retry", "2", wine["url"] as! String, "-o", downloaded.path])
        }
        try verify(archive ?? downloaded, wine["sha256"] as! String)
        try run("/usr/bin/tar", ["-xf", (archive ?? downloaded).path, "-C", staged.appendingPathComponent("Tools/wine").path])
        for name in ["dts-stream.exe", "dts-stream-natural.exe"] {
            try fm.copyItem(at: resources.appendingPathComponent(name), to: staged.appendingPathComponent("Tools/" + name))
        }
        try fm.createSymbolicLink(atPath: staged.appendingPathComponent("Tools/wine-prefix/dosdevices/r:").path, withDestinationPath: "../../..")
        try fm.createSymbolicLink(atPath: staged.appendingPathComponent("Tools/wine-prefix/dosdevices/c:").path, withDestinationPath: "../drive_c")
        try fm.createSymbolicLink(atPath: staged.appendingPathComponent("Tools/wine-prefix/dosdevices/z:").path, withDestinationPath: "/")
        var environment = ProcessInfo.processInfo.environment
        environment["WINEPREFIX"] = staged.appendingPathComponent("Tools/wine-prefix").path
        environment["WINEDEBUG"] = "-all"
        environment["WINEDLLOVERRIDES"] = "mscoree,mshtml="
        environment["MVK_CONFIG_LOG_LEVEL"] = "0"
        try run(staged.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wine").path,
                ["wineboot", "--init"], environment: environment)
        try run(staged.appendingPathComponent("Tools/wine/Wine Devel.app/Contents/Resources/wine/bin/wineserver").path,
                ["-k"], environment: environment)
        guard fm.fileExists(atPath: staged.appendingPathComponent("Tools/wine-prefix/drive_c/windows/system32/kernel32.dll").path) else {
            throw failure("Wine 初始化未完成，请确认已安装 Rosetta 后重试")
        }
        try Data("v1".utf8).write(to: staged.appendingPathComponent("ready-v1"))
        // Never overwrite a prepared runtime, which may be processing audio.
        if ready(at: target) { return }
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        for name in ["Tools", "Extracted", "Evidence", "Outputs", "ready-v1"] {
            let path = target.appendingPathComponent(name)
            if fm.fileExists(atPath: path.path) { try fm.removeItem(at: path) }
            try fm.moveItem(at: staged.appendingPathComponent(name), to: path)
        }
    }
}
