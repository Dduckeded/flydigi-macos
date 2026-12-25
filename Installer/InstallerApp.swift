import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class InstallerAppDelegate: NSObject, NSApplicationDelegate {
    /// A one-window installer must not linger in the Dock after its window is
    /// closed: there is no way to bring it back and it looks like a stray app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct InstallerApp: App {
    @NSApplicationDelegateAdaptor(InstallerAppDelegate.self) private var appDelegate
    @StateObject private var model = InstallerModel()

    var body: some Scene {
        WindowGroup("飞智驱动安装") {
            InstallerView()
                .environmentObject(model)
                .frame(width: 640, height: 480)
        }
        .defaultSize(width: 640, height: 480)
        .windowResizability(.contentSize)
        .commands {
            // The wizard is a single window; a "New Window" command would open
            // a second, independent installer.
            CommandGroup(replacing: .newItem) {}
        }
    }
}

enum InstallerPage: Int, CaseIterable {
    case welcome = 1
    case engine = 2
    case ojd = 3
    case options = 4
    case summary = 5

    var title: String {
        switch self {
        case .welcome: return "欢迎使用飞智驱动安装程序"
        case .engine: return "选择飞智驱动"
        case .ojd: return "OpenJoystickDriver"
        case .options: return "安装选项"
        case .summary: return "安装摘要"
        }
    }
}

enum ActionStatus: String {
    case install = "将安装"
    case update = "将更新"
    case skip = "跳过"
}

struct PlannedAction: Identifiable {
    let id: String
    let name: String
    let status: ActionStatus
    var detail: String = ""
}

final class InstallerModel: ObservableObject {
    @Published var page: InstallerPage = .welcome
    @Published var dropped: URL?
    @Published var engineFolder: URL?
    @Published var targeted = false
    @Published var selectionError: String?
    @Published var installOJD = true
    @Published var appDirectory = "/Applications"
    @Published var launchAfter = true
    @Published var openOJDSettings = true
    @Published var keepEngineSetup = false
    @Published var status = "准备安装"
    @Published var latestLogLine = ""
    @Published var installing = false
    @Published var finished = false
    @Published var failed = false
    @Published var plannedActions: [PlannedAction] = []
    @Published var planning = false
    @Published var planReady = false

    let officialPage = URL(string: "https://space_station.flydigi.com/")!
    let ojdPage = URL(string: "https://openjoystickdriver.net/")!

