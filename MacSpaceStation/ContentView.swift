import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var model: StationModel

    var body: some View {
        NavigationSplitView {
            List {
                Section("驱动") {
                    Label(model.engineOnline ? "引擎运行中" : "引擎未运行", systemImage: model.engineOnline ? "checkmark.circle" : "pause.circle")
                    Text(model.controllerName).foregroundStyle(.secondary)
                    Text(model.sessionText).foregroundStyle(.secondary)
                }
                Section("配置范围") {
                    Button("全局") { Task { await model.changeScope("global") } }
                    ForEach(model.games) { game in
                        Button(game.name) {
                            Task { await model.changeScope(game.id) }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    settingsPane
                    Text(model.status).foregroundStyle(.secondary)
                }
                .padding(24)
            }
        }
        .onChange(of: model.draft) { old, new in
            model.handleDraftChange(from: old, to: new)
        }
        .task {
            await model.refresh()
            if CommandLine.arguments.contains("--start-driver") && !model.engineOnline {
                await model.startDriver()
            }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if !model.busy { await model.poll() }
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                guard let window = NSApp.windows.first(where: { $0.title == "飞智空间站" }) ?? NSApp.windows.first else { return }
                window.setContentSize(NSSize(width: 1120, height: 780))
                window.center()
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("飞智空间站").font(.largeTitle.bold())
                Text("当前范围：\(model.scopeTitle)").foregroundStyle(.secondary)
            }
            Spacer()
            Button(model.engineOnline ? "停止驱动" : "启动驱动") {
                Task {
                    if model.engineOnline { await model.stopDriver() }
                    else { await model.startDriver() }
                }
            }
            .disabled(model.busy)
        }
    }

    private var settingsPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            presetBar
            Toggle("启用实时音频触觉", isOn: $model.draft.enabled)
            sideEditor(title: "握把", side: "grip", audioLane: "grip", audioModule: "grip_dsp")
            sideEditor(title: "扳机", side: "trigger", audioLane: "trigger", audioModule: "trigger_dsp")
            generalEditor
        }
        .disabled(model.settingsLocked || model.busy)
        .opacity(model.settingsLocked ? 0.45 : 1)
    }

    private var presetBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("预设").font(.headline)
            Picker("预设", selection: $model.selectedPreset) {
                Text("未选择").tag("")
                ForEach(model.presets) { preset in
                    Text(preset.builtin ? preset.name : "自定义 · \(preset.name)").tag(preset.id)
                }
            }
            .onChange(of: model.selectedPreset) { _, id in
                if let preset = model.presets.first(where: { $0.id == id }) {
                    Task { await model.applyPreset(preset) }
                }
            }
            HStack {
                Button("删除自定义预设") { model.deleteSelectedPreset() }
                    .disabled(!(model.presets.first(where: { $0.id == model.selectedPreset })?.builtin == false))
            }
            HStack {
                TextField("自定义预设名称", text: $model.newPresetName)
                Button("保存当前为预设") { model.saveCustomPreset() }
            }
        }
    }

    private func sideEditor(title: String, side: String, audioLane: String, audioModule: String) -> some View {
        let mode = model.draft.mode(side: side, audioLane: audioLane)
        return GroupBox(title) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("触觉模式", selection: Binding(
                    get: { model.draft.mode(side: side, audioLane: audioLane) },
                    set: { model.draft.setMode(side: side, audioLane: audioLane, mode: $0) }
                )) {
                    Text("关闭").tag("off")
                    Text("纯净模式").tag("pure")
                    Text("全感模式").tag("full")
                    Text("声感模式").tag("audio")
                }
                .pickerStyle(.segmented)
                Text(modeHelp(mode)).font(.caption).foregroundStyle(.secondary)
                if mode == "pure" || mode == "full" {
                    profilePicker("原生震感", module: "fusion_dsp", selection: laneProfile(side, "fusion"))
                    gainSlider("原生震感强度", value: laneGain(side, "fusion"))
                }
                if mode == "audio" || mode == "full" {
                    profilePicker("音频触觉", module: audioModule, selection: laneProfile(side, audioLane))
                    gainSlider("音频触觉强度", value: laneGain(side, audioLane))
                }
            }
            .padding(8)
        }
    }

    private var generalEditor: some View {
        GroupBox("通用设置") {
            VStack(alignment: .leading, spacing: 10) {
                profilePicker("自动增益策略", module: "auto_gain", selection: $model.draft.autoGain)
                Toggle("人声抑制", isOn: $model.draft.voiceEnabled)
                if model.draft.voiceEnabled {
                    profilePicker("人声过滤", module: "voice_vad", selection: $model.draft.voiceProfile)
                }
                Stepper("自动休眠等待 \(model.draft.holdSec) 秒", value: $model.draft.holdSec, in: 0...3600, step: 30)
                Text("设为 0 时关闭自动休眠。手柄无操作达到等待时间后，音频震动会淡出。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("握把衰减 \(model.draft.duckPct)%")
                    Slider(value: Binding(
                        get: { Double(model.draft.duckPct) },
                        set: { model.draft.duckPct = Int($0.rounded()) }
                    ), in: 0...100, step: 1)
                }
                Text("按下扳机时减弱握把震动。0% 不衰减，100% 时按下扳机后握把不震动。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
        }
    }

    private func profilePicker(_ title: String, module: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(model.profiles[module] ?? []) { item in
                Text(item.name).tag(item.id)
            }
        }
    }

    private func gainSlider(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text("\(title) \(Int((value.wrappedValue * 100).rounded()))%")
            Slider(value: value, in: 0...1)
        }
    }

    private func laneProfile(_ side: String, _ lane: String) -> Binding<String> {
        Binding(
            get: { model.draft.lane(side, lane)["profile"] as? String ?? "" },
            set: { model.draft.setLane(side, lane, profile: $0) }
        )
    }

    private func laneGain(_ side: String, _ lane: String) -> Binding<Double> {
        Binding(
            get: {
                if let n = model.draft.lane(side, lane)["gain"] as? Double { return n }
                if let n = model.draft.lane(side, lane)["gain"] as? Int { return Double(n) }
                return 0
            },
            set: { model.draft.setLane(side, lane, gain: $0) }
        )
    }

    private func modeHelp(_ mode: String) -> String {
        switch mode {
        case "pure": return "只在游戏原生震动出现时响应，背景音乐不会单独引起震动。"
        case "full": return "在原生震动之外，空挥和环境音也可以转成震感。"
        case "audio": return "完全由声音驱动，不依赖游戏原生震动。"
        default: return "关闭这一侧的原生增强和音频补充。"
        }
    }
}
