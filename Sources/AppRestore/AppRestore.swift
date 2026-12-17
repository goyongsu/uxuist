import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main struct UxuistApp: App {
    var body: some Scene {
        WindowGroup("uxuist") { MainView().frame(minWidth: 1050, minHeight: 720) }
            .defaultSize(width: 1160, height: 780)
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
    @Published var confirmWatchInstall = false
    @Published var showDirectWatch = false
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
    @Published var inspection: IPAInspection?
    @Published var watchCount: Int?
    @Published var watchDiagnostic = "Часы ещё не проверены."
    @Published var directWatches: [DirectWatchDevice] = []
    @Published var directWatchID = ""
    @Published var watchComponentPath = ""
    @Published var directWatchDiagnostic = "Часы Xcode ещё не найдены."
    var currentWatchComponent: WatchComponent? { inspection?.components.first { $0.path == watchComponentPath } }
    var currentDirectWatch: DirectWatchDevice? { directWatches.first { $0.id == directWatchID } }
    var canInstallWatch: Bool {
        guard !busy, selectedFile != nil, let component = currentWatchComponent, !component.bundle.isEmpty else { return false }
        return currentDirectWatch != nil
    }
    func findDirectWatches() {
        guard !busy else { return }
        let previous = directWatchID
        directWatches = []; directWatchID = ""
        directWatchDiagnostic = "Ищем Apple Watch через Xcode…"
        perform("Ищем Apple Watch через CoreDevice…", work: {
            do {
                return DirectWatchDiscovery(devices: try DirectWatchEngine.devices(), error: nil)
            } catch {
                return DirectWatchDiscovery(devices: [], error: error.localizedDescription)
            }
        }) { result in
            self.directWatches = result.devices
            self.directWatchID = result.devices.contains(where: { $0.id == previous }) ? previous : (result.devices.count == 1 ? result.devices[0].id : "")
            self.directWatchDiagnostic = result.error ?? (result.devices.isEmpty ? "Часы не найдены в Xcode. Разблокируй часы и iPhone, проверь сопряжение в Xcode." : "Часов найдено: \(result.devices.count).")
            self.status = result.error == nil ? self.directWatchDiagnostic : "Не удалось найти часы через Xcode."
            self.error = result.error
        }
    }
    func installWatch() {
        guard canInstallWatch, let file = selectedFile, let component = currentWatchComponent, let watch = currentDirectWatch else { return }
        directWatchDiagnostic = "Извлекаем и устанавливаем компонент…"
        perform("Устанавливаем Watch-компонент на \(watch.name)…", work: {
            do {
                try DirectWatchEngine.install(file, component: component, device: watch.id)
                return DirectWatchInstallResult(error: nil)
            } catch {
                return DirectWatchInstallResult(error: error.localizedDescription)
            }
        }) { result in
            if let error = result.error {
                self.directWatchDiagnostic = "Установка не подтверждена. Проверь часы и текст ошибки."
                self.status = "Установка на Apple Watch не подтверждена."
                self.error = error
            } else {
                self.directWatchDiagnostic = "CoreDevice подтвердил установку: \(component.name) → \(watch.label)."
                self.status = "Watch-компонент установлен через Xcode; запуск не подтверждён."
            }
        }
    }
    func launchWatch() {
        guard canInstallWatch, let file = selectedFile, let component = currentWatchComponent, let watch = currentDirectWatch else { return }
        directWatchDiagnostic = "Запрашиваем запуск на часах…"
        perform("Проверяем запуск Watch-приложения…", work: {
            do {
                try DirectWatchEngine.launch(file, component: component, device: watch.id)
                return DirectWatchInstallResult(error: nil)
            } catch {
                return DirectWatchInstallResult(error: error.localizedDescription)
            }
        }) { result in
            if let error = result.error {
                self.directWatchDiagnostic = "Запуск не подтверждён. См. сообщение об ошибке."
                self.status = "Запуск Watch-приложения не подтверждён."
                self.error = error
            } else {
                self.directWatchDiagnostic = "CoreDevice принял запрос запуска. Проверь, что приложение остаётся открытым на часах."
                self.status = "Запрос запуска принят; стабильность работы не проверена."
            }
        }
    }
    func inspectSelected() {
        guard let file = selectedFile else { return }
        inspection = nil; watchComponentPath = ""
        perform("Читаем метаданные IPA…", work: { try WatchEngine.inspect(file) }) { result in
            if self.selectedFile == file {
                self.inspection = result
                self.watchComponentPath = result.components.count == 1 ? result.components[0].path : ""
                self.showDirectWatch = result.kind == .watchOnly
            }
            self.status = result.title
        }
    }
    func probeWatch() {
        guard !deviceID.isEmpty else { return }
        let id = deviceID
        watchCount = nil; watchDiagnostic = "Проверяем реестр сопряжения…"
        perform("Ищем Apple Watch через iPhone…", work: {
            // Return errors as diagnostic text so the panel cannot show a stale success.
            do { return WatchProbeResult(count: try WatchEngine.probe(id), error: nil) }
            catch { return WatchProbeResult(count: nil, error: error.localizedDescription) }
        }) { result in
            guard self.deviceID == id else { return }
            self.watchCount = result.count
            self.watchDiagnostic = result.error ?? "Сопряжённых часов в реестре: \(result.count ?? 0)."
            self.status = self.watchDiagnostic
        }
    }
    func resetWatchDiagnostic() { watchCount = nil; watchDiagnostic = "Часы ещё не проверены." }
    func selectArchiveFile(_ file: URL?) {
        guard selectedFile != file else { return }
        inspection = nil; watchComponentPath = ""; showDirectWatch = false
        selectedFile = file
        if !directWatches.isEmpty { directWatchDiagnostic = "Часов найдено: \(directWatches.count)." }
        if file != nil { inspectSelected() }
    }
    func selectDirectWatch(_ id: String) {
        guard directWatchID != id else { return }
        directWatchID = id
        directWatchDiagnostic = "Часов найдено: \(directWatches.count)."
    }
    func selectDevice(_ id: String) {
        guard deviceID != id else { return }
        resetWatchDiagnostic()
        deviceID = id
    }
    func selectSection(_ value: Section) {
        guard section != value else { return }
        resetVersions()
        section = value
    }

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
            do {
                let value = try await Task.detached(priority: .userInitiated, operation: work).value
                self.busy = false
                done(value)
            } catch {
                self.error = error.localizedDescription; self.status = "Операция не завершена."
                self.busy = false
            }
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
            self.refreshArchive(); self.selectSection(.archive); self.status = "IPA сохранён в архиве."; self.selectArchiveFile(url)
        }
    }
    func refreshArchive() {
        do {
            archive = try FileManager.default.contentsOfDirectory(at: Engine.archive(), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).filter { $0.pathExtension.lowercased() == "ipa" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            if let file = selectedFile, !archive.contains(file) { selectArchiveFile(nil) }
        } catch { self.error = error.localizedDescription }
    }
    func importIPA() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let file = panel.url, file.pathExtension.lowercased() == "ipa" else { return }
        perform("Копируем IPA…", work: {
            let dir = try Engine.archive(); let dest = dir.appendingPathComponent(Engine.safeName(file.deletingPathExtension().lastPathComponent) + "-" + String(UUID().uuidString.prefix(8)) + ".ipa")
            try FileManager.default.copyItem(at: file, to: dest); return dest
        }) { url in self.refreshArchive(); self.status = "IPA добавлен в архив."; self.selectArchiveFile(url) }
    }
    func refreshDevices() {
        resetWatchDiagnostic()
        perform("Ищем устройства по USB…", work: { try Engine.devices() }) { found in
            self.devices = found; if !found.contains(where: { $0.id == self.deviceID }) { self.selectDevice(found.first?.id ?? "") }
            self.status = found.isEmpty ? "Устройства не найдены. Проверь кабель и доверие." : "Устройств найдено: \(found.count)."
        }
    }
    func install() {
        guard let file = selectedFile, !deviceID.isEmpty else { return }
        let device = deviceID
        perform("Проверяем и устанавливаем IPA на iPhone/iPad…", work: {
            let report = try WatchEngine.inspect(file)
            guard report.allowsPhoneInstall else { throw RestoreError("Этот IPA нельзя направлять на iPhone/iPad: \(report.title). Используй отдельную кнопку «На Apple Watch».") }
            try Engine.install(file, device: device)
            return report
        }) { report in
            self.inspection = report
            if !report.components.contains(where: { $0.path == self.watchComponentPath }) {
                self.watchComponentPath = report.components.count == 1 ? report.components[0].path : ""
            }
            self.status = report.kind == .companion ? "IPA установлен на iPhone. Дождись штатной установки на часы или открой Watch → Мои часы → Доступные приложения. Запуск Watch не подтверждён." : "Устройство сообщило об окончании установки. Проверь запуск приложения."
        }
    }
    func reveal() { if let url = try? Engine.archive() { NSWorkspace.shared.open(url) } }
}

