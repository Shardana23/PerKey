import Foundation
import Carbon.HIToolbox

public struct InputSourceInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let enabled: Bool
    public let selectable: Bool

    public init(id: String, name: String, enabled: Bool, selectable: Bool) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.selectable = selectable
    }
}

public enum InputSources {
    private static func string(_ source: TISInputSource, _ key: CFString) -> String {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return "" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    private static func bool(_ source: TISInputSource, _ key: CFString) -> Bool {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue())
    }

    private static func layouts(includeAllInstalled: Bool) -> [TISInputSource] {
        guard let raw = TISCreateInputSourceList(nil, includeAllInstalled)?.takeRetainedValue() else {
            return []
        }
        let list = raw as! [TISInputSource]
        return list.filter {
            string($0, kTISPropertyInputSourceCategory) == (kTISCategoryKeyboardInputSource as String)
                && string($0, kTISPropertyInputSourceType) == (kTISTypeKeyboardLayout as String)
        }
    }

    /// Every keyboard layout known to macOS, including the disabled ones.
    public static func all() -> [InputSourceInfo] {
        layouts(includeAllInstalled: true).compactMap { source in
            let id = string(source, kTISPropertyInputSourceID)
            guard !id.isEmpty else { return nil }
            return InputSourceInfo(
                id: id,
                name: string(source, kTISPropertyLocalizedName),
                enabled: bool(source, kTISPropertyInputSourceIsEnabled),
                selectable: bool(source, kTISPropertyInputSourceIsSelectCapable)
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func enabled() -> [InputSourceInfo] {
        all().filter { $0.enabled }
    }

    public static func currentID() -> String {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "" }
        return string(current, kTISPropertyInputSourceID)
    }

    public static func name(of id: String) -> String {
        all().first { $0.id == id }?.name ?? id
    }

    public static func exists(_ id: String) -> Bool {
        layouts(includeAllInstalled: true).contains {
            string($0, kTISPropertyInputSourceID) == id
        }
    }

    /// The underlying TIS source for a layout id, used by the probe.
    static func source(id: String) -> TISInputSource? {
        layouts(includeAllInstalled: true).first {
            string($0, kTISPropertyInputSourceID) == id
        }
    }

    /// Selects a layout, enabling it first if the user had removed it.
    /// Returns a human readable error, or nil on success.
    public static func select(_ id: String) -> String? {
        guard let source = layouts(includeAllInstalled: true).first(where: {
            string($0, kTISPropertyInputSourceID) == id
        }) else {
            return "layout not installed: \(id)"
        }
        if !bool(source, kTISPropertyInputSourceIsEnabled) {
            let status = TISEnableInputSource(source)
            if status != noErr { return "cannot enable \(id) (\(status))" }
        }
        let status = TISSelectInputSource(source)
        if status != noErr { return "cannot select \(id) (\(status))" }
        return nil
    }

    public static func enable(_ id: String) -> String? {
        guard let source = layouts(includeAllInstalled: true).first(where: {
            string($0, kTISPropertyInputSourceID) == id
        }) else {
            return "layout not installed: \(id)"
        }
        let status = TISEnableInputSource(source)
        return status == noErr ? nil : "cannot enable \(id) (\(status))"
    }

    public static func disable(_ id: String) -> String? {
        guard let source = layouts(includeAllInstalled: true).first(where: {
            string($0, kTISPropertyInputSourceID) == id
        }) else {
            return "layout not installed: \(id)"
        }
        let status = TISDisableInputSource(source)
        return status == noErr ? nil : "cannot disable \(id) (\(status))"
    }
}
