import XCTest
@testable import DeckCore

final class DeckCoreTests: XCTestCase {
    var home: URL!
    var paths: DeckPaths!

    override func setUp() {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("deck-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        paths = DeckPaths(home: home, claudeApp: home.appendingPathComponent("Fake/Claude.app"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    // MARK: pure helpers

    func testSlugify() {
        XCTAssertEqual(slugify("Work Account"), "work-account")
        XCTAssertEqual(slugify("  Client: ACME!! "), "client-acme")
        XCTAssertEqual(slugify("日本語"), "")
        XCTAssertEqual(slugify("a---b"), "a-b")
    }

    func testVersionCompare() {
        XCTAssertEqual(compareVersions("4.4212.0", "4.4212.0"), 0)
        XCTAssertEqual(compareVersions("4.4212.0", "4.4300.0"), -1)
        XCTAssertEqual(compareVersions("4.10.0", "4.9.0"), 1)  // numeric, not lexical
        XCTAssertEqual(compareVersions("4.4", "4.4.0"), 0)
    }

    // MARK: store

    func testCreateListRemoveProfile() throws {
        let store = ProfileStore(paths: paths)
        let a = try store.create(name: "Work", color: .blue)
        let b = try store.create(name: "Work", color: .green)  // same name -> unique id
        XCTAssertEqual(a.id, "work")
        XCTAssertEqual(b.id, "work-2")
        XCTAssertEqual(store.list().map(\.id), ["work", "work-2"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.dataDir("work").path))
        let perms = try FileManager.default.attributesOfItem(atPath: paths.codeConfigDir("work").path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o700)

        try store.remove(a, trashData: false)
        XCTAssertEqual(store.list().map(\.id), ["work-2"])
        // Data is kept when not trashing, and its id is not reused.
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.dataDir("work").path))
        XCTAssertEqual(try store.uniqueID(for: "Work"), "work-3")
    }

    func testInvalidName() {
        XCTAssertThrowsError(try ProfileStore(paths: paths).create(name: "!!!", color: .red))
    }

    func testProfileLookupByNameOrID() throws {
        let store = ProfileStore(paths: paths)
        try store.create(name: "Side Project", color: .pink)
        XCTAssertNotNil(store.profile(matching: "side-project"))
        XCTAssertNotNil(store.profile(matching: "SIDE PROJECT"))
        XCTAssertNil(store.profile(matching: "nope"))
    }

    // MARK: code profiles