    private var supportURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/FlydigiMac")
    }

    var engineAlreadyInstalled: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appending(path: "Library/Application Support/FlydigiMac/prefix/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe")
        if FileManager.default.fileExists(atPath: support.path) { return true }
        let bottles = home.appending(path: "Library/Containers/com.franke.Whisky/Bottles")
        let items = (try? FileManager.default.contentsOfDirectory(at: bottles, includingPropertiesForKeys: nil)) ?? []
        return items.contains {
            FileManager.default.fileExists(atPath: $0.appending(path: "drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe").path)
        }
    }

    var hasEngineSelection: Bool {
        dropped != nil || engineFolder != nil
    }

    var selectedEnginePath: String? {
        if let engineFolder { return engineFolder.path }
        if let dropped { return dropped.path }
        return nil
    }

    var appDirectoryError: String? {
        let path = appDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return "请填写飞智空间站的安装位置" }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return "安装位置不存在"
        }
        guard isDirectory.boolValue else { return "安装位置必须是文件夹" }
        guard FileManager.default.isWritableFile(atPath: path) else {
            return "安装位置不可写"
        }
        return nil
    }

    var canContinue: Bool {
        if installing { return false }
        switch page {
        case .welcome, .ojd:
            return true
        case .engine:
            return hasEngineSelection || engineAlreadyInstalled
        case .options:
            return appDirectoryError == nil
        case .summary:
            return !finished && planReady
        }
    }



    func accept(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            selectionError = "找不到所选的飞智引擎"
            return
        }
        if isDirectory.boolValue {
            guard let folder = Self.engineFolder(in: url) else {
                selectionError = "这个文件夹里没有飞智引擎"
                return
            }
            engineFolder = folder
            dropped = nil
            selectionError = nil
            failed = false
            status = "已选择飞智引擎，可以开始安装"
            return
        }
        guard url.pathExtension.lowercased() == "exe" else {
            selectionError = "请选择飞智官方驱动的 .exe 安装包，或已安装的飞智引擎文件夹"
            return
        }
        dropped = url
        engineFolder = nil
        selectionError = nil
        failed = false
        status = "安装包已选好，可以开始安装"
    }

    func chooseEngine() {
        let panel = NSOpenPanel()
        panel.title = "选择飞智引擎"
        panel.message = "选择刚下载的官方安装包，或已经安装好的飞智引擎文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        accept(url)
    }

    func chooseAppDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择安装位置"
        panel.message = "选择飞智空间站要安装到的文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        let current = appDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.fileExists(atPath: current) {
            panel.directoryURL = URL(fileURLWithPath: current)
        } else {
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        appDirectory = url.path
    }

    private static func engineFolder(in url: URL) -> URL? {
        let candidates = [
            url,
            url.appending(path: "Engine"),
            url.appending(path: "Flydigi/Engine"),
            url.appending(path: "Program Files/Flydigi/Engine"),
            url.appending(path: "drive_c/Program Files/Flydigi/Engine"),
        ]
        return candidates.first {
            FileManager.default.fileExists(atPath: $0.appending(path: "xHaptics Engine.exe").path)
        }
    }

    func goBack() {
        guard !installing, let previous = InstallerPage(rawValue: page.rawValue - 1) else { return }
        page = previous
        failed = false
    }

    func goForward() {
        guard canContinue, let next = InstallerPage(rawValue: page.rawValue + 1) else { return }
        page = next
        failed = false
        if next == .summary {
            refreshPlan()
        }
    }

    /// Detection runs off the main thread: `arch -x86_64` and the bottle scan
    /// can take a while and would otherwise freeze the window during the
    /// transition to the summary page.
    func refreshPlan() {
        guard !planning else { return }
        planning = true
        planReady = false
        let snapshot = PlanInput(
            support: supportURL,
            appDirectory: appDirectory.trimmingCharacters(in: .whitespacesAndNewlines),
            installOJD: installOJD,
            engineInstalled: engineAlreadyInstalled,
            bundledWine: FileManager.default.fileExists(
                atPath: Bundle.main.bundleURL
                    .appending(path: "Contents/Resources/wine-slim.tar.xz").path
            ),
            bundledOJD: FileManager.default.fileExists(
                atPath: Bundle.main.bundleURL
                    .appending(path: "Contents/Resources/ojd.tar.xz").path
            )
        )
        DispatchQueue.global(qos: .userInitiated).async {
            let actions = Self.computePlan(snapshot)
            DispatchQueue.main.async {
                self.plannedActions = actions
                self.planning = false
                self.planReady = true
            }
        }
    }

    private struct PlanInput {
        let support: URL
        let appDirectory: String
        let installOJD: Bool
        let engineInstalled: Bool
        let bundledWine: Bool
        let bundledOJD: Bool
    }

    private static func computePlan(_ input: PlanInput) -> [PlannedAction] {
        let support = input.support
        let wineRoot = support.appending(path: "Wine")
        let unix = wineRoot.appending(path: "lib/wine/x86_64-unix")
        let station = URL(fileURLWithPath: input.appDirectory).appending(path: "飞智空间站.app")
        let fm = FileManager.default
        return [
            PlannedAction(id: "rosetta", name: "Rosetta 2", status: rosettaAvailable() ? .update : .install),
            PlannedAction(
                id: "wine",
                name: "Wine 运行环境",
                status: fm.fileExists(atPath: wineRoot.appending(path: "bin/wine").path) ? .update : .install,
                detail: input.bundledWine ? "(随安装包提供)" : ""
            ),
            PlannedAction(id: "engine", name: "飞智官方引擎", status: input.engineInstalled ? .update : .install),
            PlannedAction(
                id: "audio",
                name: "音频回环模块",
                status: fm.fileExists(atPath: unix.appending(path: "winecoreaudio.so").path)
                    && fm.fileExists(atPath: unix.appending(path: "coreaudio-original.so").path)
                    ? .update : .install
            ),
            PlannedAction(
                id: "bridge",
                name: "手柄输入桥接",
                status: fm.fileExists(atPath: support.appending(path: "xinput-bridge").path) ? .update : .install
            ),
            PlannedAction(
                id: "ojd",
                name: "OpenJoystickDriver",
                status: input.installOJD
                    ? (fm.fileExists(atPath: "/Applications/OpenJoystickDriver.app") ? .update : .install)
                    : .skip,
                detail: (input.installOJD && input.bundledOJD) ? "(随安装包提供)" : ""
            ),
            PlannedAction(
                id: "station",
                name: "飞智空间站",
                status: fm.fileExists(atPath: station.path) ? .update : .install
            ),
            PlannedAction(id: "config", name: "配置写入", status: .install),
        ]
    }

    private static func rosettaAvailable() -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        task.arguments = ["-x86_64", "/usr/bin/true"]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    func startInstall() {
        guard appDirectoryError == nil else {
            failed = true
            status = appDirectoryError ?? "安装位置无效"
            return
        }
        installing = true
        failed = false
        finished = false
        latestLogLine = ""
        status = "正在安装"
        let script = Bundle.main.bundleURL.appending(path: "Contents/Resources/install.zsh")
        var env = ProcessInfo.processInfo.environment
        env["FLYDIGI_INSTALL_NONINTERACTIVE"] = "1"
        env["FLYDIGI_PAYLOAD"] = Bundle.main.bundleURL.appending(path: "Contents/Resources/payload").path
        env["FLYDIGI_SKIP_OJD"] = installOJD ? "0" : "1"
        env["FLYDIGI_APP_DIR"] = appDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        env["FLYDIGI_LAUNCH_AFTER"] = launchAfter ? "1" : "0"
        env["FLYDIGI_OPEN_OJD_SETTINGS"] = (installOJD && openOJDSettings) ? "1" : "0"
        env["FLYDIGI_KEEP_ENGINE_SETUP"] = keepEngineSetup ? "1" : "0"
        let resources = Bundle.main.bundleURL.appending(path: "Contents/Resources")
        let bundledWine = resources.appending(path: "wine-slim.tar.xz")
        if FileManager.default.fileExists(atPath: bundledWine.path) {
            env["FLYDIGI_BUNDLED_WINE"] = bundledWine.path
        }
        let bundledOJD = resources.appending(path: "ojd.tar.xz")
        if FileManager.default.fileExists(atPath: bundledOJD.path) {
            env["FLYDIGI_BUNDLED_OJD"] = bundledOJD.path
        }
        if let engineFolder {
            env["FLYDIGI_ENGINE_FOLDER"] = engineFolder.path
        } else if let dropped {
            let inbox = FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/FlydigiMac/incoming")
            try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
            let dest = inbox.appending(path: dropped.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: dropped, to: dest)
                env["FLYDIGI_ENGINE_SETUP"] = dest.path
            } catch {
                installing = false
                failed = true
                status = "无法保存所选的安装包"
                return
            }
        }
        DispatchQueue.global().async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/zsh")
            task.arguments = [script.path]
            task.environment = env
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            let collected = InstallOutputBuffer()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                collected.append(chunk)
                if let line = collected.latestLine, !line.isEmpty {
                    DispatchQueue.main.async {
                        self.latestLogLine = line
                        self.status = line
                    }
                }
            }
            do {
                try task.run()
                task.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil
                let leftover = pipe.fileHandleForReading.readDataToEndOfFile()
                if !leftover.isEmpty { collected.append(leftover) }
                let output = collected.text
                DispatchQueue.main.async {
                    self.installing = false
                    if task.terminationStatus == 0 {
                        self.finished = true
                        self.failed = false
                        self.status = "安装完成。请打开飞智空间站。"
                        self.latestLogLine = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? "安装完成"
                    } else {
                        self.failed = true
                        self.status = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? "安装失败"
                        self.latestLogLine = self.status
                    }
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                DispatchQueue.main.async {
                    self.installing = false
                    self.failed = true
                    self.status = "无法启动安装程序"
                }
            }
        }
    }

    func finish() {
        askToDeleteInstaller()
    }

    func askToDeleteInstaller() {
        let alert = NSAlert()
        alert.messageText = "安装完成"
        alert.informativeText = "要删除这个安装程序吗？"
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "保留")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else {
            NSApp.terminate(nil)
            return
        }
        let installer = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([installer]) { _, error in
            DispatchQueue.main.async {
                if let error {
                    self.failed = true
                    self.status = "安装程序没能删除：\(error.localizedDescription)"
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}

struct InstallerView: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                pageBody
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: 640, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(.headline)
                Text("第 \(model.page.rawValue) 步，共 5 步")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(InstallerPage.allCases, id: \.rawValue) { step in
                    Circle()
                        .fill(step.rawValue <= model.page.rawValue ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var headerTitle: String {
        if model.finished { return "安装完成" }
        if model.installing { return "正在安装" }
        return model.page.title
    }

    @ViewBuilder
    private var pageBody: some View {
        if model.finished {
            completionPage
        } else if model.installing || (model.page == .summary && model.failed) {
            progressPage
        } else {
            switch model.page {
            case .welcome: welcomePage
            case .engine: enginePage
            case .ojd: ojdPage
            case .options: optionsPage
            case .summary: summaryPage
            }
        }
    }

    private var welcomePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("此安装程序会在这台 Mac 上配置飞智触觉驱动。它会使用官方飞智引擎，并通过随附的 Wine 转译层运行。")
            Text("官方引擎安装包无法随本程序分发，需要你在下一步自行提供。")
                .foregroundStyle(.secondary)
        }
    }

    private var enginePage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("请先下载飞智官方驱动，然后把 .exe 安装包或已安装的引擎文件夹拖到下方，或点击选择。")
                .foregroundStyle(.secondary)
            if model.engineAlreadyInstalled {
                Text("这台 Mac 已经装过飞智引擎。这一步可以跳过；如果要更新，仍可重新选择官方安装包。")
                    .foregroundStyle(.secondary)
            }
            Button("打开飞智驱动官方下载页") {
                NSWorkspace.shared.open(model.officialPage)
            }
            dropZone
            if let path = model.selectedEnginePath {
                Text("已选择：\(path)")
                    .textSelection(.enabled)
            } else if model.engineAlreadyInstalled {
                Text("当前未重新选择安装包，将继续使用已安装的飞智引擎。")
                    .foregroundStyle(.secondary)
            }
            if let error = model.selectionError {
                Text(error).foregroundStyle(.red)
            }
        }
    }

    private var ojdPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("同时安装 OpenJoystickDriver", isOn: $model.installOJD)
            VStack(alignment: .leading, spacing: 10) {
                Text("OpenJoystickDriver 是一个虚拟手柄和驱动扩展提供者，用来让 macOS 游戏和手柄框架识别飞智手柄。")
                Text("如果不安装它，只读取标准 macOS 手柄接口的游戏可能看不到这只手柄。")
                Text("它是由其他开发者维护的独立开源项目，不属于飞智软件。项目名称是 OpenJoystickDriver，网站是 https://openjoystickdriver.net/ 。")
                Button("打开 OpenJoystickDriver 网站") {
                    NSWorkspace.shared.open(model.ojdPage)
                }
                Text("安装完成后，需要你在系统设置中授予输入监控权限，并允许 DriverKit 扩展。")
            }
            .foregroundStyle(.secondary)
        }
    }

    private var optionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("飞智空间站安装位置")
            HStack {
                TextField("/Applications", text: $model.appDirectory)
                    .textFieldStyle(.roundedBorder)
                Button("选择...") {
                    model.chooseAppDirectory()
                }
            }
            if let error = model.appDirectoryError {
                Text(error).foregroundStyle(.red)
            }
            Toggle("安装完成后启动飞智空间站", isOn: $model.launchAfter)
            Toggle("安装完成后打开 OpenJoystickDriver 设置", isOn: $model.openOJDSettings)
                .disabled(!model.installOJD)
            Toggle("保留官方驱动安装包副本", isOn: $model.keepEngineSetup)
        }
    }

    private var summaryPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("安装位置：\(model.appDirectory.trimmingCharacters(in: .whitespacesAndNewlines))")
            Text(model.installOJD ? "将同时安装 OpenJoystickDriver。" : "本次不安装 OpenJoystickDriver。")
                .foregroundStyle(.secondary)
            if model.planReady {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.plannedActions) { action in
                        HStack {
                            Text(action.detail.isEmpty ? action.name : "\(action.name) \(action.detail)")
                            Spacer()
                            Text(action.status.rawValue)
                                .foregroundStyle(action.status == .skip ? .secondary : .primary)
                        }
                    }
                }
                .padding(.top, 4)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在检查这台 Mac 上已安装的组件…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
        }
    }

    private var progressPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.installing {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在安装，请稍候。")
                }
            }
            Text(model.latestLogLine.isEmpty ? model.status : model.latestLogLine)
                .foregroundStyle(model.failed ? .red : .secondary)
                .textSelection(.enabled)
            if model.failed, !model.latestLogLine.isEmpty, model.status != model.latestLogLine {
                Text(model.status).foregroundStyle(.red)
            }
        }
    }

    private var completionPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("飞智驱动已经安装完成。")
            Text("请打开飞智空间站。第一次使用时，如系统询问，请允许系统音频录制。")
                .foregroundStyle(.secondary)
            if model.installOJD {
                Text("如需使用手柄，请在系统设置中为 OpenJoystickDriver 允许输入监控和驱动扩展。")
                    .foregroundStyle(.secondary)
            }
            if model.failed {
                Text(model.status).foregroundStyle(.red)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("取消") {
                NSApp.terminate(nil)
            }
            .disabled(model.installing)
            Spacer()
            Button("返回") {
                model.goBack()
            }
            .disabled(model.page == .welcome || model.installing || model.finished)
            if model.finished {
                Button("完成") {
                    model.finish()
                }
                .keyboardShortcut(.defaultAction)
            } else if model.page == .summary {
                Button("安装") {
                    model.startInstall()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.installing || !model.canContinue)
            } else {
                Button("继续") {
                    model.goForward()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canContinue)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(model.targeted ? Color.accentColor : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [7]))
            .background(RoundedRectangle(cornerRadius: 12).fill(model.targeted ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.05)))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 28))
                    Text(model.dropped == nil && model.engineFolder == nil ? "点击这里打开访达，选择飞智引擎" : "可以重新选择飞智引擎")
                    Text("也可以把 .exe 安装包拖进来").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(height: 140)
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture { model.chooseEngine() }
            .onDrop(of: [UTType.fileURL], isTargeted: $model.targeted, perform: handleDrop)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("打开访达并选择飞智引擎")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = item as? URL
            }
            DispatchQueue.main.async {
                if let url { model.accept(url) }
            }
        }
        return true
    }
}

final class InstallOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }

    var latestLine: String? {
        text.split(whereSeparator: \.isNewline).last.map(String.init)
    }
}