struct MainView: View {
    @StateObject private var m = Model()
    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 225)
                .frame(maxHeight: .infinity)
                .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    switch m.section ?? .library {
                    case .library: libraryView
                    case .restore: manualView
                    case .archive: archiveView
                    case .account: accountView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(24)
                Divider()
                HStack(spacing: 9) {
                    if m.busy { ProgressView().controlSize(.small) } else { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                    Text(m.status).font(.caption).lineLimit(2)
                    Spacer()
                    Text("Локальная библиотека").font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { m.startup() }
        .onChange(of: m.selected) { _ in m.resetVersions() }
        .onChange(of: m.manualID) { _ in m.resetVersions() }
        .onChange(of: m.platform) { _ in m.resetLibrary() }
        .alert("Не удалось выполнить операцию", isPresented: Binding(get: { m.error != nil }, set: { if !$0 { m.error = nil } })) { Button("OK") { m.error = nil } } message: { Text(m.error ?? "") }
        .confirmationDialog("Установить выбранный IPA?", isPresented: $m.confirmInstall, titleVisibility: .visible) { Button("Установить") { m.install() }; Button("Отмена", role: .cancel) {} } message: { Text(m.inspection?.kind == .companion ? "Установится полный IPA на iPhone. Если включена автоустановка совместимых приложений, система может перенести Watch-компонент. Подготовь резервную копию данных перед заменой версии." : "iOS может заменить уже установленную версию. Убедись, что данные приложения сохранены.") }
        .confirmationDialog("Установить Watch-компонент?", isPresented: $m.confirmWatchInstall, titleVisibility: .visible) {
            Button("Установить на Apple Watch") { m.installWatch() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Приложение: \(m.currentWatchComponent?.name ?? "—")\nЧасы: \(m.currentDirectWatch?.label ?? "—")\nУстановка может заменить имеющуюся версию. Подпись и лицензия не изменяются; FairPlay может заблокировать запуск. Для App Store IPA с iPhone-частью предпочтительна штатная установка через iPhone.")
        }
        .confirmationDialog("Выйти из Apple Account?", isPresented: $m.confirmLogout, titleVisibility: .visible) { Button("Выйти", role: .destructive) { m.logout() }; Button("Отмена", role: .cancel) {} } message: { Text("Общая сессия ipatool будет удалена; архив IPA сохранится.") }
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                    .resizable().aspectRatio(contentMode: .fit).frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("uxuist").font(.headline)
                    Text("PERSONAL LIBRARY").font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 12).padding(.top, 16)
            VStack(spacing: 4) {
                ForEach(Section.allCases) { section in
                    Button { m.selectSection(section) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: section.icon).frame(width: 20)
                            Text(section.rawValue).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .foregroundColor(m.section == section ? Color.accentColor : Color.primary)
                        .background(RoundedRectangle(cornerRadius: 7).fill(m.section == section ? Color.accentColor.opacity(0.13) : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(m.section == section ? .isSelected : [])
                }
            }.padding(.horizontal, 8).disabled(m.busy)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                Label(m.email.isEmpty ? "Вход не проверен" : m.email, systemImage: "person.crop.circle").lineLimit(1)
                Label(m.devices.isEmpty ? "Нет устройств" : "Устройства: \(m.devices.count)", systemImage: "iphone")
                Text("v0.2.3 · Watch Beta").font(.caption2).foregroundStyle(.tertiary)
            }.font(.caption).foregroundStyle(.secondary).padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                Text("Watch").tag("watchos")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 220)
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
                VStack(spacing: 10) { Image(systemName: "square.grid.2x2").font(.system(size: 36)).foregroundStyle(.secondary); Text("Библиотека пока пуста").font(.headline); Text("Войди в аккаунт и нажми «Обновить».").foregroundStyle(.secondary); Button("Apple Account") { m.selectSection(.account) }.disabled(m.busy) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(m.filtered, selection: $m.selected) {
                    TableColumn("Приложение") { item in HStack { Image(systemName: "app").foregroundStyle(Color.accentColor); Text(item.name).lineLimit(1) } }.width(min: 155, ideal: 240)
                    TableColumn("App ID", value: \.id).width(min: 85, ideal: 110)
                    TableColumn("Версия", value: \.version).width(min: 55, ideal: 75)
                    TableColumn("Приобретено", value: \.date).width(min: 80, ideal: 100)
                }.disabled(m.busy)
                HStack { Text("Показано \(m.filtered.count) / \(m.items.count)" + (m.total.map { " из \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary); Spacer(); Button("Следующая страница") { m.load(true) }.disabled(!m.hasMore || m.busy) }
            }
            if m.platform == "watchos" { Text("Watch: экспериментальная загрузка. Для встроенного компонента сначала установи полный IPA на iPhone.").font(.caption).foregroundStyle(.secondary) }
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
            if m.platform == "watchos" { Text("Watch: встроенный компонент лучше восстанавливать через полный iPhone IPA; прямая установка отдельного компонента — дополнительный режим Xcode.").font(.callout).foregroundStyle(.secondary) }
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
            HStack {
                Button("Импорт IPA…") { m.importIPA() }
                Button("Открыть в Finder") { m.reveal() }
                Spacer()
                Button("Обновить") { m.refreshArchive() }
            }.disabled(m.busy)
            archiveFiles
                .frame(minHeight: 120, maxHeight: .infinity)
            Divider()
            // Keep the device controls visible regardless of the archive size.
            HStack {
                Picker("Устройство", selection: Binding(get: { m.deviceID }, set: { m.selectDevice($0) })) {
                    Text("Не выбрано").tag("")
                    ForEach(m.devices) { d in Text(d.name + " · " + String(d.id.suffix(4))).tag(d.id) }
                }.frame(maxWidth: 310)
                Button("Найти по USB") { m.refreshDevices() }
                Spacer(minLength: 8)
                Button { m.confirmInstall = true } label: { Label("На iPhone / iPad", systemImage: "iphone.and.arrow.forward") }
                    .buttonStyle(.borderedProminent)
                    .disabled(m.selectedFile == nil || m.deviceID.isEmpty || m.busy || m.inspection?.allowsPhoneInstall == false)
            }.disabled(m.busy)
            Text("Подключи и разблокируй iPhone, нажми «Доверять». Для запуска может понадобиться тот же Apple Account в разделе «Медиаматериалы и покупки».")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView {
                watchPanel
                    .padding(1)
            }
            .frame(height: 255)
        }
    }
    var archiveFiles: some View {
        VStack(spacing: 0) {
            if m.archive.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "archivebox").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("Архив пока пуст").font(.headline)
                    Text("Скачай приложение или импортируй свой IPA.").font(.callout).foregroundStyle(.secondary)
                    Button("Импорт IPA…") { m.importIPA() }.disabled(m.busy)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(m.archive, id: \.self) { url in
                            Button { m.selectArchiveFile(url) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "doc.zipper").foregroundStyle(.secondary)
                                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    if m.selectedFile == url { Image(systemName: "checkmark.circle.fill").foregroundColor(Color.accentColor) }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .background(RoundedRectangle(cornerRadius: 6).fill(m.selectedFile == url ? Color.accentColor.opacity(0.13) : Color.clear))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(m.selectedFile == url ? .isSelected : [])
                            .help(url.lastPathComponent)
                        }
                    }.padding(5)
                }.disabled(m.busy)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
    }
    var watchPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Apple Watch · Beta", systemImage: "applewatch").font(.headline)
                Spacer()
                Button("Проверить IPA") { m.inspectSelected() }.disabled(m.selectedFile == nil || m.busy)
                Button("Проверить пару iPhone") { m.probeWatch() }.disabled(m.deviceID.isEmpty || m.busy)
            }
            if m.inspection?.kind == .companion {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Рекомендуется: через iPhone", systemImage: "iphone")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Включи автоустановку в приложении Watch на iPhone. Выбери «На iPhone / iPad» и установи полный IPA; дождись появления приложения на часах. Если оно не установилось, проверь «Доступные приложения».")
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                    Text("Для пакетов App Store это предпочтительный маршрут: прямой запуск Watch-компонента может быть заблокирован FairPlay.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.08)))
            }
            Divider()
            Text(m.watchDiagnostic).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let info = m.inspection {
                Text(info.title).font(.callout.weight(.medium))
                ForEach(info.components.indices, id: \.self) { index in
                    let component = info.components[index]
                    Text(component.name + (component.minimumOS.isEmpty ? "" : " · watchOS от " + component.minimumOS) + (component.bundle.isEmpty ? "" : " · " + component.bundle))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if info.kind == .companion || info.kind == .watchOnly {
                    if info.components.count > 1 {
                        Picker("Компонент", selection: $m.watchComponentPath) {
                            Text("Выбери компонент").tag("")
                            ForEach(info.components, id: \.path) { c in Text(c.name + " · " + c.bundle).tag(c.path) }
                        }.disabled(m.busy)
                    }
                } else if info.kind == .ios {
                    Text("Версия для часов может распространяться отдельно через App Store. Попробуй платформу Watch.").font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Выбери IPA: Watch-компоненты определяются автоматически.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Дополнительно: прямая установка через Xcode", isExpanded: $m.showDirectWatch) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Picker("Apple Watch", selection: Binding(get: { m.directWatchID }, set: { m.selectDirectWatch($0) })) {
                            Text("Не выбраны").tag("")
                            ForEach(m.directWatches) { d in Text(d.label).tag(d.id) }
                        }.frame(maxWidth: 290)
                        Button("Найти через Xcode") { m.findDirectWatches() }
                        Spacer(minLength: 4)
                        Button { m.confirmWatchInstall = true } label: { Label("На Apple Watch", systemImage: "applewatch") }
                            .buttonStyle(.bordered)
                            .disabled(!m.canInstallWatch)
                    }.disabled(m.busy)
                    Text(m.directWatchDiagnostic).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Проверить запуск") { m.launchWatch() }.disabled(!m.canInstallWatch)
                        Spacer()
                    }
                    Text("Нужен полный Xcode 15+ с поддержкой твоей watchOS. Xcode может установить пакет, но watchOS заблокировать его запуск из-за FairPlay или подписи. Проверка запуска отправляет запрос на выбранные часы.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(.top, 6)
            }.disabled(m.busy)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1))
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
