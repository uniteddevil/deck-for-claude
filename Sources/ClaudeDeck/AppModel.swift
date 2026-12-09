import AppKit
import DeckCore
import SwiftUI

struct NewProfileOptions {
    var name = ""
    var color: ProfileColor = .blue
    var copyConnectors = false
    var installCommand = true
    var seedCode = true
    var importHistory = false
}

@MainActor
final class AppModel: ObservableObject {
    let paths = DeckPaths.resolved()
    let store: ProfileStore
    let launcher: Launcher
    let code: CodeProfiles
    let scanner: InstanceScanner
    let doctor: Doctor
    let clones: CloneManager

    @Published var profiles: [Profile] = []
    @Published var instances: [Instance] = []
    @Published var findings: [Finding] = []
    @Published var frontmost: Profile?
    @Published var log: [String] = []
    @Published var errorMessage: String?
    /// A profile that is about to be signed in for the first time while another Claude is open.
    @Published var signInWarning: Profile?
    @Published var busy = false
    /// Your regular Claude: shown beside the profiles, never changed by them.
    @Published var defaultRunning = false
    var defaultInstalled: Bool { FileManager.default.fileExists(atPath: paths.claudeApp.path) }

    @Published var autoRehome: Bool {
        didSet { UserDefaults.standard.set(autoRehome, forKey: "autoRehome") }
    }

    /// Send claude:// sign-in links to the Claude the person was just using (see LinkRouting).
    @Published var routeLinks: Bool {
        didSet {
            UserDefaults.standard.set(routeLinks, forKey: "routeLinks")
            syncLinkOwner()
        }
    }

    private var timer: Timer?
    private var ticking = false
    private var rehoming = Set<Int32>()
    /// Who owned claude:// before we took it, so we can hand it back.
    private var priorOwner: String?
    /// Profiles whose colour macOS wouldn't let us restore; not retried until you come back to us.
    private var blockedIcons = Set<String>()
    private var shellPath: String?

