import Foundation
import SwiftUI

@MainActor
final class StationModel: ObservableObject {
    @Published var engineOnline = false
    @Published var controllerName = "未连接"
    @Published var sessionText = "未启动"
    @Published var scope = "global"
    @Published var games: [GameItem] = []
    @Published var profiles: [String: [ProfileOption]] = [:]
    @Published var draft = HapticConfig(raw: PresetStore.defaultConfig())
    @Published var revision = 0
    @Published var presets: [Preset] = PresetStore.builtins() + PresetStore.loadCustom()
    @Published var selectedPreset = ""
    @Published var status = "正在检查驱动"
    @Published var busy = false
    @Published var settingsLocked = false
    @Published var newPresetName = ""

    private let client = EngineClient()
    private var savedDraft = HapticConfig(raw: PresetStore.defaultConfig())
    private var loadedScope = ""
    private var hydrating = false
    private var syncing = false
    private var pendingSliderSync = false
    private var sliderTask: Task<Void, Never>?

    var scopeTitle: String {
        if scope == "global" { return "全局" }
        return games.first(where: { $0.id == scope })?.name ?? scope
    }

    func refresh() async {
        await refreshStatus(reloadConfig: true)
        if !engineOnline {
            Task.detached { DriverLauncher.warmServer() }
        }
    }

    func poll() async {
        if DriverLauncher.engineRunning() {
            await refreshStatus(reloadConfig: false)
            await keepDriverInSync()
        } else if engineOnline {
            engineOnline = false
            sessionText = "驱动未运行"
            controllerName = "未连接"
            status = "驱动已停止"
        }
    }

    func startDriver() async {
        busy = true
        status = "正在启动驱动"
        do {
            if DriverLauncher.engineRunning() {
                status = "正在重启上次的驱动进程"
                await Task.detached { DriverLauncher.stop(killServer: true) }.value
                try await Task.sleep(nanoseconds: 300_000_000)
            }
            try await Task.detached { try DriverLauncher.start() }.value
            var ready = false
            var sawEngine = false
            var engineExited = false
            let deadline = Date().addingTimeInterval(90)
            while Date() < deadline {
                try await Task.sleep(nanoseconds: 250_000_000)
                if DriverLauncher.engineRunning() {
                    sawEngine = true
                    status = "正在等待引擎响应"
                    do {
                        try await client.connect(timeout: 0.8)
                        ready = true
                        break
                    } catch {
                        status = "正在等待引擎响应"
                    }
                } else if sawEngine {
                    engineExited = true
                    break
                } else {
                    status = "正在启动驱动"
                }
            }
            await refresh()
            if ready {
                await pushDraft(lockUI: false, announce: false)
                status = "已连接本地引擎"
            } else if engineExited || !DriverLauncher.engineRunning() {
                status = "引擎启动后退出，请查看 loopback.log"
            }
        } catch {
            status = error.localizedDescription
        }
        busy = false
    }

    func stopDriver() async {
        busy = true
        await Task.detached { DriverLauncher.stop(killServer: false) }.value
        try? await Task.sleep(nanoseconds: 250_000_000)
        await refresh()
        busy = false
    }

    func handleDraftChange(from old: HapticConfig, to new: HapticConfig) {
        guard !hydrating, old != new else { return }
        if settingsLocked { return }
        if Self.onlySlidersChanged(from: old, to: new) {
            scheduleSliderSync()
        } else {
            Task { await pushDraft(lockUI: true, announce: true) }
        }
    }

    func applyPreset(_ preset: Preset) async {
        guard !settingsLocked else { return }
        var config = preset.config
        config["enabled"] = draft.enabled
        config["id"] = scope
        let next = HapticConfig(raw: config)
        guard next != draft || selectedPreset != preset.id else { return }
        hydrating = true
        draft = next
        selectedPreset = preset.id
        hydrating = false
        await pushDraft(lockUI: true, announce: true)
    }

    func changeScope(_ next: String) async {
        guard scope != next else { return }
        scope = next
        loadedScope = ""
        await refreshStatus(reloadConfig: true)
    }

    func saveCustomPreset() {
        let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let data = (try? JSONSerialization.data(withJSONObject: draft.raw)) ?? Data()
        let preset = Preset(id: UUID().uuidString, name: name, builtin: false, configData: data)
        presets.removeAll { !$0.builtin && $0.name == name }
        presets.append(preset)
        PresetStore.saveCustom(presets)
        selectedPreset = preset.id
        newPresetName = ""
        status = "已保存预设 \(name)"
    }

