import AppKit
import DeckCore
import Foundation

// `deck`: scripting front end to the same core the app uses.
// Set DECK_HOME to run against a throwaway home directory.

let paths: DeckPaths = {
    if let h = ProcessInfo.processInfo.environment["DECK_HOME"] { return DeckPaths(home: URL(fileURLWithPath: h)) }
    return DeckPaths()
}()
let store = ProfileStore(paths: paths)
let launcher = Launcher(paths: paths)
let args = Array(CommandLine.arguments.dropFirst())

func fail(_ m: String) -> Never {
    FileHandle.standardError.write(Data((m + "\n").utf8))
    exit(1)
}

func usage() -> Never {
    print("""
    deck list
    deck add <name> [--color orange|red|yellow|green|teal|blue|purple|pink] [--code] [--seed] [--connectors]
    deck launch <name>
    deck remove <name> [--trash]
    deck launcher <name>     make a Dock-safe launcher app in ~/Applications
    deck doctor
    deck clone <name>        build the profile's Claude.app copy without launching it
    """)
    exit(2)
}

func flag(_ f: String) -> Bool { args.contains(f) }
func option(_ f: String) -> String? { args.firstIndex(of: f).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

func find(_ key: String?) -> Profile {
    guard let key, let p = store.profile(matching: key) else { fail("No such profile: \(key ?? "")") }
    return p
}

guard let cmd = args.first else { usage() }
let scanner = InstanceScanner(paths: paths)

do {
    switch cmd {
    case "list":
        let inst = scanner.scan(profiles: store.list())
        for p in store.list() {
            let i = inst.first { $0.profileID == p.id }
            let state = i.map { $0.isolated ? "running (pid \($0.pid))" : "running OFF-PROFILE (pid \($0.pid))" } ?? "stopped"
            print("\(p.id)\t\(p.name)\t\(p.color.rawValue)\t\(state)\t\(p.codeCommand ?? "-")")
        }
    case "add":
        guard args.count > 1 else { usage() }
        let color = option("--color").flatMap(ProfileColor.init(rawValue:)) ?? .blue
        var p = try store.create(name: args[1], color: color)
        let code = CodeProfiles(paths: paths)
        if flag("--code") {
            p.codeCommand = try code.installCommand(for: p)
            try store.save(p)
        }
        if flag("--seed") { print("seeded:", try code.seedFromDefault(into: p).joined(separator: ", ")) }
        if flag("--connectors") { print("connectors:", try code.copyConnectors(into: p).joined(separator: ", ")) }
        print("created \(p.id)")
    case "clone":
        let p = find(args.count > 1 ? args[1] : nil)
        let url = try CloneManager(paths: paths).ensureClone(for: p, isRunning: false)
        print(url.path)
    case "launch":
        let p = find(args.count > 1 ? args[1] : nil)
        let app = NSApplication.shared  // LaunchServices calls need an app context
        _ = app
        Task { @MainActor in
            do { try await launcher.launch(p); print("launched \(p.id)"); exit(0) }
            catch { fail("\(error.localizedDescription)") }
        }
        RunLoop.main.run()
    case "launcher":
        let p = find(args.count > 1 ? args[1] : nil)
        guard let tool = Bundle.main.executableURL else { fail("Couldn't find this tool's own path.") }
        print(try LauncherApps(paths: paths).install(for: p, deckTool: tool).path)
    case "remove":
        let p = find(args.count > 1 ? args[1] : nil)
        try store.remove(p, trashData: flag("--trash"))
        print("removed \(p.id)")
    case "doctor":
        let findings = Doctor(paths: paths).check(profiles: store.list(), instances: scanner.scan(profiles: store.list()),
                                                  shellPath: ProcessInfo.processInfo.environment["PATH"])
        if findings.isEmpty { print("all good") }
        for f in findings { print("[\(f.severity)] \(f.title) — \(f.detail)") }
    default:
        usage()
    }
} catch {
    fail(error.localizedDescription)
}
