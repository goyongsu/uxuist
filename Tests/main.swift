import Foundation
func check(_ value: @autoclosure () -> Bool, _ label: String) {
    if !value() { fatalError("FAIL: \(label)") }
    print("PASS: \(label)")
}
check(Engine.parseID("123456") == "123456", "numeric ID")
check(Engine.parseID("https://apps.apple.com/ru/app/test/id123456?l=ru") == "123456", "App Store URL")
check(Engine.parseID("https://example.com/id123456") == nil, "reject foreign domain")
check(Engine.parseID("-123") == nil, "reject negative ID")
check(Engine.parseID("123; echo hi") == nil, "reject command injection")
let json = """
{"level":"info","message":"preparing"}
{"count":2,"totalCount":17,"page":1,"apps":[{"id":123,"name":"Example","bundleID":"com.example.app","version":"1.0","purchaseDate":"2025-01-03T00:00:00Z","platforms":["iphone"]},{"id":456}]}
"""
let objects = Engine.objects(json)
check(objects.count == 2, "JSON lines")
let page = try Engine.parsePage(objects[1])
check(page.apps.count == 2 && page.total == 17, "purchase pagination")
check(page.apps[0].name == "Example" && page.apps[0].date == "2025-01-03", "purchase metadata")
check(page.apps[1].name == "App ID 456", "missing delisted app name")
check(Engine.safeName("../test/app").contains("/") == false, "safe file name")
check(Engine.errorMessage(CommandResult(code: 1, output: "HTTP 403")).contains("403"), "server denial")
// Synthetic ZIP packages, no real Apple apps or credentials.
let temp = FileManager.default.temporaryDirectory.appendingPathComponent("uxuist-test-" + UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
func fixture(_ name: String, _ main: [String: Any], _ watch: [String: Any]? = nil) throws -> URL {
    let source = temp.appendingPathComponent(name)
    let root = source.appendingPathComponent("Payload/Test.app")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    func write(_ value: [String: Any], _ path: URL) throws {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).write(to: path)
    }
    try write(main, root.appendingPathComponent("Info.plist"))
    if let watch = watch {
        let folder = root.appendingPathComponent("Watch/Companion.app")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try write(watch, folder.appendingPathComponent("Info.plist"))
    }
    let out = temp.appendingPathComponent(name + ".ipa")
    let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    process.currentDirectoryURL = source; process.arguments = ["-qr", out.path, "Payload"]
    try process.run(); process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw RestoreError("fixture ZIP failed") }
    return out
}
let iosInfo: [String: Any] = ["CFBundleSupportedPlatforms": ["iPhoneOS"], "CFBundleIdentifier": "test.ios"]
let watchInfo: [String: Any] = ["CFBundleSupportedPlatforms": ["WatchOS"], "CFBundleIdentifier": "test.watch", "CFBundleDisplayName": "Test Watch", "MinimumOSVersion": "9.0"]
let ios = try WatchEngine.inspect(fixture("ios", iosInfo))
check(ios.kind == .ios && ios.allowsPhoneInstall, "iOS IPA classified and allowed")
let companion = try WatchEngine.inspect(fixture("companion", iosInfo, watchInfo))
check(companion.kind == .companion && companion.allowsPhoneInstall, "embedded Watch app detected")
check(companion.components.first?.minimumOS == "9.0", "watchOS minimum version")
check(companion.components.first?.bundle == "test.watch", "Watch bundle identifier")
let standalone = try WatchEngine.inspect(fixture("standalone", watchInfo))
check(standalone.kind == .watchOnly && !standalone.allowsPhoneInstall, "standalone watch IPA blocked from iPhone")
let unknown = try WatchEngine.inspect(fixture("unknown", ["CFBundleSupportedPlatforms": ["AppleTVOS"]]))
check(unknown.kind == .unknown && !unknown.allowsPhoneInstall, "unsupported platform blocked")
let legacy = try WatchEngine.inspect(fixture("legacy", ["UIDeviceFamily": [1, 2]]))
check(legacy.kind == .ios, "legacy iOS package")
let corrupt = temp.appendingPathComponent("corrupt.ipa")
try Data("not a zip".utf8).write(to: corrupt)
check((try? WatchEngine.inspect(corrupt)) == nil, "invalid IPA rejected")
check(companion.components.first?.path == "Payload/Test.app/Watch/Companion.app", "embedded Watch component path")
check(standalone.components.first?.path == "Payload/Test.app", "standalone Watch component path")
let falseCompanion = try WatchEngine.inspect(fixture("falsecompanion", iosInfo, iosInfo))
check(falseCompanion.kind == .ios && falseCompanion.components.isEmpty, "reject non-watch embedded component")
print("22 tests passed")
