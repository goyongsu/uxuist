import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main struct UxuistApp: App {
    var body: some Scene {
        WindowGroup("uxuist") { MainView().frame(minWidth: 950, minHeight: 610) }
            .defaultSize(width: 1080, height: 700)
    }
}

enum Section: String, CaseIterable, Identifiable {
    case library = "Мои приложения", restore = "Восстановить по ID", archive = "Архив IPA", account = "Apple Account"
    var id: String { rawValue }
    var icon: String {
        switch self { case .library: return "square.grid.2x2"; case .restore: return "arrow.clockwise.icloud"; case .archive: return "archivebox"; case .account: return "person.crop.circle" }
    }
}

@MainActor final class Model: ObservableObject {
    @Published var section: Section? = .library
    @Published var email = ""
    @Published var busy = false
    @Published var confirmInstall = false
    @Published var confirmLogout = false
    @Published var status = "Начни с входа в Apple Account."
    @Published var error: String?
    @Published var platform = "iphone"
    @Published var items: [StoreApp] = []
    @Published var selected: String?
    @Published var page = 0
    @Published var total: Int?
    @Published var hasMore = false
    @Published var search = ""
    @Published var manualID = ""
    @Published var versions: [String] = []
    @Published var version = ""
    @Published var archive: [URL] = []
    @Published var selectedFile: URL?
    @Published var devices: [Device] = []
    @Published var deviceID = ""
    @Published var dependencyStatus = ""
    var current: StoreApp? { items.first { $0.id == selected } }
    var filtered: [StoreApp] { items.filter { search.isEmpty || [$0.name, $0.id, $0.bundle].contains(where: { $0.localizedCaseInsensitiveContains(search) }) } }
    var targetID: String? { section == .restore ? Engine.parseID(manualID) : current?.id }
    var targetName: String { section == .restore ? "App" : (current?.name ?? "App") }
    func resetVersions() { versions = []; version = "" }
    func resetLibrary() { items = []; selected = nil; page = 0; total = nil; hasMore = false; resetVersions() }
    func perform<T: Sendable>(_ message: String, work: @escaping @Sendable () throws -> T, done: @escaping (T) -> Void) {
        guard !busy else { return }
        busy = true; status = message; error = nil
        Task {
            do { let value = try await Task.detached(priority: .userInitiated, operation: work).value; done(value) }
            catch { self.error = error.localizedDescription; self.status = "Операция не завершена." }
            self.busy = false
        }
    }
    func startup() {
        refreshArchive()
        dependencyStatus = ["ipatool", "idevice_id", "ideviceinfo", "ideviceinstaller"].map { n in "\(n): \((try? Engine.executable(n)) != nil ? "найден" : "не найден")" }.joined(separator: "  ·  ")
    }
    func login() {
        guard !busy else { return }
        guard let url = Bundle.main.url(forResource: "Login", withExtension: "command") else { error = "Не найден скрипт входа. Пересобери приложение."; return }
        if NSWorkspace.shared.open(url) { status = "Заверши вход в Терминале, затем проверь вход." }
        else { error = "Не удалось открыть Терминал." }
    }
    func account() {
        perform("Проверяем сессию Apple…", work: { Engine.string(try Engine.ipa(["auth", "info"], key: "email")["email"]) }) { value in
            if self.email != value { self.resetLibrary() }
            self.email = value; self.status = "Сессия подтверждена."
        }
    }
    func logout() {
        perform("Выходим из аккаунта…", work: { _ = try Engine.ipa(["auth", "revoke"], key: "success"); return true }) { _ in
            self.email = ""; self.resetLibrary(); self.status = "Выход выполнен. IPA остаются на диске."
        }
    }
    func load(_ more: Bool = false) {
        let p = more ? page + 1 : 1, plat = platform
        perform("Загружаем страницу \(p)…", work: { try Engine.purchases(page: p, platform: plat) }) { result in
            if !more { self.resetLibrary() }
            var seen = Set(self.items.map(\.id))
            let newItems = result.apps.filter { seen.insert($0.id).inserted }
            self.items += newItems; self.page = p; self.total = result.total
            self.hasMore = result.count > 0 && !newItems.isEmpty && (result.total.map { $0 > self.items.count } ?? (result.count >= 50))
            self.status = "Загружено: \(self.items.count)" + (result.total.map { " из \($0)" } ?? "")
        }
    }
    func listVersions() {
        guard let id = targetID else { return }
        let plat = platform
        perform("Запрашиваем версии…", work: {
            let record = try Engine.ipa(["list-versions", "--app-id", id, "--platform", plat], key: "externalVersionIdentifiers")
            guard let raw = record["externalVersionIdentifiers"] as? [Any] else { throw RestoreError("Список версий недоступен.") }
            return raw.map { Engine.string($0) }.filter { !$0.isEmpty }
        }) { v in self.versions = v; self.version = ""; self.status = "Найдено версий: \(v.count)." }
    }
    func download() {
        guard let id = targetID else { return }
        let name = targetName, plat = platform, ver = version
        perform("Загружаем IPA…", work: { try Engine.download(id: id, name: name, platform: plat, version: ver) }) { url in
            self.refreshArchive(); self.selectedFile = url; self.section = .archive; self.status = "IPA сохранён в архиве."
        }
    }
    func refreshArchive() {
        do {
            archive = try FileManager.default.contentsOfDirectory(at: Engine.archive(), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).filter { $0.pathExtension.lowercased() == "ipa" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } catch { self.error = error.localizedDescription }
    }
    func importIPA() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let file = panel.url, file.pathExtension.lowercased() == "ipa" else { return }
        perform("Копируем IPA…", work: {
            let dir = try Engine.archive(); let dest = dir.appendingPathComponent(Engine.safeName(file.deletingPathExtension().lastPathComponent) + "-" + String(UUID().uuidString.prefix(8)) + ".ipa")
            try FileManager.default.copyItem(at: file, to: dest); return dest
        }) { url in self.refreshArchive(); self.selectedFile = url; self.status = "IPA добавлен в архив." }
    }
    func refreshDevices() {
        perform("Ищем устройства по USB…", work: { try Engine.devices() }) { found in
            self.devices = found; if !found.contains(where: { $0.id == self.deviceID }) { self.deviceID = found.first?.id ?? "" }
            self.status = found.isEmpty ? "Устройства не найдены. Проверь кабель и доверие." : "Устройств найдено: \(found.count)."
        }
    }
    func install() {
        guard let file = selectedFile, !deviceID.isEmpty else { return }
        let device = deviceID
        perform("Устанавливаем IPA на устройство…", work: { try Engine.install(file, device: device); return true }) { _ in self.status = "Устройство сообщило об окончании установки. Проверь запуск приложения." }
    }
    func reveal() { if let url = try? Engine.archive() { NSWorkspace.shared.open(url) } }
}

