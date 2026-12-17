import Foundation

struct RestoreError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct StoreApp: Identifiable, Equatable {
    let id: String
    let name: String
    let bundle: String
    let version: String
    let date: String
    let platforms: String
}
struct PurchasePage {
    let apps: [StoreApp]
    let total: Int?
    let count: Int
}
struct Device: Identifiable, Hashable { let id: String; let name: String }
struct CommandResult { let code: Int32; let output: String }

enum Engine {
    static let roots = ["/opt/homebrew/bin", "/usr/local/bin"]
    static func executable(_ name: String) throws -> URL {
        for root in roots {
            let path = root + "/" + name
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        throw RestoreError("Не найден \(name). Запусти Setup.command из архива.")
    }
    static func run(_ name: String, _ args: [String]) throws -> CommandResult {
        try runURL(executable(name), args)
    }
    static func runURL(_ executableURL: URL, _ args: [String]) throws -> CommandResult {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = roots.joined(separator: ":") + ":/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(code: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
    static func objects(_ output: String) -> [[String: Any]] {
        let clean = output.replacingOccurrences(of: "\u{001B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
        func decode(_ s: String) -> [String: Any]? {
            (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
        }
        let lines = clean.split(whereSeparator: \.isNewline).compactMap { decode(String($0)) }
        if !lines.isEmpty { return lines }
        if let one = decode(clean) { return [one] }
        return []
    }
    static func string(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    static func errorMessage(_ result: CommandResult) -> String {
        let lower = result.output.lowercased()
        if lower.contains("403") { return "Apple отклонила запрос (HTTP 403). Возможно, приложение недоступно для повторной загрузки или сессия устарела." }
        if lower.contains("429") { return "Apple ограничила частоту запросов (HTTP 429). Повтори позже." }
        if lower.contains("license") || lower.contains("licence") { return "Не удалось подтвердить лицензию Apple для этого приложения." }
        if lower.contains("2fa") || lower.contains("auth code") || lower.contains("token") || lower.contains("not logged") || lower.contains("keychain") || lower.contains("account") { return "Не удалось использовать сессию Apple. Проверь вход через Терминал и доступ к связке ключей." }
        if lower.contains("applicationverificationfailed") || lower.contains("verification") || lower.contains("signature") { return "Устройство не приняло подпись или лицензию приложения." }
        if lower.contains("not found") || lower.contains("not available") { return "Приложение или запрошенная версия недоступны." }
        if lower.contains("trust") || lower.contains("pair") || lower.contains("lockdown") { return "Разблокируй iPhone и подтверди доверие к Mac." }
        return "Операция завершилась ошибкой (код \(result.code)). Проверь подключение, доступность приложения и версии утилит."
    }
    static func ipa(_ args: [String], key: String) throws -> [String: Any] {
        let result = try run("ipatool", args + ["--format", "json", "--non-interactive"])
        let records = objects(result.output)
        guard result.code == 0, let record = records.last(where: { $0[key] != nil }), (record["success"] as? Bool) != false else {
            throw RestoreError(errorMessage(result))
        }
        return record
    }
    static func parseID(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int64(text), n > 0, text.allSatisfy({ $0.isASCII && $0.isNumber }) { return String(n) }
        guard let u = URL(string: text), u.scheme == "https", ["apps.apple.com", "itunes.apple.com"].contains(u.host?.lowercased() ?? "") else { return nil }
        for part in u.pathComponents.reversed() where part.hasPrefix("id") {
            let id = String(part.dropFirst(2))
            if let n = Int64(id), n > 0, id.allSatisfy({ $0.isASCII && $0.isNumber }) { return String(n) }
        }
        return nil
    }
    static func parsePage(_ record: [String: Any]) throws -> PurchasePage {
        guard let raw = record["apps"] as? [[String: Any]] else { throw RestoreError("Неизвестный формат истории покупок ipatool.") }
        let apps = raw.compactMap { a -> StoreApp? in
            guard let id = parseID(string(a["id"] ?? a["trackId"])) else { return nil }
            let name = string(a["name"] ?? a["trackName"])
            return StoreApp(id: id, name: name.isEmpty ? "App ID \(id)" : name, bundle: string(a["bundleID"] ?? a["bundleId"]), version: string(a["version"]), date: String(string(a["purchaseDate"]).prefix(10)), platforms: (a["platforms"] as? [String] ?? []).joined(separator: ", "))
        }
        if !raw.isEmpty && apps.isEmpty { throw RestoreError("История получена, но идентификаторы не распознаны.") }
        return PurchasePage(apps: apps, total: Int(string(record["totalCount"])), count: raw.count)
    }
    static func purchases(page: Int, platform: String) throws -> PurchasePage {
        try parsePage(ipa(["list-purchases", "--page", String(page), "--max-results", "50", "--platform", platform], key: "apps"))
    }
    static func archive() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("AppRestore/IPA", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static func safeName(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_."))
        let s = String(text.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return s.isEmpty ? "App" : String(s.prefix(60))
    }
    static func download(id: String, name: String, platform: String, version: String) throws -> URL {
        let dir = try archive()
        let staging = dir.appendingPathComponent(".download-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: staging) }
        let file = staging.appendingPathComponent("package.ipa")
        var args = ["download", "--app-id", id, "--platform", platform, "--output", file.path]
        if !version.isEmpty { args += ["--external-version-id", version] }
        _ = try ipa(args, key: "output") // deliberately never request --purchase
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else { throw RestoreError("IPA не был сохранён.") }
        let dest = dir.appendingPathComponent("\(safeName(name))-\(id)-\(platform)-\(safeName(version.isEmpty ? "latest" : version))-\(UUID().uuidString.prefix(8)).ipa")
        try FileManager.default.moveItem(at: file, to: dest)
        return dest
    }
    static func devices() throws -> [Device] {
        let result = try run("idevice_id", ["-l"])
        guard result.code == 0 else { throw RestoreError(errorMessage(result)) }
        return result.output.split(whereSeparator: \.isNewline).map(String.init).filter { $0.range(of: "^[a-fA-F0-9-]{20,64}$", options: .regularExpression) != nil }.map { id in
            let info = try? run("ideviceinfo", ["-u", id, "-k", "DeviceName"])
            let name = info?.code == 0 ? info?.output.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return Device(id: id, name: (name?.isEmpty == false ? name! : "iPhone / iPad"))
        }
    }
    static func install(_ file: URL, device: String) throws {
        let result = try run("ideviceinstaller", ["-u", device, "install", file.path])
        let low = result.output.lowercased()
        guard result.code == 0, !low.contains("error:"), !low.contains("failed"), (low.contains("complete") || low.contains("success")) else { throw RestoreError(errorMessage(result)) }
    }
}
