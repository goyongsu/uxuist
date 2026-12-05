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
print("11 tests passed")
