import Foundation

final class EngineClient {
    static let base = URL(string: "http://127.0.0.1:18757")!
    private var token: String?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.5
        config.timeoutIntervalForResource = 3
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func connect(timeout: TimeInterval = 2.5) async throws {
        var req = URLRequest(url: Self.base.appending(path: "/api/engine/version"))
        req.timeoutInterval = timeout
        req.setValue("space-station-web", forHTTPHeaderField: "X-Client-Name")
        req.setValue("1", forHTTPHeaderField: "X-Protocol-Version")
        req.setValue("https://space_station.flydigi.com", forHTTPHeaderField: "Origin")
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw EngineError.timeout
        }
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw EngineError.offline }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let access = obj?["accessToken"] as? String else { throw EngineError.offline }
        token = access
    }

    func get(_ path: String) async throws -> [String: Any] {
        try await send(path, method: "GET", body: nil)
    }

    func put(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        try await send(path, method: "PUT", body: body)
    }

    private func send(_ path: String, method: String, body: [String: Any]?) async throws -> [String: Any] {
        guard let token else { throw EngineError.offline }
        var req = URLRequest(url: Self.base.appending(path: path))
        req.timeoutInterval = 2.5
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("space-station-web", forHTTPHeaderField: "X-Client-Name")
        req.setValue("1", forHTTPHeaderField: "X-Protocol-Version")
        req.setValue("https://space_station.flydigi.com", forHTTPHeaderField: "Origin")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw EngineError.timeout
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else {
            let message = obj["message"] as? String ?? "请求失败 \(code)"
            throw EngineError.message(message)
        }
        return obj
    }
}

enum EngineError: LocalizedError {
    case offline
    case timeout
    case message(String)
    var errorDescription: String? {
        switch self {
        case .offline: return "引擎未运行"
        case .timeout: return "引擎没有响应"
        case .message(let text): return text
        }
    }
}

enum DriverLauncher {
    static var root: URL { InstallConfig.current.support }
    static var prefix: URL { InstallConfig.current.prefix }
    static var wineRoot: URL { InstallConfig.current.wineRoot }
    static var bridgeBinary: URL { InstallConfig.current.bridge }

    static func engineRunning() -> Bool {
        for line in processList().split(separator: "\n") {
            let text = String(line)
            if text.contains("xHaptics Engine.exe") && !text.contains("/bin/wine ") && !text.contains("/wine64 ") {
                return true
            }
        }
        return false
    }

    static func bridgeRunning() -> Bool {
        processList().contains(bridgeBinary.path)
    }

    static func serverRunning() -> Bool {
        for line in processList().split(separator: "\n") {
            let text = String(line)
            if text.contains(wineRoot.path) && text.contains("wineserver") {
                return true
            }
        }
        return false
    }

    static func prefixSessionRunning() -> Bool {
        !prefixProcessIDs(includeServer: true).isEmpty
    }

    static func warmServer() {
        if serverRunning() { return }
        let server = wineRoot.appending(path: "bin/wineserver").path
        let command = """
        export WINEPREFIX=\(quote(prefix.path))
        export PATH=\(quote(wineRoot.appending(path: "bin").path)):$PATH
        export DYLD_FALLBACK_LIBRARY_PATH=\(quote(wineRoot.appending(path: "lib").path))
        export WINEMSYNC=1
        export WINEDEBUG=-all
        \(quote(server)) -p >/dev/null 2>&1 || true
        """
        try? spawn(command)
    }

    static func start() throws {
        let launchLock = acquireLaunchLock()
        defer { releaseLaunchLock(launchLock) }
        let bridge = bridgeBinary
        let state = prefix.appending(path: "drive_c/flydigi-xinput.bin")
        if bridgeRunning() && !bridgeStateFresh(state) {
            stopBridge()
        }
        if !bridgeRunning() {
            try spawn("nohup \(quote(bridge.path)) \(quote(state.path)) >> \(quote(root.appending(path: "xinput-bridge.log").path)) 2>&1 &")
        }
        if engineRunning() { return }
        warmServer()
        let wine = wineRoot.appending(path: "bin/wine").path
        let log = root.appending(path: "loopback.log").path
        let command = """
        export WINEPREFIX=\(quote(prefix.path))
        export PATH=\(quote(wineRoot.appending(path: "bin").path)):$PATH
        export DYLD_FALLBACK_LIBRARY_PATH=\(quote(wineRoot.appending(path: "lib").path))
        export WINEMSYNC=1
        export WINEDLLOVERRIDES='winemenubuilder.exe=d;winebrowser.exe=d;xinput1_4=n;xinput1_3=n;xinput9_1_0=n;d3d11=b;dxgi=b'
        export WINEDEBUG=-all
        cd \(quote(root.path))
        nohup \(quote(wine)) 'C:\\Program Files\\Flydigi\\Engine\\xHaptics Engine.exe' >> \(quote(log)) 2>&1 &
        """
        try spawn(command)
    }