    func deleteSelectedPreset() {
        guard let preset = presets.first(where: { $0.id == selectedPreset }), !preset.builtin else { return }
        presets.removeAll { $0.id == preset.id }
        PresetStore.saveCustom(presets)
        selectedPreset = ""
        status = "已删除预设 \(preset.name)"
    }

    private func refreshStatus(reloadConfig: Bool) async {
        if profiles.isEmpty { loadLocalProfiles() }
        if games.isEmpty { loadLocalGames() }
        let running = DriverLauncher.engineRunning()
        guard running else {
            engineOnline = false
            sessionText = "驱动未运行"
            controllerName = "未连接"
            if loadedScope != scope { loadLocalConfig() }
            status = "驱动未运行，当前显示空间站里的设置"
            return
        }
        do {
            try await client.connect()
            let statusObj = try await client.get("/api/xhaptics/status")
            let hid = statusObj["hid"] as? [String: Any]
            controllerName = (hid?["connected"] as? Bool == true) ? "Flydigi APEX 6 已连接" : "手柄未连接"
            let session = statusObj["session"] as? [String: Any]
            let state = session?["state"] as? String ?? "未知"
            let backend = session?["activeBackend"] as? String ?? ""
            sessionText = backend.isEmpty ? state : "\(state) · \(backend)"
            if games.isEmpty { try await loadGames() }
            if profiles.isEmpty { try await loadProfiles() }
            if loadedScope != scope || (reloadConfig && loadedScope.isEmpty) {
                try await loadConfig()
            }
            engineOnline = true
            if status == "正在检查驱动" || status == "已连接本地引擎" || status.hasPrefix("引擎") || status.hasPrefix("驱动") {
                status = "已连接本地引擎"
            }
        } catch {
            engineOnline = false
            if profiles.isEmpty { loadLocalProfiles() }
            if loadedScope != scope { loadLocalConfig() }
            status = DriverLauncher.engineRunning() ? "引擎没有响应，可重新启动驱动" : "驱动未运行，当前显示空间站里的设置"
        }
    }

    func loadConfig() async throws {
        let path = "/api/v1/xhaptics/realtime-audio/configurations/\(scope)"
        let snap = try await client.get(path)
        guard let config = snap["config"] as? [String: Any] else { throw EngineError.message("配置为空") }
        hydrating = true
        draft = HapticConfig(raw: config)
        savedDraft = draft
        loadedScope = scope
        revision = snap["revision"] as? Int ?? 0
        hydrating = false
    }

