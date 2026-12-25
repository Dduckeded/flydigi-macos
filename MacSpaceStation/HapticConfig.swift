import Foundation

struct HapticConfig: Equatable {
    var raw: [String: Any]

    static func == (lhs: HapticConfig, rhs: HapticConfig) -> Bool {
        NSDictionary(dictionary: lhs.raw).isEqual(to: rhs.raw)
    }

    var enabled: Bool {
        get { raw["enabled"] as? Bool ?? false }
        set { raw["enabled"] = newValue }
    }

    var autoGain: String {
        get { string(["autoGain", "profile"], "auto_gain/default") }
        set { set(["autoGain", "profile"], newValue) }
    }

    var voiceEnabled: Bool {
        get { bool(["voiceVad", "enabled"], true) }
        set { set(["voiceVad", "enabled"], newValue) }
    }

    var voiceProfile: String {
        get { string(["voiceVad", "profile"], "voice_vad/balanced") }
        set { set(["voiceVad", "profile"], newValue) }
    }

    var holdSec: Int {
        get { int(["runtime", "gripActiveHoldSec"], 900) }
        set { set(["runtime", "gripActiveHoldSec"], newValue) }
    }

    var duckPct: Int {
        get { int(["runtime", "triggerDuckGripPct"], 20) }
        set { set(["runtime", "triggerDuckGripPct"], newValue) }
    }

    func lane(_ side: String, _ lane: String) -> [String: Any] {
        (((raw[side] as? [String: Any])?["mix"] as? [String: Any])?[lane] as? [String: Any]) ?? [:]
    }

    mutating func setLane(_ side: String, _ lane: String, enabled: Bool? = nil, gain: Double? = nil, profile: String? = nil) {
        var sideObj = raw[side] as? [String: Any] ?? [:]
        var mix = sideObj["mix"] as? [String: Any] ?? [:]
        var item = mix[lane] as? [String: Any] ?? [:]
        if let enabled { item["enabled"] = enabled }
        if let gain { item["gain"] = gain }
        if let profile { item["profile"] = profile }
        mix[lane] = item
        sideObj["mix"] = mix
        raw[side] = sideObj
    }

    func mode(side: String, audioLane: String) -> String {
        let native = lane(side, "fusion")["enabled"] as? Bool ?? false
        let audio = lane(side, audioLane)["enabled"] as? Bool ?? false
        switch (native, audio) {
        case (false, false): return "off"
        case (true, false): return "pure"
        case (true, true): return "full"
        case (false, true): return "audio"
        }
    }

    mutating func setMode(side: String, audioLane: String, mode: String) {
        switch mode {
        case "pure":
            setLane(side, "fusion", enabled: true)
            setLane(side, audioLane, enabled: false)
        case "full":
            setLane(side, "fusion", enabled: true)
            setLane(side, audioLane, enabled: true)
        case "audio":
            setLane(side, "fusion", enabled: false)
            setLane(side, audioLane, enabled: true)
        default:
            setLane(side, "fusion", enabled: false)
            setLane(side, audioLane, enabled: false)
        }
    }

    private func string(_ path: [String], _ fallback: String) -> String {
        value(path) as? String ?? fallback
    }
    private func bool(_ path: [String], _ fallback: Bool) -> Bool {
        value(path) as? Bool ?? fallback
    }
    private func int(_ path: [String], _ fallback: Int) -> Int {
        if let n = value(path) as? Int { return n }
        if let n = value(path) as? Double { return Int(n) }
        return fallback
    }
    private func value(_ path: [String]) -> Any? {
        var cur: Any = raw
        for key in path {
            guard let dict = cur as? [String: Any], let next = dict[key] else { return nil }
            cur = next
        }
        return cur
    }
    private mutating func set(_ path: [String], _ value: Any) {
        raw = Self.write(raw, path, value)
    }
    private static func write(_ dict: [String: Any], _ path: [String], _ value: Any) -> [String: Any] {
        guard let head = path.first else { return dict }
        var next = dict
        if path.count == 1 {
            next[head] = value
        } else {
            let child = dict[head] as? [String: Any] ?? [:]
            next[head] = write(child, Array(path.dropFirst()), value)
        }
        return next
    }
}

struct ProfileOption: Identifiable, Hashable {
    var id: String
    var name: String
    var detail: String
}

struct GameItem: Identifiable, Hashable {
    var id: String
    var name: String
}

struct Preset: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var builtin: Bool
    var configData: Data

    var config: [String: Any] {
        (try? JSONSerialization.jsonObject(with: configData) as? [String: Any]) ?? [:]
    }
}

