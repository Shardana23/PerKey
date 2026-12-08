import Foundation

/// Where PerKey keeps its configuration, status and log.
public enum Paths {
    public static var supportDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PerKey", isDirectory: true)
    }

    public static var config: URL { supportDirectory.appendingPathComponent("config.json") }
    public static var status: URL { supportDirectory.appendingPathComponent("status.json") }
    public static var log: URL { supportDirectory.appendingPathComponent("perkey.log") }

    /// Configuration written by the old kbperlayout daemon. Imported once, never modified.
    public static var legacyConfig: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/kbperlayout/config.json")
    }

    @discardableResult
    public static func ensureSupportDirectory() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: supportDirectory,
                withIntermediateDirectories: true
            )
            return true
        } catch {
            return false
        }
    }
}

/// Minimal file logger. Never records keystrokes: only device names and layout ids.
public enum Log {
    private static let queue = DispatchQueue(label: "com.perkey.log")
    private static let maxBytes = 1_000_000
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    public static func write(_ message: String) {
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        if let data = line.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
        guard let data = line.data(using: .utf8) else { return }
        queue.sync {
            Paths.ensureSupportDirectory()
            rotateIfNeeded()
            if let handle = try? FileHandle(forWritingTo: Paths.log) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: Paths.log)
            }
        }
    }

    private static func rotateIfNeeded() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: Paths.log.path),
              let size = attributes[.size] as? NSNumber,
              size.intValue > maxBytes else { return }
        let archived = Paths.log.appendingPathExtension("1")
        try? FileManager.default.removeItem(at: archived)
        try? FileManager.default.moveItem(at: Paths.log, to: archived)
    }
}