    func testCommandInstallIsMarkedAndRefusesForeignFiles() throws {
        let code = CodeProfiles(paths: paths)
        let p = Profile(id: "work", name: "Work", color: .blue)
        let name = try code.installCommand(for: p)
        XCTAssertEqual(name, "claude-work")
        let s = try String(contentsOf: paths.commandURL(name), encoding: .utf8)
        XCTAssertTrue(s.contains("CLAUDE_CONFIG_DIR='\(paths.codeConfigDir("work").path)'"))
        XCTAssertTrue(code.commandIntact(name))
        _ = try code.installCommand(for: p)  // idempotent over our own file

        // A file we didn't write is never clobbered or removed.
        try "#!/bin/sh\necho mine\n".write(to: paths.commandURL("claude-other"), atomically: true, encoding: .utf8)
        let other = Profile(id: "other", name: "Other", color: .red)
        XCTAssertThrowsError(try code.installCommand(for: other))
        try code.removeCommand("claude-other")
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.commandURL("claude-other").path))
    }

    func testSeedCopiesOnlyAllowlist() throws {
        let fm = FileManager.default
        let src = paths.defaultCodeDir
        try fm.createDirectory(at: src.appendingPathComponent("skills/x"), withIntermediateDirectories: true)
        try "{}".write(to: src.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
        try "hi".write(to: src.appendingPathComponent("CLAUDE.md"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: src.appendingPathComponent("projects"), withIntermediateDirectories: true)
        try "secret".write(to: src.appendingPathComponent("history.jsonl"), atomically: true, encoding: .utf8)

        let store = ProfileStore(paths: paths)
        let p = try store.create(name: "W", color: .teal)
        let copied = try CodeProfiles(paths: paths).seedFromDefault(into: p)
        XCTAssertEqual(Set(copied), ["settings.json", "CLAUDE.md", "skills"])
        let dst = paths.codeConfigDir(p.id)
        XCTAssertFalse(fm.fileExists(atPath: dst.appendingPathComponent("history.jsonl").path))
        XCTAssertFalse(fm.fileExists(atPath: dst.appendingPathComponent("projects").path))
    }

    func testConnectorsMergeWithoutOverwriting() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.defaultDesktopData, withIntermediateDirectories: true)
        let def = #"{"mcpServers":{"a":{"command":"x"},"b":{"command":"y"}},"other":1}"#
        try def.write(to: paths.defaultDesktopConfig, atomically: true, encoding: .utf8)

        let store = ProfileStore(paths: paths)
        let p = try store.create(name: "W", color: .teal)
        let dstFile = paths.dataDir(p.id).appendingPathComponent("claude_desktop_config.json")
        try #"{"mcpServers":{"a":{"command":"mine"}}}"#.write(to: dstFile, atomically: true, encoding: .utf8)

        let added = try CodeProfiles(paths: paths).copyConnectors(into: p)
        XCTAssertEqual(added, ["b"])  // "a" already existed, so it's left alone
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: dstFile)) as! [String: Any]
        let servers = obj["mcpServers"] as! [String: [String: String]]
        XCTAssertEqual(servers["a"]?["command"], "mine")
        XCTAssertEqual(servers["b"]?["command"], "y")
        XCTAssertNil(obj["other"])  // only mcpServers is ever read from the default config
    }

    func testImportRefusesWhenDefaultRunningOrProfileNotEmpty() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.defaultDesktopData, withIntermediateDirectories: true)
        try "d".write(to: paths.defaultDesktopData.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        let store = ProfileStore(paths: paths)
        let p = try store.create(name: "W", color: .teal)
        let code = CodeProfiles(paths: paths)

        XCTAssertThrowsError(try code.importDefaultData(into: p, defaultRunning: true))
        try code.importDefaultData(into: p, defaultRunning: false)
        XCTAssertTrue(fm.fileExists(atPath: paths.dataDir(p.id).appendingPathComponent("config.json").path))
        // The original is untouched, and a second import is refused.
        XCTAssertTrue(fm.fileExists(atPath: paths.defaultDesktopData.appendingPathComponent("config.json").path))
        XCTAssertThrowsError(try code.importDefaultData(into: p, defaultRunning: false))
    }

    // MARK: clones

    private func makeFakeClaude(version: String) throws {
        let app = paths.claudeApp
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleShortVersionString": version, "CFBundleIdentifier": "test.claude"]
        (plist as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
    }

    func testCloneNeverDowngrades() throws {
        try makeFakeClaude(version: "1.0.0")
        let clones = CloneManager(paths: paths)
        let store = ProfileStore(paths: paths)
        let p = try store.create(name: "W", color: .orange)  // orange: no tint, no icon work needed

        XCTAssertEqual(clones.state(of: p.id), .missing)
        try clones.ensureClone(for: p, isRunning: false)
        XCTAssertEqual(clones.state(of: p.id), .current)

        // Source updates: the clone is behind and gets rebuilt when idle...
        try makeFakeClaude(version: "2.0.0")
        XCTAssertEqual(clones.state(of: p.id), .behind)
        try clones.ensureClone(for: p, isRunning: true)  // ...but never while running
        XCTAssertEqual(clones.state(of: p.id), .behind)
        try clones.ensureClone(for: p, isRunning: false)
        XCTAssertEqual(clones.state(of: p.id), .current)

        // Clone self-updates past the source: left alone, not downgraded.
        try makeFakeClaude(version: "1.5.0")
        XCTAssertEqual(clones.state(of: p.id), .ahead)
        try clones.ensureClone(for: p, isRunning: false)
        XCTAssertEqual(clones.version(of: paths.cloneURL(p.id)), "2.0.0")
    }

    func testMissingClaudeIsReported() throws {
        let p = try ProfileStore(paths: paths).create(name: "W", color: .blue)
        XCTAssertThrowsError(try CloneManager(paths: paths).ensureClone(for: p, isRunning: false))
        let f = Doctor(paths: paths).check(profiles: [p], instances: [])
        XCTAssertEqual(f.first?.id, "no-claude")
    }

    // MARK: doctor

    func testDoctorFlagsStrays() throws {
        try makeFakeClaude(version: "1.0.0")
        let p = try ProfileStore(paths: paths).create(name: "W", color: .orange)
        try CloneManager(paths: paths).ensureClone(for: p, isRunning: false)
        let ok = Doctor(paths: paths).check(profiles: [p], instances: [Instance(profileID: p.id, pid: 1, isolated: true)])
        XCTAssertFalse(ok.contains { $0.id.hasPrefix("stray") })
        let bad = Doctor(paths: paths).check(profiles: [p], instances: [Instance(profileID: p.id, pid: 7, isolated: false)])
        XCTAssertEqual(bad.first { $0.id.hasPrefix("stray") }?.fix, .rehome(profileID: p.id, pid: 7))
    }

    func testDoctorOnlyWarnsAboutPATHWhenTheShellReallyLacksIt() throws {
        try makeFakeClaude(version: "1.0.0")
        var p = try ProfileStore(paths: paths).create(name: "W", color: .orange)
        p.codeCommand = try CodeProfiles(paths: paths).installCommand(for: p)
        let doctor = Doctor(paths: paths)
        func warns(_ path: String?) -> Bool { doctor.check(profiles: [p], instances: [], shellPath: path).contains { $0.id == "path" } }
        XCTAssertFalse(warns(nil))  // unknown is not missing
        XCTAssertFalse(warns("/usr/bin:\(paths.binDir.path):/bin"))
        XCTAssertFalse(warns("/usr/bin:\(paths.binDir.path)/"))
        XCTAssertTrue(warns("/usr/bin:/bin"))
    }

    func testDoctorMentionsAColourOnlyWhenRestoringItWasRefused() throws {
        try makeFakeClaude(version: "1.0.0")
        let p = try ProfileStore(paths: paths).create(name: "W", color: .orange)
        try CloneManager(paths: paths).ensureClone(for: p, isRunning: false)
        try? FileManager.default.removeItem(atPath: paths.cloneURL(p.id).path + "/Icon\r")
        let doctor = Doctor(paths: paths)
        XCTAssertFalse(doctor.check(profiles: [p], instances: []).contains { $0.id.hasPrefix("icon") })
        XCTAssertTrue(doctor.check(profiles: [p], instances: [], blockedIcons: [p.id]).contains { $0.id.hasPrefix("icon") })
    }
}

