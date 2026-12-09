import AppKit
import Foundation

public struct Instance: Equatable, Sendable {
    public var profileID: String
    public var pid: Int32
    /// Launched with this profile's own --user-data-dir. False means it's a stray: typically
    /// Claude's self-update relaunching the clone, or a Dock/Spotlight click, which land on the
    /// *default* account.
    public var isolated: Bool

    public init(profileID: String, pid: Int32, isolated: Bool) {
        self.profileID = profileID
        self.pid = pid
        self.isolated = isolated
    }
}

/// Finds running profile instances. One `ps` call; the clone's bundle path says which profile a
/// process belongs to, and its arguments say whether it's on the right data folder.
public struct InstanceScanner {
    public let paths: DeckPaths
    public init(paths: DeckPaths) { self.paths = paths }

    public func scan(profiles: [Profile]) -> [Instance] {
        guard let r = try? runProcess("/bin/ps", ["-axww", "-o", "pid=,args="]), r.status == 0 else { return [] }
        var found: [Instance] = []
        for line in r.stdout.split(separator: "\n") {
            let s = line.drop { $0 == " " }
            guard let sp = s.firstIndex(of: " "), let pid = Int32(s[..<sp]) else { continue }
            let args = String(s[s.index(after: sp)...])
            for p in profiles {
                let exe = paths.cloneURL(p.id).path + "/Contents/MacOS/Claude"
                guard args.hasPrefix(exe) else { continue }
                let rest = args.dropFirst(exe.count)
                guard rest.isEmpty || rest.first == " " else { continue }
                found.append(Instance(
                    profileID: p.id, pid: pid,
                    isolated: args.contains("--user-data-dir=" + paths.dataDir(p.id).path)
                ))
            }
        }
        return found
    }

    /// Is the user's regular, default Claude running?
    public func defaultClaudeRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL == paths.claudeApp.standardizedFileURL }
    }
}

public struct Launcher {
    public let paths: DeckPaths
    public let clones: CloneManager
    public let scanner: InstanceScanner

    public init(paths: DeckPaths) {
        self.paths = paths
        self.clones = CloneManager(paths: paths)
        self.scanner = InstanceScanner(paths: paths)
    }

    /// Focus the profile if it's already running isolated; otherwise start it.
    @MainActor
    public func launch(_ profile: Profile) async throws {
        let running = scanner.scan(profiles: [profile])
        if let inst = running.first(where: \.isolated) {
            // By process, never by app: every profile shares Claude's bundle ID, so asking
            // LaunchServices to open the copy brings the *regular* Claude forward instead.
            NSRunningApplication(processIdentifier: inst.pid)?.activate(options: [.activateAllWindows])
            // The request is asynchronous; don't let the `deck` tool exit before it's sent.
            try? await Task.sleep(nanoseconds: 400_000_000)
            return
        }
        // A stray of this profile is on the default account: re-home it rather than start a second.
        if let stray = running.first(where: { !$0.isolated }) {
            await terminate(pid: stray.pid)
        }
        let clone = try clones.ensureClone(for: profile, isRunning: false)
        try FileManager.default.createDirectory(at: paths.dataDir(profile.id), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: paths.codeConfigDir(profile.id), withIntermediateDirectories: true)

        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = ["--user-data-dir=" + paths.dataDir(profile.id).path]
        // --user-data-dir only scopes Electron. The Claude Code that Desktop embeds (Code tab)
        // would otherwise share ~/.claude and the CLI's Keychain item with every other profile.
        cfg.environment = ["CLAUDE_CONFIG_DIR": paths.codeConfigDir(profile.id).path]
        cfg.createsNewApplicationInstance = true
        cfg.activates = true
        // Launched through LaunchServices (not as our child), so the app outlives us.
        _ = try await NSWorkspace.shared.openApplication(at: clone, configuration: cfg)
    }

    @MainActor
    public func terminate(pid: Int32) async {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.terminate()
        for _ in 0..<40 {  // up to ~8 s for a graceful quit
            if app.isTerminated { return }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        app.forceTerminate()
    }
}
