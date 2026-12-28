import Foundation

// MARK: - Which device a rule refers to

public struct DeviceMatch: Codable, Equatable, Sendable {
    public var builtIn: Bool?
    public var vendorID: Int?
    public var productID: Int?
    public var locationID: Int?
    public var serial: String?
    public var name: String?
    public var transport: String?

    enum CodingKeys: String, CodingKey {
        case builtIn = "built_in"
        case vendorID = "vendor_id"
        case productID = "product_id"
        case locationID = "location_id"
        case serial
        case name
        case transport
    }

    public init(
        builtIn: Bool? = nil,
        vendorID: Int? = nil,
        productID: Int? = nil,
        locationID: Int? = nil,
        serial: String? = nil,
        name: String? = nil,
        transport: String? = nil
    ) {
        self.builtIn = builtIn
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.serial = serial
        self.name = name
        self.transport = transport
    }

    public var isEmpty: Bool {
        builtIn == nil && vendorID == nil && productID == nil && locationID == nil
            && (serial ?? "").isEmpty && (name ?? "").isEmpty && (transport ?? "").isEmpty
    }

    /// Stable text id derived from the match, used when a config rule has no id.
    public var suggestedID: String {
        if builtIn == true { return "internal" }
        if let vendorID, let productID { return "dev-\(vendorID)-\(productID)" }
        if let serial, !serial.isEmpty { return "serial-\(serial)" }
        return "rule-\(UUID().uuidString.prefix(8))"
    }

    public func matches(_ device: DeviceInfo) -> Bool {
        if let value = builtIn, value != device.builtIn { return false }
        if let value = vendorID, value != device.vendorID { return false }
        if let value = productID, value != device.productID { return false }
        if let value = locationID, value != device.locationID { return false }
        if let value = serial, !value.isEmpty, value != device.serial { return false }
        if let value = name, !value.isEmpty,
           !device.name.localizedCaseInsensitiveContains(value) { return false }
        if let value = transport, !value.isEmpty,
           !device.transport.localizedCaseInsensitiveContains(value) { return false }
        return true
    }

    /// A match that will recognise the same keyboard when it is plugged back in.
    public static func forDevice(_ device: DeviceInfo) -> DeviceMatch {
        if device.builtIn {
            return DeviceMatch(builtIn: true)
        }
        let serial = device.serial.trimmingCharacters(in: .whitespaces)
        return DeviceMatch(
            vendorID: device.vendorID,
            productID: device.productID,
            serial: serial.isEmpty || serial == "0" ? nil : serial,
            name: device.name.isEmpty ? nil : device.name
        )
    }
}

// MARK: - Rules

public struct DeviceRule: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var label: String?
    public var inputSource: String
    public var ignore: Bool
    public var match: DeviceMatch

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case ignore
        case inputSource = "input_source"
        case match
    }

    public init(
        id: String? = nil,
        label: String? = nil,
        inputSource: String,
        ignore: Bool = false,
        match: DeviceMatch
    ) {
        self.id = id ?? match.suggestedID
        self.label = label
        self.inputSource = inputSource
        self.ignore = ignore
        self.match = match
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputSource = try container.decodeIfPresent(String.self, forKey: .inputSource) ?? ""
        ignore = try container.decodeIfPresent(Bool.self, forKey: .ignore) ?? false
        label = try container.decodeIfPresent(String.self, forKey: .label)

        if let nested = try container.decodeIfPresent(DeviceMatch.self, forKey: .match) {
            match = nested
        } else {
            // Configuration written by kbperlayout: matching keys were flat.
            match = try DeviceMatch(from: decoder)
        }
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? match.suggestedID
    }

    public func matches(_ device: DeviceInfo) -> Bool {
        !match.isEmpty && match.matches(device)
    }

    public var isIgnored: Bool { ignore || inputSource.isEmpty }
}

// MARK: - Configuration

