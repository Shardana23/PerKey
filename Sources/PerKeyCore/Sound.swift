import AppKit

/// Plays the short confirmation sound. Uses NSSound so no helper process is
/// spawned for every keyboard change.
public final class SoundPlayer {
    public static let systemSounds = [
        "Pop", "Tink", "Bottle", "Glass", "Ping", "Sosumi",
        "Funk", "Morse", "Purr", "Submarine", "Blow", "Basso",
    ]

    private let soundName: String?
    private let fileURL: URL?
    private var lastPlayed: TimeInterval = 0
    private var current: NSSound?
    private let minimumInterval: TimeInterval = 0.25

    /// Playback volume, 0...1. Changes apply to the next sound played.
    public var volume: Double {
        didSet {
            current?.volume = Float(min(max(volume, 0), 1))
        }
    }

    /// When muted the player stays silent but keeps its configured sound.
    public var muted: Bool

    public init(spec: String?, volume: Double = 0.8, muted: Bool = false) {
        let clamped = min(max(volume, 0), 1)
        self.volume = clamped
        self.muted = muted

        let raw = (spec ?? "").trimmingCharacters(in: .whitespaces)
        let lowered = raw.lowercased()
        if raw.isEmpty || ["none", "off", "no", "false"].contains(lowered) {
            soundName = nil
            fileURL = nil
            return
        }
        if raw.hasPrefix("/") {
            let url = URL(fileURLWithPath: raw)
            fileURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
            soundName = nil
        } else {
            fileURL = nil
            let exists = NSSound(named: NSSound.Name(raw)) != nil
                || FileManager.default.fileExists(atPath: "/System/Library/Sounds/\(raw).aiff")
            soundName = exists ? raw : nil
        }
    }

    public var enabled: Bool {
        !muted && (soundName != nil || fileURL != nil)
    }

    public func play(force: Bool = false) {
        guard enabled else { return }
        let now = Date().timeIntervalSince1970
        if !force, now - lastPlayed < minimumInterval { return }
        lastPlayed = now

        let sound: NSSound?
        if let fileURL {
            sound = NSSound(contentsOf: fileURL, byReference: true)
        } else if let soundName {
            sound = NSSound(named: NSSound.Name(soundName))
        } else {
            sound = nil
        }
        guard let sound else { return }
        current?.stop()
        sound.stop()
        sound.volume = Float(volume)
        sound.play()
        current = sound
    }
}
