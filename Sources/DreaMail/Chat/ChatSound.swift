import AppKit
import Foundation

/// A sound, and nothing else, for new Chat messages (DEC-263): no banner,
/// no notch pill, no text, sender or space name anywhere (DEC-121). Off
/// unless the user turns it on. The decision is pure; the Mac's state and
/// the player are injected.
@MainActor
struct ChatSound {
    nonisolated static let enabledKey = "chatSoundEnabled"
    nonisolated static let nameKey = "chatSoundName"
    nonisolated static let defaultName = "Pop"
    nonisolated static let folder = URL(fileURLWithPath: "/System/Library/Sounds")
    /// A message older than this when it first appears is history, not news.
    nonisolated static let freshWindow: TimeInterval = 600

    /// The system sounds installed, by name (read at run time).
    nonisolated static func installed(in folder: URL = ChatSound.folder) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasSuffix(".aiff") }.map { String($0.dropLast(5)) }.sorted()
    }

    var enabled: () -> Bool = { UserDefaults.standard.bool(forKey: ChatSound.enabledKey) }
    var chosen: () -> String = {
        UserDefaults.standard.string(forKey: ChatSound.nameKey) ?? ChatSound.defaultName
    }
    var sounds: () -> [String] = { ChatSound.installed() }
    /// The conversation is open and visible, with DreaMail active.
    var viewing: (ChatSpaceItem.Key) -> Bool = { _ in false }
    /// Screen locked, or the user presenting.
    var quiet: () -> Bool = { false }
    var play: (String) -> Void = { NSSound(named: NSSound.Name($0))?.play() }

    /// One sound for a batch: `newIncoming` counts new messages from others
    /// by conversation. Returns whether it played.
    @discardableResult
    func notify(newIncoming: [ChatSpaceItem.Key: Int], firstSync: Bool) -> Bool {
        guard !firstSync, enabled(),
              newIncoming.contains(where: { $0.value > 0 && !viewing($0.key) }), !quiet() else { return false }
        let list = sounds()
        let name = list.contains(chosen()) ? chosen() : ChatSound.defaultName
        guard list.contains(name) else { return false }
        play(name)
        return true
    }

    /// The preview when the user picks a sound.
    static func preview(_ name: String) { NSSound(named: NSSound.Name(name))?.play() }

    static func screenLocked() -> Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
