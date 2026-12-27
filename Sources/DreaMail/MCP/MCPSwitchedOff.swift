import Foundation

/// What a build without AI features does about MCP state an earlier build
/// left behind. The server itself is refused in `MailStore.startMCPServer`;
/// this only cleans up, once per launch:
///
/// - the stored opt-in (`mcp.enabled`) is cleared, so building the features
///   back in later needs a fresh choice instead of silently restarting a
///   listener;
/// - a stale `mcp.json` is removed, so helper scripts see no advertised
///   server;
/// - if a server ever ran, the agents' keys are marked for revocation: helpers
///   such as the launchd summarizer keep posting theirs to a port that, while
///   unbound, any local process could take. The next build with the features
///   on revokes every key before it serves (`revokeKeysIfMarked`). The
///   Keychain is not touched while the features are off.
enum MCPSwitchedOff {
    static let enabledKey = "mcp.enabled"
    static let rotateTokenKey = "mcp.rotateToken"

    /// Returns whether anything was left to clean up.
    @discardableResult
    static func cleanUp(defaults: UserDefaults, discoveryURL: URL,
                        fileManager: FileManager = .default) -> Bool {
        var serverEverRan = false
        if defaults.object(forKey: enabledKey) != nil {
            serverEverRan = defaults.bool(forKey: enabledKey)
            defaults.removeObject(forKey: enabledKey)
        }
        // A symlink is removed, never followed.
        if (try? fileManager.attributesOfItem(atPath: discoveryURL.path)) != nil {
            try? fileManager.removeItem(at: discoveryURL)
            serverEverRan = true
        }
        if serverEverRan {
            defaults.set(true, forKey: rotateTokenKey)
        }
        return serverEverRan
    }

    /// Runs `revoke` once after `cleanUp` saw a server. The mark stays when it
    /// fails, so no old key is accepted meanwhile.
    static func revokeKeysIfMarked(defaults: UserDefaults, revoke: () throws -> Void) rethrows {
        guard defaults.bool(forKey: rotateTokenKey) else { return }
        try revoke()
        defaults.removeObject(forKey: rotateTokenKey)
    }
}
