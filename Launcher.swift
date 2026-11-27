import AppKit
import Darwin
import SwiftUI

struct FightcadeInstallation {
    let bundle: URL

    var resources: URL { bundle.appendingPathComponent("Contents/Resources") }
    var emulator: URL { bundle.appendingPathComponent("Contents/MacOS/emulator/fbneo") }
    var wineBin: URL { resources.appendingPathComponent("wine/bin") }
    var wine: URL { wineBin.appendingPathComponent("wine32on64") }
    var prefix: URL { resources.appendingPathComponent(".wine32") }
    var romDirectory: URL { emulator.appendingPathComponent("ROMs") }
    var executable: URL { emulator.appendingPathComponent("fcadefbneo.exe") }

    var isUsable: Bool {
        let files = FileManager.default
        return files.isExecutableFile(atPath: wine.path) &&
            files.isReadableFile(atPath: executable.path)
    }

    static func locate(savedPath: String) -> Self? {
        let paths: [String?] = [
            savedPath,
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.fightcade2")?.path,
            "/Applications/FightCade2.app"
        ]
        return paths.compactMap { path -> Self? in
            guard let path, !path.isEmpty else { return nil }
            return Self(bundle: URL(fileURLWithPath: path))
        }.first(where: \.isUsable)
    }

    func availableGames() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: romDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        let games = urls.compactMap { url -> String? in
            let name = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension.lowercased() == "zip", Self.acceptsGame(name),
                  name.lowercased() != "neogeo" else { return nil }
            return name
        }
        return Array(Set(games)).sorted()
    }

    static func acceptsGame(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 64 && name.utf8.allSatisfy {
            (48...57).contains($0) || (97...122).contains($0) || $0 == 95
        }
    }

    func process(game: String, peer: String, player: Player,
                 diagnostic: Bool, output: FileHandle) -> Process {
        let process = Process()
        process.executableURL = wine
        process.currentDirectoryURL = emulator
        process.arguments = [executable.path, player.directArgument(game: game, peer: peer), "-w"]

        var environment = ProcessInfo.processInfo.environment
        environment["WINEPREFIX"] = prefix.path
        environment["WINESERVER"] = wineBin.appendingPathComponent("wineserver").path
        environment["WINEDEBUG"] = diagnostic ? "-all,+timestamp,+winsock" : "-all"
        environment["PATH"] = wineBin.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        process.environment = environment
        process.standardOutput = output
        process.standardError = output
        return process
    }
}

enum Player: Int, CaseIterable, Identifiable {
    case one, two

    var id: Int { rawValue }
    var name: String { self == .one ? "P1" : "P2" }
    var localPort: Int { 7000 + rawValue }
    var peerPort: Int { 7001 - rawValue }

    func directArgument(game: String, peer: String) -> String {
        "quark:direct,\(game),\(localPort),\(peer),\(peerPort),\(rawValue),0"
    }
}

func validPeer(_ value: String) -> String? {
    let address = value.trimmingCharacters(in: .whitespacesAndNewlines)
    var parsed = in_addr()
    guard inet_pton(AF_INET, address, &parsed) == 1 else { return nil }
    let first = UInt32(bigEndian: parsed.s_addr) >> 24
    guard first != 0, first != 127, first < 224 else { return nil }
    return address
}

struct LocalAddress: Identifiable {
    let interface: String
    let address: String
    var id: String { interface + ":" + address }

    static func current() -> [Self] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { pointer in
            let item = pointer.pointee
            guard let socketAddress = item.ifa_addr,
                  socketAddress.pointee.sa_family == UInt8(AF_INET),
                  item.ifa_flags & UInt32(IFF_UP) != 0,
                  item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { return nil }
            let interface = String(cString: item.ifa_name)
            guard interface.hasPrefix("en") || interface.hasPrefix("bridge") else { return nil }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socketAddress, socklen_t(socketAddress.pointee.sa_len),
                              &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
            return Self(interface: interface, address: String(cString: host))
        }.sorted { $0.interface.localizedStandardCompare($1.interface) == .orderedAscending }
    }
}

@main
struct FBNeoLANLauncher: App {
    var body: some Scene {
        Window("FBNeo LAN Launcher", id: "launcher") {
            LauncherView()
        }
        .windowResizability(.contentSize)
    }
}