final class LinkRoutingTests: XCTestCase {
    func testStoredRoundTrip() {
        XCTAssertEqual(LinkTarget(stored: LinkTarget.defaultClaude.stored), .defaultClaude)
        XCTAssertEqual(LinkTarget(stored: LinkTarget.profile("acme").stored), .profile("acme"))
        // A profile that happens to be called "default" is not the regular Claude.
        XCTAssertEqual(LinkTarget(stored: LinkTarget.profile("default").stored), .profile("default"))
        XCTAssertNil(LinkTarget(stored: nil))
        XCTAssertNil(LinkTarget(stored: "profile:"))
        XCTAssertNil(LinkTarget(stored: "junk"))
    }

    func testLastActiveWinsWhileOpen() {
        XCTAssertEqual(LinkRouting.choose(lastActive: .profile("acme"), runningProfiles: ["acme", "work"],
                                          signedOutRunning: [], defaultRunning: true), .profile("acme"))
        XCTAssertEqual(LinkRouting.choose(lastActive: .defaultClaude, runningProfiles: ["acme"],
                                          signedOutRunning: ["acme"], defaultRunning: true), .defaultClaude)
    }

    func testClosedLastActiveFallsBack() {
        // Last used profile quit: the one profile still waiting to sign in gets it.
        XCTAssertEqual(LinkRouting.choose(lastActive: .profile("work"), runningProfiles: ["acme"],
                                          signedOutRunning: ["acme"], defaultRunning: true), .profile("acme"))
        // Two are waiting: don't guess, use the regular Claude.
        XCTAssertEqual(LinkRouting.choose(lastActive: nil, runningProfiles: ["a", "b"],
                                          signedOutRunning: ["a", "b"], defaultRunning: true), .defaultClaude)
        XCTAssertEqual(LinkRouting.choose(lastActive: .defaultClaude, runningProfiles: [],
                                          signedOutRunning: [], defaultRunning: false), .defaultClaude)
    }
}

final class LauncherAppTests: XCTestCase {
    var paths: DeckPaths!
    var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("deck-launcher-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // No Claude.app here, so no icon is generated; everything else is.
        paths = DeckPaths(home: home, claudeApp: home.appendingPathComponent("Claude.app"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private let tool = URL(fileURLWithPath: "/Applications/Deck for Claude.app/Contents/Resources/deck")

    func testLauncherOpensItsProfileThroughDeck() throws {
        let p = try ProfileStore(paths: paths).create(name: "Acme", color: .green)
        let app = try LauncherApps(paths: paths).install(for: p, deckTool: tool)
        XCTAssertEqual(app.lastPathComponent, "Claude Acme.app")
        let exe = app.appendingPathComponent("Contents/MacOS/launch")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: exe.path))
        let script = try String(contentsOf: exe, encoding: .utf8)
        XCTAssertTrue(script.hasPrefix("#!/bin/sh"))
        XCTAssertTrue(script.contains("DECK='/Applications/Deck for Claude.app/Contents/Resources/deck'"))
        XCTAssertTrue(script.contains("launch 'acme'"))
        XCTAssertEqual(LauncherApps(paths: paths).existing(for: p)?.path, app.path)
    }

    func testNeverTouchesAnAppItDidNotMake() throws {
        let theirs = paths.launchersDir.appendingPathComponent("Claude Acme.app/Contents")
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
        let marker = theirs.appendingPathComponent("keep")
        try Data("x".utf8).write(to: marker)

        let store = ProfileStore(paths: paths)
        let p = try store.create(name: "Acme", color: .green)
        let app = try LauncherApps(paths: paths).install(for: p, deckTool: tool)
        XCTAssertEqual(app.lastPathComponent, "Claude Acme (acme).app")

        try store.remove(p, trashData: false)  // removing the profile takes only our launcher
        XCTAssertFalse(FileManager.default.fileExists(atPath: app.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
    }
}
