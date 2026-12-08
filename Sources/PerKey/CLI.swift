import Foundation
import PerKeyCore

enum CLI {
    static let commands = [
        "list", "current", "enable", "disable", "switch", "run",
        "doctor", "beep", "version", "lang", "probe",
        "export", "import", "setup", "selftest", "help",
    ]

    static func run(_ arguments: [String]) -> Never {
        let command = arguments.count > 1 ? arguments[1] : "help"
        var positional: [String] = []
        var configURL = Paths.config
        var showAll = false
        var verbose = false

        var index = 2
        while index < arguments.count {
            switch arguments[index] {
            case "--config":
                guard index + 1 < arguments.count else { die("--config requires a path") }
                configURL = URL(fileURLWithPath: arguments[index + 1])
                index += 2
                continue
            case "--all", "-a":
                showAll = true
            case "--verbose", "-v":
                verbose = true
            case "--help", "-h":
                printUsage()
                exit(0)
            default:
                positional.append(arguments[index])
            }
            index += 1
        }

        switch command {
        case "list":
            list(configURL: configURL, showAll: showAll)
        case "current":
            print(InputSources.currentID())
        case "enable":
            guard let id = positional.first else { die("usage: perkey enable <id>") }
            if let error = InputSources.enable(id) { die(error) }
            print("enabled: \(id)")
        case "disable":
            guard let id = positional.first else { die("usage: perkey disable <id>") }
            if let error = InputSources.disable(id) { die(error) }
            print("disabled: \(id)")
        case "switch":
            guard let id = positional.first else { die("usage: perkey switch <id>") }
            if let error = InputSources.select(id) { die(error) }
            print("active: \(InputSources.currentID())")
        case "run":
            runDaemon(configURL: configURL, verbose: verbose)
        case "doctor":
            doctor(configURL: configURL)
        case "beep":
            beep(configURL: configURL)
        case "version":
            print("PerKey \(PerKeyVersion.short) (\(PerKeyVersion.build))")
        case "lang":
            print("system languages: \(Locale.preferredLanguages.joined(separator: ", "))")
            print("interface: \(L10n.uiLanguage)")
        case "probe":
            probe(arguments: positional)
        case "selftest":
            let results = SelfTest.run()
            for result in results {
                print("\(result.passed ? "ok  " : "FAIL")  \(result.name)")
            }
            let failures = results.filter { !$0.passed }.count
            print("")
            print(failures == 0 ? "all checks passed" : "\(failures) check(s) failed")
            exit(failures == 0 ? 0 : 1)
        case "export":
            exportConfig(configURL: configURL, destination: positional.first)
        case "import":
            guard let path = positional.first else { die("usage: perkey import <file>") }
            importConfig(configURL: configURL, source: path)
        case "setup":
            print("Configuration: \(configURL.path)")
            print("Open the PerKey app from the menu bar to run the guided setup.")
        default:
            printUsage()
            exit(command == "help" ? 0 : 1)
        }
        exit(0)
    }

    // MARK: Commands

    private static func list(configURL: URL, showAll: Bool) {
        let store = ConfigStore(url: configURL)
        let devices = Devices.connected()
        let current = InputSources.currentID()

        print("Keyboards:")
        if devices.isEmpty { print("  (none)") }
        for (offset, device) in devices.enumerated() {
            var tags: [String] = []
            if device.builtIn { tags.append("built-in") }
            if !device.manufacturer.isEmpty { tags.append(device.manufacturer) }
            tags.append(device.hardwareDescription)
            if !device.transport.isEmpty { tags.append(device.transport) }
            print("  [\(offset + 1)] \(device.displayName)  (\(tags.joined(separator: ", ")))")
            switch store.config.resolve(device) {
            case .switchTo(let source):
                print("      -> \(source)")
            case .ignore:
                print("      -> ignored")
            case .unknown:
                print("      -> no rule (will not switch)")
            }
        }

        print("")
        print(showAll ? "Layouts installed:" : "Layouts enabled:")
        for source in InputSources.all() where showAll || source.enabled {
            var marks: [String] = []
            if source.id == current { marks.append("ACTIVE") }
            if !source.enabled { marks.append("disabled") }
            let suffix = marks.isEmpty ? "" : "  [" + marks.joined(separator: ", ") + "]"
            print("  \(source.id)  —  \(source.name)\(suffix)")
        }

        print("")
        print("Configuration: \(configURL.path)")
    }

    private static func runDaemon(configURL: URL, verbose: Bool) {
        guard KeyboardMonitor.permission() == .granted else {
            FileHandle.standardError.write(
                "Input Monitoring permission is missing for this executable.\n".data(using: .utf8)!
            )
            exit(2)
        }
        let store = ConfigStore(url: configURL)
        let engine = Engine(store: store)
        engine.onSwitch = { device, source in
            if verbose { Log.write("\(device.displayName) -> \(source)") }
        }
        engine.onUnknownDevice = { device in
            Log.write("no rule for \(device.displayName); open the app to configure it")
        }
        if let error = engine.start() { die(error) }

        for device in Devices.connected() {
            let target: String
            switch store.config.resolve(device) {
            case .switchTo(let source): target = source
            case .ignore: target = "ignored"
            case .unknown: target = "(no rule)"
            }
            print("  \(device.displayName) -> \(target)")
        }
        print("PerKey is running. Press Ctrl-C to stop.")
        CFRunLoopRun()
    }

