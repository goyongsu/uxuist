import Foundation

// Read metadata only; never extract executable files or change the IPA.
struct WatchComponent: Sendable {
    let name: String
    let bundle: String
    let minimumOS: String
    let path: String
}
struct IPAInspection: Sendable {
    enum Kind: String, Sendable { case ios, companion, watchOnly, unknown }
    let kind: Kind
    let components: [WatchComponent]
    var title: String {
        switch kind {
        case .ios: return "iOS / iPadOS · встроенный Watch-компонент не найден"
        case .companion: return "iOS + встроенный Watch-компонент"
        case .watchOnly: return "Самостоятельный watchOS IPA"
        case .unknown: return "Не удалось определить платформу IPA"
        }
    }
    var allowsPhoneInstall: Bool { kind == .ios || kind == .companion }
}

struct WatchProbeResult: Sendable { let count: Int?; let error: String? }

enum WatchEngine {
    static func unzip(_ args: [String], limit: Int) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        // Do not allow inherited unzip options to change behavior.
        var env = ProcessInfo.processInfo.environment
        for key in ["UNZIP", "UNZIPOPT", "ZIPINFO", "ZIPINFOOPT"] { env.removeValue(forKey: key) }
        p.environment = env
        try p.run()
        var data = Data()
        while true {
            let chunk = pipe.fileHandleForReading.readData(ofLength: 65536)
            if chunk.isEmpty { break }
            if data.count + chunk.count > limit {
                p.terminate(); pipe.fileHandleForReading.closeFile(); p.waitUntilExit()
                throw RestoreError("Метаданные IPA превышают допустимый размер.")
            }
            data.append(chunk)
        }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw RestoreError("Не удалось прочитать IPA (unzip: \(p.terminationStatus)).") }
        return data
    }
    static func metadata(_ file: URL, path: String) throws -> [String: Any] {
        // unzip interprets glob patterns. Refuse ambiguous paths rather than matching other entries.
        guard !path.contains(where: { "*?[]\\".contains($0) }) else { throw RestoreError("Необычное имя компонента IPA.") }
        let data = try unzip(["-p", file.path, path], limit: 2 * 1024 * 1024)
        guard let dict = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw RestoreError("Некорректный Info.plist в IPA.")
        }
        return dict
    }
    static func platform(_ info: [String: Any]) -> IPAInspection.Kind {
        let values = ((info["CFBundleSupportedPlatforms"] as? [String] ?? []) + [Engine.string(info["DTPlatformName"])]).map { $0.lowercased() }
        if values.contains("watchos") || values.contains("watchsimulator") { return values.contains("watchos") ? .watchOnly : .unknown }
        if values.contains("iphoneos") { return .ios }
        if values.contains(where: { !$0.isEmpty }) { return .unknown }
        if info["WKWatchKitApp"] as? Bool == true || info["WKApplication"] as? Bool == true { return .watchOnly }
        // Legacy iOS packages may omit DTPlatformName and CFBundleSupportedPlatforms.
        if let families = info["UIDeviceFamily"] as? [Int] {
            if families.contains(4) { return .watchOnly }
            if families.contains(1) || families.contains(2) { return .ios }
        }
        return .unknown
    }
    static func component(_ info: [String: Any], fallback: String, path: String) -> WatchComponent {
        let name = Engine.string(info["CFBundleDisplayName"] ?? info["CFBundleName"])
        return WatchComponent(name: name.isEmpty ? fallback : name, bundle: Engine.string(info["CFBundleIdentifier"]), minimumOS: Engine.string(info["MinimumOSVersion"] ?? info["LSMinimumSystemVersion"]), path: String(path.dropLast("/Info.plist".count)))
    }
    static func inspect(_ file: URL) throws -> IPAInspection {
        let data = try unzip(["-Z1", file.path], limit: 16 * 1024 * 1024)
        let paths = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        let roots = paths.filter { $0.range(of: "^Payload/[^/]+\\.app/Info\\.plist$", options: .regularExpression) != nil }
        guard roots.count == 1, let root = roots.first else { return IPAInspection(kind: .unknown, components: []) }
        let info = try metadata(file, path: root)
        let kind = platform(info)
        if kind == .watchOnly { return IPAInspection(kind: .watchOnly, components: [component(info, fallback: "Watch app", path: root)]) }
        guard kind == .ios else { return IPAInspection(kind: .unknown, components: []) }
        let prefix = String(root.dropLast("Info.plist".count)) + "Watch/"
        let watchPaths = paths.filter { path in
            guard path.hasPrefix(prefix) else { return false }
            return path.dropFirst(prefix.count).range(of: "^[^/]+\\.app/Info\\.plist$", options: .regularExpression) != nil
        }
        let components = try watchPaths.compactMap { path -> WatchComponent? in
            let watchInfo = try metadata(file, path: path)
            guard platform(watchInfo) == .watchOnly else { return nil }
            return component(watchInfo, fallback: URL(fileURLWithPath: path).deletingLastPathComponent().deletingPathExtension().lastPathComponent, path: path)
        }
        return IPAInspection(kind: components.isEmpty ? .ios : .companion, components: components)
    }
    static func probe(_ id: String) throws -> Int {
        guard let helper = Bundle.main.url(forAuxiliaryExecutable: "watch-probe") else {
            throw RestoreError("Модуль watch-probe не собран. Установи pkg-config и libimobiledevice, затем повтори Build.command.")
        }
        let result = try Engine.runURL(helper, [id])
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.code == 0, let count = Int(output), count >= 0 else {
            let detail = output.range(of: "^(device|service|registry|format): -?[0-9]+$", options: .regularExpression) != nil ? output : "код \(result.code)"
            throw RestoreError("Реестр часов недоступен (\(detail)). Разблокируй iPhone, проверь доверие и сопряжение. Это не означает, что часов нет.")
        }
        return count
    }
}