    private func scheduleSliderSync() {
        pendingSliderSync = true
        sliderTask?.cancel()
        sliderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard let self, !Task.isCancelled else { return }
            await self.pushDraft(lockUI: false, announce: false)
        }
    }

    private func keepDriverInSync() async {
        guard engineOnline, loadedScope == scope, !syncing, !settingsLocked, !hydrating else { return }
        do {
            let path = "/api/v1/xhaptics/realtime-audio/configurations/\(scope)"
            let snap = try await client.get(path)
            revision = snap["revision"] as? Int ?? revision
            guard let config = snap["config"] as? [String: Any] else { return }
            if HapticConfig(raw: config) != savedDraft {
                await pushDraft(lockUI: false, announce: false)
            }
        } catch {
            status = "驱动同步检查失败，稍后重试"
        }
    }

    private func pushDraft(lockUI: Bool, announce: Bool) async {
        if syncing {
            if !lockUI { pendingSliderSync = true }
            return
        }
        syncing = true
        if lockUI { settingsLocked = true }
        pendingSliderSync = false
        let outgoing = draft
        do {
            if !engineOnline { try await client.connect() }
            try await putDraft(outgoing)
            savedDraft = outgoing
            loadedScope = scope
            engineOnline = true
            if announce { status = "已同步到\(scopeTitle)" }
            else if status.hasPrefix("已同步") || status == "已连接本地引擎" || status.hasPrefix("正在同步") {
                status = "已连接本地引擎"
            }
        } catch {
            status = error.localizedDescription
        }
        if lockUI { settingsLocked = false }
        syncing = false
        if pendingSliderSync || draft != savedDraft {
            let sliderOnly = Self.onlySlidersChanged(from: savedDraft, to: draft) || pendingSliderSync
            pendingSliderSync = false
            if sliderOnly {
                scheduleSliderSync()
            } else if draft != savedDraft {
                await pushDraft(lockUI: true, announce: true)
            }
        }
    }

    private func putDraft(_ outgoing: HapticConfig) async throws {
        var config = outgoing.raw
        config["id"] = scope
        let path = "/api/v1/xhaptics/realtime-audio/configurations/\(scope)"
        do {
            let snap = try await client.put(path, body: ["config": config, "expectedRevision": revision])
            revision = snap["revision"] as? Int ?? revision
        } catch {
            let snap = try await client.get(path)
            revision = snap["revision"] as? Int ?? revision
            let retry = try await client.put(path, body: ["config": config, "expectedRevision": revision])
            revision = retry["revision"] as? Int ?? revision
        }
    }

    private static func onlySlidersChanged(from old: HapticConfig, to new: HapticConfig) -> Bool {
        sliderNeutral(old) == sliderNeutral(new) && old != new
    }

    private static func sliderNeutral(_ config: HapticConfig) -> HapticConfig {
        var next = config
        next.duckPct = 0
        for side in ["grip", "trigger"] {
            for lane in ["fusion", "grip", "trigger"] {
                next.setLane(side, lane, gain: 0)
            }
        }
        return next
    }

    private func loadGames() async throws {
        let obj = try await client.get("/api/v1/xhaptics/games")
        let items = obj["games"] as? [[String: Any]] ?? []
        games = items.compactMap { item in
            let backends = item["supportedBackends"] as? [String] ?? []
            guard backends.contains("realtime-audio") else { return nil }
            let id = item["gameId"] as? String ?? ""
            let name = item["displayName"] as? String ?? id
            guard !id.isEmpty else { return nil }
            return GameItem(id: id, name: name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func loadLocalConfig() {
        guard let engineRoot = InstallConfig.engineDataRoot(prefix: DriverLauncher.prefix) else { return }
        let file = engineRoot.appending(path: "realtime-audio/configurations/global.json")
        guard scope == "global",
              let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let config = obj["config"] as? [String: Any] else { return }
        hydrating = true
        draft = HapticConfig(raw: config)
        savedDraft = draft
        loadedScope = scope
        revision = obj["revision"] as? Int ?? revision
        hydrating = false
    }

    private func loadLocalProfiles() {
        guard let engineRoot = InstallConfig.engineDataRoot(prefix: DriverLauncher.prefix) else { return }
        let root = engineRoot.appending(path: "realtime-audio/resources")
        guard let selectionData = try? Data(contentsOf: root.appending(path: "selection.json")),
              let selection = try? JSONSerialization.jsonObject(with: selectionData) as? [String: Any],
              let current = selection["current"] as? String else { return }
        let profileRoot = root.appending(path: current).appending(path: "dsp_profiles")
        var next: [String: [ProfileOption]] = [:]
        for module in ["auto_gain", "fusion_dsp", "grip_dsp", "trigger_dsp", "voice_vad"] {
            let dir = profileRoot.appending(path: module)
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            next[module] = files.filter { $0.pathExtension == "json" }.compactMap { url in
                guard let data = try? Data(contentsOf: url),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                let id = obj["id"] as? String ?? url.deletingPathExtension().lastPathComponent
                return ProfileOption(
                    id: "\(module)/\(id)",
                    name: obj["displayName"] as? String ?? id,
                    detail: obj["description"] as? String ?? ""
                )
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        profiles = next
    }

    private func loadLocalGames() {
        guard let engineRoot = InstallConfig.engineDataRoot(prefix: DriverLauncher.prefix) else { return }
        let file = engineRoot.appending(path: "config/xhaptics_game_status.json")
        guard let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["games"] as? [[String: Any]] else { return }
        games = items.compactMap { item in
            let backends = item["supportedBackends"] as? [String] ?? []
            guard backends.contains("realtime-audio") else { return nil }
            let id = item["gameId"] as? String ?? ""
            let name = item["displayName"] as? String ?? id
            guard !id.isEmpty else { return nil }
            return GameItem(id: id, name: name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func loadProfiles() async throws {
        let obj = try await client.get("/api/v1/xhaptics/realtime-audio/resources")
        let modules = obj["modules"] as? [String: [[String: Any]]] ?? [:]
        var next: [String: [ProfileOption]] = [:]
        for (module, items) in modules {
            next[module] = items.map {
                let id = $0["id"] as? String ?? ""
                return ProfileOption(
                    id: "\(module)/\(id)",
                    name: $0["displayName"] as? String ?? id,
                    detail: $0["description"] as? String ?? ""
                )
            }
        }
        profiles = next
    }
}