    private static func acquireLaunchLock() -> Int32? {
        let path = root.appending(path: "engine-launch.lock").path
        FileManager.default.createFile(atPath: path, contents: nil)
        let fd = open(path, O_RDWR)
        guard fd >= 0 else { return nil }
        let deadline = Date().addingTimeInterval(10)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if Date() >= deadline {
                close(fd)
                return nil
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return fd
    }

    private static func releaseLaunchLock(_ fd: Int32?) {
        guard let fd, fd >= 0 else { return }
        _ = flock(fd, LOCK_UN)
        close(fd)
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func spawn(_ command: String) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-c", command]
        try task.run()
        task.waitUntilExit()
        if task.terminationStatus != 0 {
            throw EngineError.message("启动命令失败")
        }
    }

    static func stop(killServer: Bool = false) {
        signalPrefix(SIGTERM, includeServer: killServer)
        Thread.sleep(forTimeInterval: 0.4)
        let stillUp = killServer
            ? (engineRunning() || bridgeRunning() || prefixSessionRunning())
            : (engineRunning() || bridgeRunning())
        if stillUp { signalPrefix(SIGKILL, includeServer: killServer) }
    }

    private static func signalPrefix(_ signal: Int32, includeServer: Bool) {
        for pid in prefixProcessIDs(includeServer: includeServer) { kill(pid, signal) }
    }

    private static func prefixProcessIDs(includeServer: Bool) -> [Int32] {
        var ids: [Int32] = []
        let prefixPath = prefix.path
        for line in processList().split(separator: "\n") {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            guard let pid = text.split(separator: " ", maxSplits: 1).first.flatMap({ Int32($0) }) else { continue }
            let command = text.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            let isEngineOrBridge = command.contains("xHaptics Engine.exe")
                || command.contains(bridgeBinary.path)
            if isEngineOrBridge {
                ids.append(pid)
                continue
            }
            if includeServer {
                let isServer = command.contains(wineRoot.path) && command.contains("wineserver")
                if isServer || (command.contains(".exe") && workingDirectory(of: pid)?.hasPrefix(prefixPath) == true) {
                    ids.append(pid)
                }
            }
        }
        return ids
    }

    private static func bridgeStateFresh(_ state: URL) -> Bool {
        guard let data = try? Data(contentsOf: state), data.count >= 30 else { return false }
        let updated = data.subdata(in: 22..<30).withUnsafeBytes { $0.load(as: UInt64.self) }
        let now = UInt64(Date().timeIntervalSince1970 * 1000)
        return now >= updated && now - updated < 2000
    }

    private static func stopBridge() {
        for line in processList().split(separator: "\n") {
            let text = String(line)
            guard text.contains(bridgeBinary.path) else { continue }
            if let pid = text.split(separator: " ", maxSplits: 1).first.flatMap({ Int32($0) }) {
                kill(pid, SIGTERM)
            }
        }
        Thread.sleep(forTimeInterval: 0.2)
    }

    private static func workingDirectory(of pid: Int32) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-a", "-p", String(pid), "-d", "cwd", "-Fn"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.split(separator: "\n").first(where: { $0.hasPrefix("n") }).map { String($0.dropFirst()) }
    }

    private static func processList() -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axo", "pid=,command="]
        let pipe = Pipe()
        task.standardOutput = pipe
        try? task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func launchDetached(_ exe: String, arguments: [String], log: String, environment: [String: String]? = nil, cwd: String? = nil) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: exe)
        task.arguments = arguments
        if let environment { task.environment = environment }
        if let cwd { task.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        FileManager.default.createFile(atPath: log, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: log))
        try handle.seekToEnd()
        task.standardOutput = handle
        task.standardError = handle
        try task.run()
    }
}

struct InstallConfig {
    var support: URL
    var wineRoot: URL
    var prefix: URL
    var bridge: URL

    static var current: InstallConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fallbackSupport = home.appending(path: "Documents/FlydigiLoopback")
        let fallback = InstallConfig(
            support: fallbackSupport,
            wineRoot: fallbackSupport.appending(path: "Wine"),
            prefix: home.appending(path: "Library/Containers/com.franke.Whisky/Bottles/B910514B-BA1F-43EA-8758-2B73F4394EFA"),
            bridge: fallbackSupport.appending(path: "xinput-bridge")
        )
        let file = home.appending(path: "Library/Application Support/FlydigiMac/config.json")
        guard let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let support = obj["support"], let wine = obj["wineRoot"],
              let prefix = obj["prefix"], let bridge = obj["bridge"] else { return fallback }
        return InstallConfig(
            support: URL(fileURLWithPath: support),
            wineRoot: URL(fileURLWithPath: wine),
            prefix: URL(fileURLWithPath: prefix),
            bridge: URL(fileURLWithPath: bridge)
        )
    }

    static func engineDataRoot(prefix: URL) -> URL? {
        let users = prefix.appending(path: "drive_c/users")
        let names = (try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? []
        let candidates = names.map {
            $0.appending(path: "AppData/Roaming/Flydigi/xHaptics Engine")
        }.filter { FileManager.default.fileExists(atPath: $0.path) }
        return candidates.max { lhs, rhs in
            configDate(lhs) < configDate(rhs)
        }
    }

    private static func configDate(_ root: URL) -> Date {
        let file = root.appending(path: "realtime-audio/configurations/global.json")
        return (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