struct DirectWatchDevice: Identifiable, Decodable, Sendable {
    let id: String
    let name: String
    let state: String
    var label: String { name + " · " + String(id.suffix(4)) }
}
enum DirectWatchEngine {
    private static func run(_ args: [String]) throws -> Data {
        guard let helper = Bundle.main.url(forResource: "watch-install", withExtension: "py") else {
            throw RestoreError("Не найден модуль прямой установки Watch. Пересобери uxuist.")
        }
        let result = try Engine.runURL(URL(fileURLWithPath: "/usr/bin/xcrun"), ["python3", helper.path] + args)
        guard result.code == 0 else {
            throw RestoreError("Установка / поиск через Xcode: " + String(result.output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(2200)))
        }
        return Data(result.output.utf8)
    }
    static func devices() throws -> [DirectWatchDevice] {
        try JSONDecoder().decode([DirectWatchDevice].self, from: run(["devices"]))
    }
    static func launch(_ file: URL, component: WatchComponent, device: String) throws {
        let fresh = try WatchEngine.inspect(file)
        guard fresh.components.contains(where: { $0.path == component.path && $0.bundle == component.bundle }), !component.bundle.isEmpty else {
            throw RestoreError("Watch-компонент изменился. Повтори проверку IPA.")
        }
        let response = try JSONSerialization.jsonObject(with: run(["launch", component.bundle, device])) as? [String: String]
        guard response?["bundle"] == component.bundle, response?["device"] == device else {
            throw RestoreError("Ответ запуска неполный. Проверь часы.")
        }
    }
    static func install(_ file: URL, component: WatchComponent, device: String) throws {
        let fresh = try WatchEngine.inspect(file)
        guard fresh.components.contains(where: { $0.path == component.path && $0.bundle == component.bundle }), !component.bundle.isEmpty else {
            throw RestoreError("Watch-компонент изменился. Повтори проверку IPA.")
        }
        let response = try JSONSerialization.jsonObject(with: run(["install", file.path, component.path, component.bundle, device])) as? [String: String]
        guard response?["bundle"] == component.bundle, response?["device"] == device else {
            throw RestoreError("Ответ установки неполный. Проверь часы перед повтором.")
        }
    }
}
struct DirectWatchDiscovery: Sendable { let devices: [DirectWatchDevice]; let error: String? }
struct DirectWatchInstallResult: Sendable { let error: String? }