enum PresetStore {
    static var url: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/FlydigiMacStation")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "presets.json")
    }

    static func loadCustom() -> [Preset] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Preset].self, from: data)) ?? []
    }

    static func saveCustom(_ presets: [Preset]) {
        let custom = presets.filter { !$0.builtin }
        if let data = try? JSONEncoder().encode(custom) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func builtins() -> [Preset] {
        [
            make("官方默认", defaultConfig()),
            make("声感灵敏", audioSensitive()),
            make("全感饱满", fullTexture()),
            make("纯净原生", pureNative()),
        ]
    }

    private static func make(_ name: String, _ config: [String: Any]) -> Preset {
        let data = (try? JSONSerialization.data(withJSONObject: config)) ?? Data()
        return Preset(id: "builtin-" + name, name: name, builtin: true, configData: data)
    }

    static func defaultConfig() -> [String: Any] {
        [
            "autoGain": ["profile": "auto_gain/responsive"],
            "description": ["en": "", "zh": ""],
            "displayName": ["en": "Default configuration", "zh": "默认配置"],
            "enabled": true,
            "grip": ["mix": [
                "fusion": ["enabled": true, "gain": 0.8, "profile": "fusion_dsp/texture-high"],
                "grip": ["enabled": true, "gain": 0.3, "profile": "grip_dsp/hpss-balanced"],
                "handoverMs": 70,
            ]],
            "id": "global",
            "runtime": [
                "fusionReleaseMs": 100,
                "gripActiveHoldSec": 900,
                "triggerDuckGripPct": 20,
                "triggerDuckUserIndex": -1,
                "triggerMixCurve": 1,
                "triggerMixFullPct": 20,
                "triggerMixStartPct": 10,
            ],
            "schemaVersion": 3,
            "trigger": ["mix": [
                "fusion": ["enabled": true, "gain": 0.6667, "leftWeight": 0.2, "profile": "fusion_dsp/texture-high", "rightWeight": 0.8],
                "handoverMs": 70,
                "trigger": ["enabled": true, "gain": 0.5333, "profile": "trigger_dsp/hpss-punch"],
            ]],
            "voiceVad": ["enabled": true, "profile": "voice_vad/strict"],
        ]
    }

    private static func audioSensitive() -> [String: Any] {
        var c = defaultConfig()
        c["grip"] = ["mix": [
            "fusion": ["enabled": false, "gain": 0.8, "profile": "fusion_dsp/texture-high"],
            "grip": ["enabled": true, "gain": 0.7, "profile": "grip_dsp/hpss-sensitive"],
            "handoverMs": 70,
        ]]
        c["trigger"] = ["mix": [
            "fusion": ["enabled": false, "gain": 0.6667, "leftWeight": 0.2, "profile": "fusion_dsp/texture-high", "rightWeight": 0.8],
            "handoverMs": 70,
            "trigger": ["enabled": true, "gain": 0.7, "profile": "trigger_dsp/hpss-sensitive"],
        ]]
        c["voiceVad"] = ["enabled": true, "profile": "voice_vad/relaxed"]
        c["displayName"] = ["zh": "声感灵敏", "en": "Audio sensitive"]
        return c
    }

    private static func fullTexture() -> [String: Any] {
        var c = defaultConfig()
        c["grip"] = ["mix": [
            "fusion": ["enabled": true, "gain": 0.85, "profile": "fusion_dsp/texture-max"],
            "grip": ["enabled": true, "gain": 0.55, "profile": "grip_dsp/hpss-full-texture"],
            "handoverMs": 70,
        ]]
        c["voiceVad"] = ["enabled": true, "profile": "voice_vad/balanced"]
        c["displayName"] = ["zh": "全感饱满", "en": "Full texture"]
        return c
    }

    private static func pureNative() -> [String: Any] {
        var c = defaultConfig()
        c["grip"] = ["mix": [
            "fusion": ["enabled": true, "gain": 0.8, "profile": "fusion_dsp/native-first"],
            "grip": ["enabled": false, "gain": 0.3, "profile": "grip_dsp/hpss-balanced"],
            "handoverMs": 70,
        ]]
        c["trigger"] = ["mix": [
            "fusion": ["enabled": true, "gain": 0.6667, "leftWeight": 0.2, "profile": "fusion_dsp/native-first", "rightWeight": 0.8],
            "handoverMs": 70,
            "trigger": ["enabled": false, "gain": 0.5333, "profile": "trigger_dsp/hpss-punch"],
        ]]
        c["displayName"] = ["zh": "纯净原生", "en": "Pure native"]
        return c
    }
}
