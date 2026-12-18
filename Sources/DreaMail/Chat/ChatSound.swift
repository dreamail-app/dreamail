import AppKit
import Foundation

/// A sound, and nothing else, for new Chat messages (DEC-263): no banner,
/// no notch pill, no text, sender or space name anywhere (DEC-121). On
/// unless the user turns it off (DEC-285). The decision is pure; the Mac's
/// state and the player are injected.
@MainActor
struct ChatSound {
    nonisolated static let enabledKey = "chatSoundEnabled"
    nonisolated static let nameKey = "chatSoundName"
    nonisolated static let enabledDefault = true
    nonisolated static let defaultName = "Blow"
    nonisolated static let folder = URL(fileURLWithPath: "/System/Library/Sounds")
    /// At most one sound in this time, whatever the number of polls or accounts.
    nonisolated static let minInterval: TimeInterval = 10
    nonisolated static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) == nil ? enabledDefault : defaults.bool(forKey: enabledKey)
    }
    /// The sounds as of launch, for the Settings picker (not re-read at each redraw).
    nonisolated static let available = installed()

    /// The system sounds installed, by name (read at run time).
    nonisolated static func installed(in folder: URL = ChatSound.folder) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasSuffix(".aiff") }.map { String($0.dropLast(5)) }.sorted()
    }

    var enabled: () -> Bool = { ChatSound.isOn() }
    var chosen: () -> String = {
        UserDefaults.standard.string(forKey: ChatSound.nameKey) ?? ChatSound.defaultName
    }
    var sounds: () -> [String] = { ChatSound.installed() }
    /// The conversation is open and visible, with DreaMail active.
    var viewing: (ChatSpaceItem.Key) -> Bool = { _ in false }
    /// Screen locked, or the user presenting.
    var quiet: () -> Bool = { false }
    var now: () -> Date = Date.init
    var lastPlayed: Date?
    var play: (String) -> Void = { NSSound(named: NSSound.Name($0))?.play() }

    /// One sound for a batch: `newIncoming` counts new messages from others
    /// by conversation. Returns whether it played.
    @discardableResult
    mutating func notify(newIncoming: [ChatSpaceItem.Key: Int], firstSync: Bool) -> Bool {
        guard !firstSync, enabled(),
              newIncoming.contains(where: { $0.value > 0 && !viewing($0.key) }), !quiet() else { return false }
        if let last = lastPlayed, now().timeIntervalSince(last) < ChatSound.minInterval { return false }
        let list = sounds()
        let name = list.contains(chosen()) ? chosen() : ChatSound.defaultName
        guard list.contains(name) else { return false }
        lastPlayed = now()
        play(name)
        return true
    }

    /// The preview when the user picks a sound.
    static func preview(_ name: String) { NSSound(named: NSSound.Name(name))?.play() }

    static func screenLocked() -> Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
