import Foundation

/// Everything that is about Claude Code (the terminal CLI) and about seeding a new profile
/// from your regular setup. Conversations, history and sign-in never come along.
public struct CodeProfiles {
    public let paths: DeckPaths
    private let fm = FileManager.default
    static let marker = "# managed by Claude Deck"

    public init(paths: DeckPaths) { self.paths = paths }

    // MARK: Terminal command

    public func defaultCommandName(for profile: Profile) -> String { "claude-\(profile.id)" }

    /// Writes ~/.local/bin/claude-<id>: a two-line wrapper that points Claude Code at this
    /// profile's config dir. A real file, not a shell alias, so it works from any shell,
    /// script or editor and we never edit your rc files.
    public func installCommand(for profile: Profile) throws -> String {
        let name = defaultCommandName(for: profile)
        let url = paths.commandURL(name)
        if fm.fileExists(atPath: url.path) {
            let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            guard existing.contains(Self.marker) else { throw DeckError.commandExists(name) }
        }
        try fm.createDirectory(at: paths.binDir, withIntermediateDirectories: true)
        let script = """
        #!/bin/zsh
        \(Self.marker)
        export CLAUDE_CONFIG_DIR=\(shellQuote(paths.codeConfigDir(profile.id).path))
        exec claude "$@"

        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return name
    }

    public func removeCommand(_ name: String) throws {
        let url = paths.commandURL(name)
        guard let s = try? String(contentsOf: url, encoding: .utf8), s.contains(Self.marker) else { return }
        try fm.removeItem(at: url)
    }

    public func commandIntact(_ name: String) -> Bool {
        guard let s = try? String(contentsOf: paths.commandURL(name), encoding: .utf8) else { return false }
        return s.contains(Self.marker)
    }

    public func binDirOnPATH(_ path: String) -> Bool {
        let want = paths.binDir.standardizedFileURL.path
        return path.split(separator: ":").contains {
            URL(fileURLWithPath: NSString(string: String($0)).expandingTildeInPath).standardizedFileURL.path == want
        }
    }

    // MARK: Seeding

    /// Allowlist, relative to ~/.claude. Plugins and MCP servers are left out on purpose:
    /// plugin metadata records absolute install paths that would point back at the default.
    public static let seedItems = ["settings.json", "CLAUDE.md", "skills", "commands", "agents", "output-styles", "hooks"]

    /// Copies your Claude Code setup into the profile (APFS clones, near-free). Returns what was copied.
    @discardableResult
    public func seedFromDefault(into profile: Profile) throws -> [String] {
        var copied: [String] = []
        let dstRoot = paths.codeConfigDir(profile.id)
        try fm.createDirectory(at: dstRoot, withIntermediateDirectories: true)
        for item in Self.seedItems {
            let src = paths.defaultCodeDir.appendingPathComponent(item)
            let dst = dstRoot.appendingPathComponent(item)
            guard fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) else { continue }
            let r = try runProcess("/bin/cp", ["-c", "-R", src.path, dst.path])
            if r.status == 0 { copied.append(item) }
        }
        return copied
    }

    // MARK: Desktop connectors (MCP)

    public func defaultConnectorNames() -> [String] {
        (readJSON(paths.defaultDesktopConfig)["mcpServers"] as? [String: Any])?.keys.sorted() ?? []
    }

    /// Copies `mcpServers` from your regular Claude Desktop config into the profile's, without
    /// overwriting connectors the profile already has.
    @discardableResult
    public func copyConnectors(into profile: Profile, only names: [String]? = nil) throws -> [String] {
        let src = (readJSON(paths.defaultDesktopConfig)["mcpServers"] as? [String: Any]) ?? [:]
        let dstURL = paths.dataDir(profile.id).appendingPathComponent("claude_desktop_config.json")
        var dst = readJSON(dstURL)
        var servers = (dst["mcpServers"] as? [String: Any]) ?? [:]
        var added: [String] = []
        for (k, v) in src where servers[k] == nil && (names?.contains(k) ?? true) {
            servers[k] = v
            added.append(k)
        }
        guard !added.isEmpty else { return [] }
        dst["mcpServers"] = servers
        try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: dst, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: dstURL, options: .atomic)
        return added.sorted()
    }

    // MARK: Import existing Desktop history

    public func defaultDataExists() -> Bool { fm.fileExists(atPath: paths.defaultDesktopData.path) }

    /// Copies your regular Claude Desktop data into an *empty* profile (the original stays as the
    /// backup). Logins carry over because every clone shares Anthropic's signing identity and so
    /// the same "Claude Safe Storage" Keychain key.
    public func importDefaultData(into profile: Profile, defaultRunning: Bool) throws {
        guard !defaultRunning else { throw DeckError.defaultClaudeRunning }
        let dst = paths.dataDir(profile.id)
        let existing = (try? fm.contentsOfDirectory(atPath: dst.path)) ?? []
        guard existing.isEmpty else { throw DeckError.profileNotEmpty }
        try? fm.removeItem(at: dst)
        let r = try runProcess("/bin/cp", ["-c", "-R", paths.defaultDesktopData.path, dst.path])
        guard r.status == 0 else { throw DeckError.failed("Import failed: \(r.stderr)") }
    }

    // MARK: helpers

    private func readJSON(_ url: URL) -> [String: Any] {
        guard let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
