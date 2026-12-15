import AppKit
import Combine
import Darwin
import SwiftUI

struct ROMGame: Identifiable, Equatable {
    let id: String
    let title: String

    var displayName: String { title == id ? id : "\(title) (\(id))" }
}

enum GameFilter: String, CaseIterable {
    case all = "所有遊戲"
    case favorites = "收藏"
    case hidden = "已隱藏"
}

func visibleGames(_ games: [ROMGame], favorites: Set<String>, hidden: Set<String>,
                  filter: GameFilter, query: String = "") -> [ROMGame] {
    let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return games.filter { game in
        let matchesFilter: Bool
        switch filter {
        case .all: matchesFilter = !hidden.contains(game.id)
        case .favorites: matchesFilter = favorites.contains(game.id) && !hidden.contains(game.id)
        case .hidden: matchesFilter = hidden.contains(game.id)
        }
        return matchesFilter && (search.isEmpty || game.displayName.localizedStandardContains(search))
    }.sorted { lhs, rhs in
        let leftFavorite = favorites.contains(lhs.id)
        let rightFavorite = favorites.contains(rhs.id)
        if leftFavorite != rightFavorite { return leftFavorite }
        let order = lhs.title.localizedStandardCompare(rhs.title)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}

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

    func availableGames() -> [ROMGame] {
        let files = FileManager.default
        let locations: [(folder: String, prefix: String)] = [
            ("", ""), ("megadrive", "md_"), ("nes", "nes_"),
            ("nes_fds", "nes_"), ("nes_hb", "nes_"), ("sg1000", "sg1k_"),
            ("coleco", "cv_"), ("gamegear", "gg_"), ("msx", "msx_"),
            ("pce", "pce_"), ("sms", "sms_"), ("spectrum", "spec_"),
            ("sgx", "sgx_"), ("tg16", "tg_")
        ]
        var games: [String: ROMGame] = [:]
        for location in locations {
            let directory = romDirectory.appendingPathComponent(location.folder)
            let urls = (try? files.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            for url in urls {
                let name = url.deletingPathExtension().lastPathComponent
                guard url.pathExtension.lowercased() == "zip",
                      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      Self.acceptsGame(name), !["neogeo", "pgm"].contains(name) || !location.prefix.isEmpty else { continue }
                let id = location.prefix + name
                guard Self.acceptsGame(id) else { continue }
                games[id] = ROMGame(id: id, title: gameTitle(id))
            }
        }
        return games.values.sorted { $0.id < $1.id }
    }

    private func gameTitle(_ id: String) -> String {
        if id == "kof97t" { return "拳皇 ’97 隨機優化版" }
        let configuration = emulator.appendingPathComponent("config/games/\(id).ini")
        guard let data = try? Data(contentsOf: configuration),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { return id }
        let marker = "Config File for \(id) ("
        for line in text.components(separatedBy: .newlines).prefix(8) {
            if let range = line.range(of: marker), line.hasSuffix(")") {
                let title = String(line[range.upperBound..<line.index(before: line.endIndex)])
                if !title.isEmpty { return title }
            }
        }
        return id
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
    @AppStorage("favoriteGameIDs") private var storedFavorites = ""
    @AppStorage("hiddenGameIDs") private var storedHidden = ""
    @State private var games: [ROMGame] = []
    @State private var showingLibrary = false
    @State private var filter = GameFilter.all
    @State private var query = ""
    private let refreshTimer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()

    private var favorites: Set<String> { Set(storedFavorites.split(separator: ",").map(String.init)) }
    private var hidden: Set<String> { Set(storedHidden.split(separator: ",").map(String.init)) }
    private var displayedGames: [ROMGame] {
        visibleGames(games, favorites: favorites, hidden: hidden, filter: filter, query: query)
    }
    private var selectedGame: ROMGame? { games.first { $0.id == game } }
    private var visibleCount: Int { games.filter { !hidden.contains($0.id) }.count }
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
                        Button {
                            refreshGames()
                            filter = .all
                            query = ""
                            showingLibrary = true
                        } label: {
                            HStack {
                                Text(selectedGame?.displayName ?? "選擇遊戲")
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityLabel("選擇遊戲")
                        .help(selectedGame?.displayName ?? "開啟遊戲庫")
                        Button("管理…") {
                            refreshGames()
                            filter = .all
                            query = ""
                            showingLibrary = true
                        }
                        .help("搜尋、收藏及隱藏遊戲")
                    }
                    HStack {
                        Text("已安裝 \(games.count) 款 · 顯示 \(visibleCount) 款")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.leading, 100)
                        Spacer()
                        Button("ROM 資料夾") {
                            if let installation { NSWorkspace.shared.open(installation.romDirectory) }
                        }.buttonStyle(.borderless).disabled(installation == nil)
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
        .onReceive(refreshTimer) { _ in
            if running == nil { refreshGames() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if running == nil {
                refreshGames()
                addresses = LocalAddress.current()
            }
        }
        .sheet(isPresented: $showingLibrary) { libraryView }
    }

    private var libraryView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("遊戲庫").font(.title2.bold())
                    Text("已安裝 \(games.count) 款遊戲").foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    refreshGames()
                } label: {
                    Label("重新整理", systemImage: "arrow.clockwise")
                }
            }
            TextField("搜尋遊戲名稱或 ROM 代號", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("搜尋遊戲")
            Picker("遊戲分類", selection: $filter) {
                ForEach(GameFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()

            if displayedGames.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "gamecontroller").font(.system(size: 28))
                    Text(query.isEmpty ? "這個分類暫時沒有遊戲" : "找不到相符的遊戲")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(displayedGames) { entry in
                    HStack(spacing: 10) {
                        Button {
                            game = entry.id
                            lastGame = entry.id
                            showingLibrary = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: game == entry.id ? "checkmark.circle.fill" : "gamecontroller")
                                    .foregroundColor(game == entry.id ? .accentColor : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.title).fontWeight(.medium).lineLimit(2)
                                    Text(entry.id).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(hidden.contains(entry.id))
                        Button {
                            toggleFavorite(entry.id)
                        } label: {
                            Image(systemName: favorites.contains(entry.id) ? "star.fill" : "star")
                                .foregroundColor(favorites.contains(entry.id) ? .orange : .secondary)
                        }.buttonStyle(.borderless)
                            .accessibilityLabel(favorites.contains(entry.id) ? "取消收藏 \(entry.id)" : "收藏 \(entry.id)")
                        Button(hidden.contains(entry.id) ? "恢復" : "隱藏") {
                            toggleHidden(entry.id)
                        }.buttonStyle(.borderless)
                            .accessibilityLabel((hidden.contains(entry.id) ? "恢復 " : "隱藏 ") + entry.id)
                    }
                    .padding(.vertical, 4)
                }.listStyle(.inset)
            }
            Divider()
            HStack {
                Text("隱藏的遊戲可在「已隱藏」中恢復。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { showingLibrary = false }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 565, height: 480)
    }

    private func toggleFavorite(_ id: String) {
        var ids = favorites
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        storedFavorites = ids.sorted().joined(separator: ",")
    }

    private func toggleHidden(_ id: String) {
        var ids = hidden
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        storedHidden = ids.sorted().joined(separator: ",")
        reconcileSelection()
    }

    private func refreshGames() {
        let updated = installation?.availableGames() ?? []
        if games != updated { games = updated }
        reconcileSelection()
    }

    private func reconcileSelection() {
        let available = visibleGames(games, favorites: favorites, hidden: hidden, filter: .all)
        let preferred = game.isEmpty ? lastGame : game
        if available.contains(where: { $0.id == preferred }) { game = preferred; return }
        game = available.first(where: { favorites.contains($0.id) })?.id
            ?? available.first(where: { $0.id == "kof97t" })?.id
            ?? available.first?.id ?? ""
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
        refreshGames()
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
              installation.availableGames().contains(where: { $0.id == game }),
              !hidden.contains(game) else {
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
                ? "FBNeo LAN Launcher 1.2 | \(Date()) | \(game) | \(player.name) | UDP \(player.localPort) → \(player.peerPort)\n"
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