struct LauncherView: View {
    @AppStorage("fightcadePath") private var savedPath = ""
    @AppStorage("lastGame") private var lastGame = ""
    @AppStorage("lastPeer") private var peer = ""
    @AppStorage("lastPlayer") private var player = Player.one
    @State private var installation: FightcadeInstallation?
    @State private var addresses: [LocalAddress] = []
    @State private var games: [String] = []
    @State private var game = ""
    @State private var running: Process?
    @State private var diagnostic = false
    @State private var logURL: URL?
    @State private var status = ""
    @State private var hasError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 47, height: 47)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("FBNeo LAN Launcher").font(.title2.bold())
                    Text("Fightcade 遊戲的區網對戰").foregroundStyle(.secondary)
                }
                Spacer()
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("Fightcade").frame(width: 92, alignment: .leading)
                        Text(installation?.bundle.lastPathComponent ?? "找不到 Fightcade 2")
                            .foregroundStyle(.secondary).lineLimit(1)
                            .help(installation?.bundle.path ?? "")
                        Spacer()
                        Button("選擇 App…", action: chooseInstallation)
                        Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                            .help("重新讀取遊戲及內網 IP")
                            .accessibilityLabel("重新讀取")
                    }
                    HStack {
                        Text("遊戲").frame(width: 92, alignment: .leading)
                        Picker("遊戲", selection: $game) {
                            if games.isEmpty { Text("找不到 FBNeo 遊戲").tag("") }
                            ForEach(games, id: \.self) { name in
                                Text(name == "kof97t" ? "拳皇 ’97 隨機優化版 (kof97t)" : name).tag(name)
                            }
                        }.labelsHidden()
                    }
                }.padding(8)
            }.disabled(running != nil)

            GroupBox {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top) {
                        Text("我的內網 IP").frame(width: 92, alignment: .leading)
                        VStack(alignment: .leading, spacing: 5) {
                            if addresses.isEmpty {
                                Text("未偵測到 IPv4").foregroundStyle(.secondary)
                            }
                            ForEach(addresses) { local in
                                HStack {
                                    Text(local.address).font(.system(.body, design: .monospaced))
                                        .textSelection(.enabled)
                                    Text(local.interface).foregroundStyle(.secondary)
                                    Button("複製") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(local.address, forType: .string)
                                    }.buttonStyle(.borderless)
                                }
                            }
                        }
                        Spacer()
                    }
                    HStack {
                        Text("對方內網 IP").frame(width: 92, alignment: .leading)
                        TextField("例如 192.168.1.25", text: $peer)
                            .accessibilityLabel("對方內網 IP")
                            .font(.system(.body, design: .monospaced))
                            .disabled(running != nil)
                    }
                    HStack {
                        Text("我的玩家位置").frame(width: 92, alignment: .leading)
                        Picker("我的玩家位置", selection: $player) {
                            ForEach(Player.allCases) { Text($0.name).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 124)
                            .disabled(running != nil)
                        Text("你們一人選 P1，另一人選 P2。")
                            .foregroundStyle(.secondary)
                    }
                    Toggle("記錄連線診斷", isOn: $diagnostic)
                        .disabled(running != nil)
                }.padding(8)
            }

            HStack(alignment: .center, spacing: 10) {
                if running != nil { ProgressView().controlSize(.small) }
                Text(status.isEmpty ? "兩邊選同一款遊戲，互填 IP，再各自啟動。" : status)
                    .foregroundColor(hasError ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let logURL {
                    Button("日誌") { NSWorkspace.shared.open(logURL) }
                }
                Button("啟動對戰", action: launch)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(running != nil || game.isEmpty || installation == nil)
            }
        }
        .padding(24)
        .frame(width: 555)
        .onAppear(perform: refresh)
    }

    private func chooseInstallation() {
        let panel = NSOpenPanel()
        panel.title = "選擇 FightCade2.app"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let selected = FightcadeInstallation(bundle: url)
        guard selected.isUsable else {
            showError("這個 App 裡找不到 FBNeo 或 Fightcade 內附的 Wine。")
            return
        }
        savedPath = url.path
        refresh()
    }

    private func refresh() {
        installation = FightcadeInstallation.locate(savedPath: savedPath)
        games = installation?.availableGames() ?? []
        let preferred = game.isEmpty ? lastGame : game
        if games.contains(preferred) {
            game = preferred
        } else {
            game = games.contains("kof97t") ? "kof97t" : (games.first ?? "")
        }
        addresses = LocalAddress.current()
        hasError = false
        status = ""
    }

    private func showError(_ message: String) {
        hasError = true
        status = message
    }

    private func launch() {
        guard running == nil, let installation, installation.isUsable,
              installation.availableGames().contains(game) else {
            showError("找不到遊戲或 Fightcade 安裝，請重新讀取。")
            return
        }
        guard let host = validPeer(peer) else {
            showError("請填對方電腦的 IPv4 位址，例如 192.168.1.25。")
            return
        }
        guard !addresses.contains(where: { $0.address == host }) else {
            showError("這是本機的 IP。請換成對方電腦顯示的 IP。")
            return
        }
        guard FileManager.default.fileExists(atPath: installation.prefix.appendingPathComponent("system.reg").path) else {
            showError("請先到 Fightcade 成功執行一次 Test Game，再回來啟動。")
            return
        }

        do {
            let folder = try FileManager.default.url(for: .libraryDirectory, in: .userDomainMask,
                appropriateFor: nil, create: false).appendingPathComponent("Logs/FBNeo LAN Launcher")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(diagnostic ? "network-diagnostic.log" : "launch.log")
            let header = diagnostic
                ? "FBNeo LAN Launcher 1.1 | \(Date()) | \(game) | \(player.name) | UDP \(player.localPort) → \(player.peerPort)\n"
                : ""
            try Data(header.utf8).write(to: url, options: .atomic)
            let output = try FileHandle(forWritingTo: url)
            defer { try? output.close() }
            try output.seekToEnd()
            logURL = url

            let process = installation.process(game: game, peer: host, player: player,
                                               diagnostic: diagnostic, output: output)
            process.terminationHandler = { completed in
                let code = completed.terminationStatus
                DispatchQueue.main.async {
                    running = nil
                    if code == 0 {
                        status = "FBNeo 已關閉。"
                    } else {
                        showError("FBNeo 已結束（代碼 \(code)）。可按「日誌」查看。")
                    }
                }
            }
            try process.run()
            running = process
            hasError = false
            lastGame = game
            status = "已啟動 FBNeo，請在遊戲視窗查看連線。"
        } catch {
            showError("無法啟動 FBNeo。\(error.localizedDescription)")
        }
    }
}