    private static func doctor(configURL: URL) {
        let store = ConfigStore(url: configURL)
        print("Daemon:")
        if let data = FileManager.default.contents(atPath: Paths.status.path),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let pid = pid_t((object["pid"] as? Int) ?? 0)
            let alive = pid > 0 && kill(pid, 0) == 0
            if alive {
                let listening = (object["listening"] as? Bool) == true
                let paused = (object["paused"] as? Bool) == true
                var state = listening ? "listening" : "not listening"
                if paused { state += ", paused" }
                print("  running (pid \(pid), \(state))")
            } else {
                print("  not running (stale pid \(pid))")
            }
            if let last = object["last_switch"] as? [String: Any] {
                let at = last["at"] as? String ?? "?"
                let device = last["device"] as? String ?? "?"
                let source = last["source"] as? String ?? "?"
                print("  last switch: \(at) — \(device) -> \(source)")
            }
        } else {
            print("  no status found (never started?)")
        }

        print("")
        print("Active layout: \(InputSources.currentID())")
        print("")
        for device in Devices.connected() {
            let target: String
            switch store.config.resolve(device) {
            case .switchTo(let source): target = source
            case .ignore: target = "ignored"
            case .unknown: target = "(no rule)"
            }
            print("  \(device.displayName) -> \(target)")
        }
        print("")
        print("Configuration: \(configURL.path)")
        print("Log: \(Paths.log.path)")
    }

    private static func probe(arguments: [String]) {
        let enabledOnly = arguments.contains("--enabled")
        let candidates = enabledOnly ? Set(InputSources.enabled().map(\.id)) : nil

        if arguments.contains("--scan") {
            for code in 0..<128 {
                let matches = LayoutProbe.layouts(
                    for: UInt16(code),
                    character: LayoutProbe.firstCharacter,
                    among: candidates
                )
                guard !matches.isEmpty else { continue }
                print("keycode \(code): \(matches.joined(separator: ", "))")
            }
            return
        }

        guard let raw = arguments.first(where: { !$0.hasPrefix("-") }),
              let code = UInt16(raw) else {
            die("usage: perkey probe [--enabled] <virtual-keycode> | perkey probe [--enabled] --scan")
        }
        let matches = LayoutProbe.layouts(
            for: code,
            character: LayoutProbe.firstCharacter,
            among: candidates
        )
        if matches.isEmpty {
            print("no layout produces \(LayoutProbe.firstCharacter) on keycode \(code)")
        } else {
            for id in matches {
                print("\(id) — \(InputSources.name(of: id))")
            }
        }
    }

    private static func beep(configURL: URL) {        let store = ConfigStore(url: configURL)
        let player = SoundPlayer(
            spec: store.config.sound,
            volume: store.config.volume,
            muted: !store.config.soundEnabled
        )
        guard player.enabled else { die("sound is disabled or not configured") }
        player.play(force: true)
        Thread.sleep(forTimeInterval: 1.0)
        print("sound: \(store.config.sound) (volume \(Int(store.config.volume * 100))%)")
    }

    private static func exportConfig(configURL: URL, destination: String?) {
        let store = ConfigStore(url: configURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(store.config) else { die("cannot encode configuration") }
        if let destination {
            let url = URL(fileURLWithPath: (destination as NSString).expandingTildeInPath)
            do { try data.write(to: url, options: .atomic) } catch { die("cannot write \(url.path)") }
            print("written: \(url.path)")
        } else {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write("\n".data(using: .utf8)!)
        }
    }

    private static func importConfig(configURL: URL, source: String) {
        let url = URL(fileURLWithPath: (source as NSString).expandingTildeInPath)
        guard let data = FileManager.default.contents(atPath: url.path) else {
            die("cannot read \(url.path)")
        }
        guard (try? JSONDecoder().decode(Config.self, from: data)) != nil else {
            die("not a valid PerKey configuration")
        }
        do { try data.write(to: configURL, options: .atomic) } catch {
            die("cannot write \(configURL.path)")
        }
        print("imported: \(configURL.path)")
    }

    // MARK: Helpers

    static func printUsage() {
        print("""
        PerKey — one keyboard layout per physical keyboard.

        Usage:
          perkey list [--all]          keyboards, rules and layouts
          perkey current               active layout id
          perkey enable <id>           enable a layout
          perkey disable <id>          disable a layout
          perkey switch <id>           select a layout now
          perkey run [--verbose]       run the engine in the foreground
          perkey doctor                diagnose daemon, permission and devices
          perkey beep                  play the configured sound
          perkey selftest              run built-in configuration checks
          perkey export [file]         print or write the configuration
          perkey import <file>         replace the configuration
          perkey version               version information
          perkey lang                  detected system and interface language
          perkey probe <keycode>       which layouts type ? on that key
          perkey app                   open the menu bar app

        Options:
          --config <path>              configuration file
          --all                        include disabled layouts
        """)
    }

    static func die(_ message: String) -> Never {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        exit(1)
    }
}