public struct Config: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    public var version: Int
    public var sound: String
    /// Whether the confirmation sound is played at all.
    public var soundEnabled: Bool
    /// Playback volume, 0...1.
    public var volume: Double
    public var defaultSource: String?
    public var devices: [DeviceRule]
    public var onboardingCompleted: Bool
    /// Whether the menu-bar icon was hidden by the user. Persists across
    /// launches and reboots; opening the app brings the icon back.
    public var menuBarHidden: Bool

    enum CodingKeys: String, CodingKey {
        case version
        case sound
        case volume
        case devices
        case defaultSource = "default"
        case onboardingCompleted = "onboarding_completed"
        case soundEnabled = "sound_enabled"
        case menuBarHidden = "menu_bar_hidden"
    }

    public init(
        version: Int = Config.currentVersion,
        sound: String = "Pop",
        soundEnabled: Bool = true,
        volume: Double = 0.8,
        defaultSource: String? = nil,
        devices: [DeviceRule] = [],
        onboardingCompleted: Bool = false,
        menuBarHidden: Bool = false
    ) {
        self.version = version
        self.sound = sound
        self.soundEnabled = soundEnabled
        self.volume = volume
        self.defaultSource = defaultSource
        self.devices = devices
        self.onboardingCompleted = onboardingCompleted
        self.menuBarHidden = menuBarHidden
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        sound = try container.decodeIfPresent(String.self, forKey: .sound) ?? "Pop"
        soundEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        volume = try container.decodeIfPresent(Double.self, forKey: .volume) ?? 0.8
        defaultSource = try container.decodeIfPresent(String.self, forKey: .defaultSource)
        devices = try container.decodeIfPresent([DeviceRule].self, forKey: .devices) ?? []
        onboardingCompleted = try container.decodeIfPresent(Bool.self, forKey: .onboardingCompleted)
            ?? (version >= Config.currentVersion && !devices.isEmpty)
        menuBarHidden = try container.decodeIfPresent(Bool.self, forKey: .menuBarHidden) ?? false
    }

    public enum Resolution: Equatable {
        case switchTo(String)
        case ignore
        case unknown
    }

    /// First matching rule wins. Unknown devices only follow `default`, if set.
    public func resolve(_ device: DeviceInfo) -> Resolution {
        for rule in devices where rule.matches(device) {
            if rule.isIgnored { return .ignore }
            return .switchTo(rule.inputSource)
        }
        if let fallback = defaultSource, !fallback.isEmpty {
            return .switchTo(fallback)
        }
        return .unknown
    }

    public func rule(for device: DeviceInfo) -> DeviceRule? {
        devices.first { $0.matches(device) }
    }

    /// Insert or update the rule that covers this device, keeping a single rule per device.
    public mutating func setRule(_ rule: DeviceRule, for device: DeviceInfo) {
        if let index = devices.firstIndex(where: { $0.matches(device) }) {
            var updated = rule
            updated.id = devices[index].id
            devices[index] = updated
        } else {
            devices.append(rule)
        }
    }

    public mutating func removeRule(id: String) {
        devices.removeAll { $0.id == id }
    }
}

// MARK: - Loading and saving

public final class ConfigStore {
    public private(set) var config: Config
    public let url: URL

    public init(url: URL = Paths.config) {
        self.url = url
        if let loaded = ConfigStore.load(url: url) {
            self.config = loaded
        } else if let legacy = ConfigStore.loadLegacy() {
            self.config = legacy
            _ = try? save()
            Log.write("imported configuration from \(Paths.legacyConfig.path)")
        } else {
            self.config = Config()
        }
    }

    @discardableResult
    public func save() throws -> Bool {
        Paths.ensureSupportDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)
        return true
    }

    public func reload() {
        if let loaded = ConfigStore.load(url: url) {
            config = loaded
        }
    }

    public func update(_ mutate: (inout Config) -> Void) {
        mutate(&config)
        _ = try? save()
    }

    private static func load(url: URL) -> Config? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            Log.write("invalid configuration at \(url.path): \(error)")
            return nil
        }
    }

    private static func loadLegacy() -> Config? {
        guard let data = FileManager.default.contents(atPath: Paths.legacyConfig.path) else { return nil }
        guard var imported = try? JSONDecoder().decode(Config.self, from: data) else { return nil }
        imported.version = Config.currentVersion
        // The old daemon had a global fallback; the new app prefers to ask
        // about keyboards it has never seen.
        imported.defaultSource = nil
        if imported.onboardingCompleted == false, !imported.devices.isEmpty {
            imported.onboardingCompleted = true
        }
        return imported
    }
}