    init() {
        let p = paths
        store = ProfileStore(paths: p)
        launcher = Launcher(paths: p)
        code = CodeProfiles(paths: p)
        scanner = InstanceScanner(paths: p)
        doctor = Doctor(paths: p)
        clones = CloneManager(paths: p)
        autoRehome = UserDefaults.standard.object(forKey: "autoRehome") as? Bool ?? true
        routeLinks = UserDefaults.standard.bool(forKey: "routeLinks")
        reload()

        AppDelegate.handler = { [weak self] urls in Task { @MainActor in await self?.route(urls) } }
        if !AppDelegate.pending.isEmpty {
            let queued = AppDelegate.pending
            AppDelegate.pending = []
            Task { await route(queued) }
        }
        // Never leave claude:// pointing at a Deck for Claude that is no longer running.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseLinkOwner() }
        }

        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.updateFrontmost() } }
        // Coming back to Deck for Claude re-checks anything you may just have fixed.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.blockedIcons = []
                await self?.readShellPath()
            }
        }
        Task { await readShellPath() }
        Task { await tick() }
    }

    private func readShellPath() async {
        shellPath = await Task.detached { loginShellPATH() }.value
        await tick()
    }

    /// Every Claude update replaces a profile's copy and drops its coloured icon, so put it back
    /// without asking. Only a refusal is worth telling you about.
    private func restoreIcons() {
        for p in profiles where clones.state(of: p.id) != .missing {
            if clones.hasCustomIcon(p.id) {
                blockedIcons.remove(p.id)
            } else if !blockedIcons.contains(p.id) {
                if clones.applyTint(for: p) { note("Restored \(p.name)'s colour after a Claude update.") }
                else { blockedIcons.insert(p.id) }
            }
        }
    }

    func hideIconNotice() {
        UserDefaults.standard.set(true, forKey: "hideIconNotice")
        Task { await tick() }
    }

    // MARK: state

    func reload() { profiles = store.list() }

    func isRunning(_ p: Profile) -> Bool { instances.contains { $0.profileID == p.id && $0.isolated } }

    func isFresh(_ p: Profile) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: paths.dataDir(p.id).path)) ?? []).isEmpty
    }

    private func note(_ s: String) {
        log.insert(s, at: 0)
        if log.count > 8 { log.removeLast() }
    }

    func tick() async {
        guard !ticking else { return }
        ticking = true
        defer { ticking = false }
        reload()
        let ps = profiles, sc = scanner
        instances = await Task.detached { sc.scan(profiles: ps) }.value
        defaultRunning = scanner.defaultClaudeRunning()
        restoreIcons()
        let hideIcons = UserDefaults.standard.bool(forKey: "hideIconNotice")
        findings = doctor.check(profiles: profiles, instances: instances,
                                blockedIcons: hideIcons ? [] : blockedIcons, shellPath: shellPath)
        updateFrontmost()
        syncLinkOwner()

        if autoRehome {
            for s in instances where !s.isolated && !rehoming.contains(s.pid) {
                await rehome(s)
            }
        }
    }

    func updateFrontmost() {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        frontmost = instances.first { $0.pid == pid }.flatMap { i in profiles.first { $0.id == i.profileID } }

        // Remember which Claude the person is in, by app path so it's right the instant it activates.
        if let url = NSWorkspace.shared.frontmostApplication?.bundleURL?.standardizedFileURL {
            if url == paths.claudeApp.standardizedFileURL {
                lastActive = .defaultClaude
            } else if let p = profiles.first(where: { paths.cloneURL($0.id).standardizedFileURL == url }) {
                lastActive = .profile(p.id)
            }
        }
    }

    // MARK: claude:// links

    private var lastActive: LinkTarget? {
        get { LinkTarget(stored: UserDefaults.standard.string(forKey: "lastActiveClaude")) }
        set { UserDefaults.standard.set(newValue?.stored, forKey: "lastActiveClaude") }
    }

    private var ownBundleID: String { Bundle.main.bundleIdentifier ?? "dev.gopal.ClaudeDeck" }
    private var claudeBundleID: String { Bundle(url: paths.claudeApp)?.bundleIdentifier ?? "com.anthropic.claudefordesktop" }

    /// Claude re-claims claude:// each time it launches, so while routing is on and a profile is
    /// open this runs on every tick to keep the links coming to us. With no profile open there is
    /// nothing to route, and the regular Claude gets its links directly again.
    func syncLinkOwner() {
        let scheme = LinkRouting.scheme
        let now = URLOwner.current(scheme)?.lowercased()
        let me = ownBundleID.lowercased()
        if routeLinks && instances.contains(where: \.isolated) {
            guard now != me else { return }
            if priorOwner == nil { priorOwner = now ?? claudeBundleID }
            if !URLOwner.set(scheme, to: ownBundleID) { errorMessage = "Couldn't take over claude:// links, so sign-ins may open your regular Claude." }
        } else {
            releaseLinkOwner()
        }
    }

    func releaseLinkOwner() {
        guard URLOwner.current(LinkRouting.scheme)?.lowercased() == ownBundleID.lowercased() else { return }
        URLOwner.set(LinkRouting.scheme, to: priorOwner ?? claudeBundleID)
        priorOwner = nil
    }

    func route(_ urls: [URL]) async {
        instances = scanner.scan(profiles: profiles)
        for url in urls where url.scheme?.lowercased() == LinkRouting.scheme {
            let target = LinkRouting.choose(
                lastActive: lastActive,
                runningProfiles: Set(instances.filter(\.isolated).map(\.profileID)),
                signedOutRunning: profiles.filter { isRunning($0) && isFresh($0) }.map(\.id),
                defaultRunning: scanner.defaultClaudeRunning())
            let app: URL, name: String
            switch target {
            case .defaultClaude: app = paths.claudeApp; name = "your regular Claude"
            case .profile(let id): app = paths.cloneURL(id); name = profiles.first { $0.id == id }?.name ?? id
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            do {
                try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: cfg)
                note("Sent a sign-in link to \(name).")
            } catch { errorMessage = error.localizedDescription }
        }
    }

    // MARK: actions

    func launch(_ p: Profile, confirmed: Bool = false) async {
        if !confirmed, !routeLinks, isFresh(p), !isRunning(p),
           scanner.defaultClaudeRunning() || !instances.isEmpty {
            signInWarning = p
            return
        }
        do {
            try await launcher.launch(p)
            await tick()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Bring your regular Claude forward, or start it if it's closed. It's only ever opened the
    /// way Finder would open it, so nothing about it changes.
    func openDefaultClaude() async {
        let url = paths.claudeApp.standardizedFileURL
        // By process, never by app: profiles share Claude's bundle ID.
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL == url }) {
            running.activate(options: [.activateAllWindows])
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        // A profile may be open already; without this macOS can hand back that one instead.
        cfg.createsNewApplicationInstance = true
        do {
            try await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            await tick()
        } catch { errorMessage = error.localizedDescription }
    }

    func rehome(_ s: Instance) async {
        guard let p = profiles.first(where: { $0.id == s.profileID }) else { return }
        rehoming.insert(s.pid)
        defer { rehoming.remove(s.pid) }
        note("\(p.name) had relaunched on the default account — moved it back to its profile.")
        await launcher.terminate(pid: s.pid)
        do { try await launcher.launch(p) } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult
    func create(_ o: NewProfileOptions) async -> Bool {
        busy = true
        defer { busy = false }
        var created: Profile?
        do {
            var p = try store.create(name: o.name, color: o.color)
            created = p
            if o.importHistory {
                try code.importDefaultData(into: p, defaultRunning: scanner.defaultClaudeRunning())
            }
            if o.copyConnectors { try code.copyConnectors(into: p) }
            if o.installCommand {
                p.codeCommand = try code.installCommand(for: p)
                if o.seedCode { try code.seedFromDefault(into: p) }
                try store.save(p)
            }
            // Build the copy now so the first launch is instant.
            try clones.ensureClone(for: p, isRunning: false)
            reload()
            note("Created \(p.name).")
            return true
        } catch {
            if let c = created { rollback(c) }
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func rollback(_ p: Profile) {
        try? store.remove(p, trashData: false)
        try? FileManager.default.removeItem(at: paths.profileDir(p.id))
        reload()
    }

    func remove(_ p: Profile, trashData: Bool) async {
        if isRunning(p) || instances.contains(where: { $0.profileID == p.id }) {
            errorMessage = "\(p.name) is running. Quit it first."
            return
        }
        do {
            try store.remove(p, trashData: trashData)
            note("Removed \(p.name)\(trashData ? " (data moved to Trash)" : ", data kept on disk").")
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func setColor(_ p: Profile, _ c: ProfileColor) {
        var q = p
        q.color = c
        do {
            try store.save(q)
            clones.applyTint(for: q)  // shows on next launch
            if launcherURL(q) != nil { try LauncherApps(paths: paths).install(for: q, deckTool: deckTool) }
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleCommand(_ p: Profile) {
        var q = p
        do {
            if let c = p.codeCommand {
                try code.removeCommand(c)
                q.codeCommand = nil
            } else {
                q.codeCommand = try code.installCommand(for: p)
                try code.seedFromDefault(into: q)
            }
            try store.save(q)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }

    func apply(_ f: Finding) async {
        guard let fix = f.fix else { return }
        do {
            switch fix {
            case .rehome(let id, let pid):
                await rehome(Instance(profileID: id, pid: pid, isolated: false))
            case .rebuildClone(let id):
                if let p = profiles.first(where: { $0.id == id }) { try clones.ensureClone(for: p, isRunning: false) }
            case .allowIconChanges:
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!)
            case .repairCommand(let id):
                if var p = profiles.first(where: { $0.id == id }) {
                    p.codeCommand = try code.installCommand(for: p)
                    try store.save(p)
                }
            }
        } catch { errorMessage = error.localizedDescription }
        await tick()
    }

    // MARK: Dock launchers

    private var deckTool: URL {
        Bundle.main.url(forResource: "deck", withExtension: nil) ?? URL(fileURLWithPath: "/Applications/Deck for Claude.app/Contents/Resources/deck")
    }

    func launcherURL(_ p: Profile) -> URL? { LauncherApps(paths: paths).existing(for: p) }

    func addLauncher(_ p: Profile) {
        do {
            reveal(try LauncherApps(paths: paths).install(for: p, deckTool: deckTool))
            note("Made a launcher for \(p.name). Drag it to your Dock.")
        } catch { errorMessage = error.localizedDescription }
    }

    func removeLauncher(_ p: Profile) {
        LauncherApps(paths: paths).remove(for: p)
        note("Removed \(p.name)'s launcher.")
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}
