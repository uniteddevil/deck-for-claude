import Foundation

/// Every path Deck for Claude reads or writes, derived from one `home` so tests can
/// point the whole thing at a throwaway directory.
public struct DeckPaths: Sendable {
    public var home: URL
    public var claudeApp: URL

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        claudeApp: URL = URL(fileURLWithPath: "/Applications/Claude.app")
    ) {
        self.home = home
        self.claudeApp = claudeApp
    }

    /// The real home, or the folder named by DECK_HOME (for trying the app against throwaway data).
    public static func resolved() -> DeckPaths {
        if let h = ProcessInfo.processInfo.environment["DECK_HOME"], !h.isEmpty {
            return DeckPaths(home: URL(fileURLWithPath: h, isDirectory: true))
        }
        return DeckPaths()
    }

    private func lib(_ rel: String) -> URL {
        home.appendingPathComponent("Library/Application Support/\(rel)", isDirectory: true)
    }

    public var support: URL { lib("ClaudeDeck") }
    public var profilesDir: URL { support.appendingPathComponent("Profiles", isDirectory: true) }
    /// Per-profile clones of Claude.app. Outside /Applications and ~/Applications so
    /// nobody launches one without its --user-data-dir.
    public var appsDir: URL { support.appendingPathComponent("Apps", isDirectory: true) }
    /// Where the Dock-safe launcher apps go; Spotlight and Launchpad look here.
    public var launchersDir: URL { home.appendingPathComponent("Applications", isDirectory: true) }
    public var binDir: URL { home.appendingPathComponent(".local/bin", isDirectory: true) }

    /// The stock, signed-in Claude Desktop's data. Read-only for us (import / MCP copy).
    public var defaultDesktopData: URL { lib("Claude") }
    public var defaultDesktopConfig: URL { defaultDesktopData.appendingPathComponent("claude_desktop_config.json") }
    public var defaultCodeDir: URL { home.appendingPathComponent(".claude", isDirectory: true) }

    public func profileDir(_ id: String) -> URL { profilesDir.appendingPathComponent(id, isDirectory: true) }
    public func profileFile(_ id: String) -> URL { profileDir(id).appendingPathComponent("profile.json") }
    /// Electron --user-data-dir: login, chats, settings, MCP connectors.
    public func dataDir(_ id: String) -> URL { profileDir(id).appendingPathComponent("data", isDirectory: true) }
    /// CLAUDE_CONFIG_DIR: Claude Code (terminal and the Desktop Code tab) state.
    public func codeConfigDir(_ id: String) -> URL { profileDir(id).appendingPathComponent("claude-config", isDirectory: true) }
    public func cloneURL(_ id: String) -> URL { appsDir.appendingPathComponent("Claude \(id).app", isDirectory: true) }
    public func commandURL(_ name: String) -> URL { binDir.appendingPathComponent(name) }
}
