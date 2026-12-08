import Foundation

public struct EngineSnapshot {
    public var listening: Bool
    public var paused: Bool
    public var permission: KeyboardMonitor.Permission
    public var lastDevice: String?
    public var lastSource: String?
    public var lastSwitchDate: Date?

    public static let idle = EngineSnapshot(
        listening: false,
        paused: false,
        permission: .unknown,
        lastDevice: nil,
        lastSource: nil,
        lastSwitchDate: nil
    )
}

/// Ties the HID listener, the configuration and the input sources together.
public final class Engine {
    public let store: ConfigStore
    public let monitor = KeyboardMonitor()

    public var onSwitch: ((DeviceInfo, String) -> Void)?
    public var onUnknownDevice: ((DeviceInfo) -> Void)?
    /// Called for every key press, rules or not. Used by the setup wizard to
    /// learn which physical keyboard the user is typing on.
    public var onKeyEvent: ((DeviceInfo) -> Void)?
    public var onStateChange: (() -> Void)?

    public private(set) var paused = false
    public private(set) var lastDevice: String?
    public private(set) var lastSource: String?
    public private(set) var lastSwitchDate: Date?

    private var sound: SoundPlayer
    private var unknownSeen = Set<String>()

    public init(store: ConfigStore) {
        self.store = store
        self.sound = SoundPlayer(
            spec: store.config.sound,
            volume: store.config.volume,
            muted: !store.config.soundEnabled
        )
    }

    public var snapshot: EngineSnapshot {
        EngineSnapshot(
            listening: monitor.isListening,
            paused: paused,
            permission: KeyboardMonitor.permission(),
            lastDevice: lastDevice,
            lastSource: lastSource,
            lastSwitchDate: lastSwitchDate
        )
    }

    public func start() -> String? {
        monitor.onKey = { [weak self] device in
            self?.handle(device)
        }
        monitor.onDevicesChanged = { [weak self] in
            self?.writeStatus()
            self?.onStateChange?()
        }
        let error = monitor.start()
        if error == nil {
            Log.write("listening started (active layout: \(InputSources.currentID()))")
        } else {
            Log.write("listening failed: \(error!)")
        }
        writeStatus()
        onStateChange?()
        return error
    }

    public func stop() {
        monitor.stop()
        writeStatus()
        onStateChange?()
    }

    public func setPaused(_ value: Bool) {
        paused = value
        writeStatus()
        onStateChange?()
    }

    public func reloadConfig() {
        store.reload()
        sound = SoundPlayer(
            spec: store.config.sound,
            volume: store.config.volume,
            muted: !store.config.soundEnabled
        )
        unknownSeen.removeAll()
        writeStatus()
        onStateChange?()
    }

    /// Live changes from the menu, without rebuilding the sound each time.
    public func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        store.update { $0.volume = clamped }
        sound.volume = clamped
        writeStatus()
    }

    public func setSoundEnabled(_ enabled: Bool) {
        store.update { $0.soundEnabled = enabled }
        sound.muted = !enabled
        writeStatus()
        onStateChange?()
    }

    public func forgetUnknown(_ id: String) {
        unknownSeen.remove(id)
    }

    private func handle(_ device: DeviceInfo) {
        onKeyEvent?(device)
        guard !paused else { return }

        switch store.config.resolve(device) {
        case .ignore:
            return

        case .unknown:
            if unknownSeen.insert(device.stableID).inserted {
                Log.write("unconfigured keyboard: \(device.displayName) (\(device.hardwareDescription))")
                onUnknownDevice?(device)
            }

        case .switchTo(let target):
            guard !target.isEmpty else { return }
            guard InputSources.currentID() != target else { return }
            if let error = InputSources.select(target) {
                Log.write("layout switch failed: \(error)")
                return
            }
            lastDevice = device.displayName
            lastSource = target
            lastSwitchDate = Date()
            writeStatus()
            sound.play()
            Log.write("\(device.displayName) -> \(target)")
            onSwitch?(device, target)
        }
    }

    public func writeStatus() {
        Paths.ensureSupportDirectory()
        var object: [String: Any] = [
            "pid": ProcessInfo.processInfo.processIdentifier,
            "listening": monitor.isListening,
            "paused": paused,
            "permission": KeyboardMonitor.permission().rawValue,
            "sound": sound.enabled ? store.config.sound : "none",
            "sound_enabled": store.config.soundEnabled,
            "volume": store.config.volume,
            "version": PerKeyVersion.short,
        ]
        if let lastDevice, let lastSource {
            object["last_switch"] = [
                "at": ISO8601DateFormatter().string(from: lastSwitchDate ?? Date()),
                "device": lastDevice,
                "source": lastSource,
            ]
        }
        guard let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        try? data.write(to: Paths.status, options: .atomic)
    }
}

public enum PerKeyVersion {
    public static let short = "0.1.0"
    public static let build = "1"
}