struct MainView: View {
    @StateObject private var m = Model()
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                        .resizable().aspectRatio(contentMode: .fit).frame(width: 40, height: 40)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) { Text("uxuist").font(.headline); Text("PERSONAL LIBRARY").font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(.secondary) }
                }.padding(.horizontal, 12).padding(.top, 16)
                List(selection: $m.section) { ForEach(Section.allCases) { s in Label(s.rawValue, systemImage: s.icon).tag(s) } }.listStyle(.sidebar).disabled(m.busy)
                VStack(alignment: .leading, spacing: 8) {
                    Label(m.email.isEmpty ? "Вход не проверен" : m.email, systemImage: "person.crop.circle").lineLimit(1)
                    Label(m.devices.isEmpty ? "Нет устройств" : "Устройства: \(m.devices.count)", systemImage: "iphone")
                    Text("v0.1.2 · Beta").font(.caption2).foregroundStyle(.tertiary)
                }.font(.caption).foregroundStyle(.secondary).padding(12)
            }.navigationSplitViewColumnWidth(min: 205, ideal: 225)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    switch m.section ?? .library {
                    case .library: libraryView
                    case .restore: manualView
                    case .archive: archiveView
                    case .account: accountView
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(24)
                Divider()
                HStack(spacing: 9) {
                    if m.busy { ProgressView().controlSize(.small) } else { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                    Text(m.status).font(.caption).lineLimit(2)
                    Spacer()
                    Text("Локальная библиотека").font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
        }
        .task { m.startup() }
        .onChange(of: m.selected) { _ in m.resetVersions() }
        .onChange(of: m.manualID) { _ in m.resetVersions() }
        .onChange(of: m.platform) { _ in m.resetLibrary() }
        .onChange(of: m.section) { _ in m.resetVersions() }
        .alert("Не удалось выполнить операцию", isPresented: Binding(get: { m.error != nil }, set: { if !$0 { m.error = nil } })) { Button("OK") { m.error = nil } } message: { Text(m.error ?? "") }
        .confirmationDialog("Установить выбранный IPA?", isPresented: $m.confirmInstall, titleVisibility: .visible) { Button("Установить") { m.install() }; Button("Отмена", role: .cancel) {} } message: { Text("iOS может заменить уже установленную версию. Убедись, что данные приложения сохранены.") }
        .confirmationDialog("Выйти из Apple Account?", isPresented: $m.confirmLogout, titleVisibility: .visible) { Button("Выйти", role: .destructive) { m.logout() }; Button("Отмена", role: .cancel) {} } message: { Text("Общая сессия ipatool будет удалена; архив IPA сохранится.") }
    }
    func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(title).font(.system(size: 27, weight: .semibold)); Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }.padding(.bottom, 15)
    }
    var platformPicker: some View {
        HStack(spacing: 8) {
            Text("Платформа").fixedSize(horizontal: true, vertical: false)
            Picker("Платформа", selection: $m.platform) {
                Text("iPhone").tag("iphone")
                Text("iPad").tag("ipad")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 144)
            .accessibilityLabel("Платформа")
        }
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
        .disabled(m.busy)
    }
    var libraryView: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Мои приложения", "История приобретений Apple, включая приложения вне публичного каталога.")
            HStack {
                TextField("Поиск по загруженной истории", text: $m.search).textFieldStyle(.roundedBorder).frame(minWidth: 130)
                platformPicker
                Button { m.load() } label: { Label("Обновить", systemImage: "arrow.clockwise") }.disabled(m.busy)
            }
            if m.items.isEmpty {
                VStack(spacing: 10) { Image(systemName: "square.grid.2x2").font(.system(size: 36)).foregroundStyle(.secondary); Text("Библиотека пока пуста").font(.headline); Text("Войди в аккаунт и нажми «Обновить».").foregroundStyle(.secondary); Button("Apple Account") { m.section = .account }.disabled(m.busy) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(m.filtered, selection: $m.selected) {
                    TableColumn("Приложение") { item in HStack { Image(systemName: "app").foregroundStyle(Color.accentColor); Text(item.name).lineLimit(1) } }.width(min: 155, ideal: 240)
                    TableColumn("App ID", value: \.id).width(min: 85, ideal: 110)
                    TableColumn("Версия", value: \.version).width(min: 55, ideal: 75)
                    TableColumn("Приобретено", value: \.date).width(min: 80, ideal: 100)
                }.disabled(m.busy)
                HStack { Text("Показано \(m.filtered.count) / \(m.items.count)" + (m.total.map { " из \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary); Spacer(); Button("Следующая страница") { m.load(true) }.disabled(!m.hasMore || m.busy) }
            }
            Divider()
            if let item = m.current { Text(item.name).font(.headline); Text(item.bundle.isEmpty ? "App ID: \(item.id)" : item.bundle).font(.caption).foregroundStyle(.secondary) }
            restoreControls
        }
    }
    var manualView: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Восстановить по ID", "Если приложение не отображается в истории, попробуй его числовой идентификатор.")
            TextField("App ID или https://apps.apple.com/…/id123456789", text: $m.manualID).textFieldStyle(.roundedBorder).disabled(m.busy)
            HStack { Text(m.targetID.map { "App ID: \($0)" } ?? "Введи числовой ID или старую ссылку App Store").font(.caption).foregroundStyle(.secondary); Spacer(); platformPicker }
            Divider(); restoreControls
            Text("Загрузка выполняется только по имеющейся лицензии. Новые покупки не инициируются.").font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
    }
    var restoreControls: some View {
        HStack(spacing: 10) {
            Button("Найти версии") { m.listVersions() }.disabled(m.targetID == nil || m.busy)
            Picker("Версия", selection: $m.version) { Text("Последняя доступная").tag(""); ForEach(m.versions, id: \.self) { Text("ID \($0)").tag($0) } }.frame(maxWidth: 300).disabled(m.busy)
            Spacer()
            Button { m.download() } label: { Label("Скачать IPA", systemImage: "arrow.down.to.line") }.buttonStyle(.borderedProminent).disabled(m.targetID == nil || m.busy)
        }
    }
    var archiveView: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Архив IPA", "Сохраняй оригинальные пакеты приложений на Mac.")
            HStack { Button("Импорт IPA…") { m.importIPA() }; Button("Открыть в Finder") { m.reveal() }; Spacer(); Button("Обновить") { m.refreshArchive() } }.disabled(m.busy)
            List(m.archive, id: \.self, selection: $m.selectedFile) { url in Label(url.lastPathComponent, systemImage: "doc.zipper").tag(url) }.disabled(m.busy)
            if m.archive.isEmpty { Text("Архив пуст. Скачай приложение или импортируй свой IPA.").foregroundStyle(.secondary).font(.callout) }
            Divider()
            HStack {
                Picker("Устройство", selection: $m.deviceID) { Text("Не выбрано").tag(""); ForEach(m.devices) { d in Text(d.name + " · " + String(d.id.suffix(4))).tag(d.id) } }.frame(maxWidth: 310)
                Button("Найти по USB") { m.refreshDevices() }; Spacer()
                Button { m.confirmInstall = true } label: { Label("Установить", systemImage: "iphone.and.arrow.forward") }.buttonStyle(.borderedProminent).disabled(m.selectedFile == nil || m.deviceID.isEmpty || m.busy)
            }.disabled(m.busy)
            Text("Подключи и разблокируй iPhone, нажми «Доверять». Для запуска может понадобиться тот же Apple Account в разделе «Медиаматериалы и покупки».").font(.caption).foregroundStyle(.secondary)
        }
    }
    var accountView: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Apple Account", "Сессия управляется открытой утилитой ipatool.")
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Label(m.email.isEmpty ? "Сессия не проверена" : m.email, systemImage: "person.crop.circle").font(.headline)
                    Text("Вход откроется в Терминале. Пароль вводится скрыто, код 2FA — по запросу. uxuist не читает пароль и не отправляет его на собственный сервер.").foregroundStyle(.secondary)
                    HStack { Button("Войти в Apple Account") { m.login() }.buttonStyle(.borderedProminent); Button("Проверить вход") { m.account() }; Button("Выйти") { m.confirmLogout = true } }.disabled(m.busy)
                }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("Компоненты").font(.headline)
            Text(m.dependencyStatus).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            Button("Проверить компоненты") { m.startup() }.disabled(m.busy)
            Text("Это неофициальный клиент. Apple может изменять доступность загрузок и авторизации. Не все ранее приобретённые приложения доступны.").font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
    }
}
