import Foundation

public struct Finding: Identifiable, Equatable, Sendable {
    public enum Severity: Int, Sendable { case info, warning, problem }
    public enum Fix: Equatable, Sendable {
        case rehome(profileID: String, pid: Int32)
        case rebuildClone(profileID: String)
        case allowIconChanges(profileID: String)
        case repairCommand(profileID: String)
    }

    public var id: String
    public var severity: Severity
    public var title: String
    public var detail: String
    public var fix: Fix?
}

/// Read-only health checks. Fixing is the caller's job so the UI can confirm and show progress.
public struct Doctor {
    public let paths: DeckPaths
    public init(paths: DeckPaths) { self.paths = paths }

    /// - blockedIcons: profiles whose colour we tried to restore and macOS refused.
    /// - shellPath: the login shell's PATH, or nil if unknown (then nothing is said about it).
    public func check(profiles: [Profile], instances: [Instance],
                      blockedIcons: Set<String> = [], shellPath: String? = nil) -> [Finding] {
        let clones = CloneManager(paths: paths)
        let code = CodeProfiles(paths: paths)
        var out: [Finding] = []

        if !clones.sourceInstalled {
            out.append(Finding(id: "no-claude", severity: .problem,
                               title: "Claude Desktop not found",
                               detail: "Install it from claude.ai/download into /Applications. Profiles are copies of that app.",
                               fix: nil))
            return out
        }

        for p in profiles {
            let running = instances.filter { $0.profileID == p.id }

            for stray in running where !stray.isolated {
                out.append(Finding(
                    id: "stray-\(p.id)-\(stray.pid)", severity: .problem,
                    title: "\(p.name) is open on the wrong account",
                    detail: "It was relaunched (usually by an update or a Dock click) without its profile, so it's using your default login.",
                    fix: .rehome(profileID: p.id, pid: stray.pid)))
            }

            switch clones.state(of: p.id) {
            case .behind where running.isEmpty:
                out.append(Finding(id: "behind-\(p.id)", severity: .info,
                                   title: "\(p.name)'s copy is older than Claude",
                                   detail: "It will be refreshed the next time you launch it.",
                                   fix: .rebuildClone(profileID: p.id)))
            default: break
            }

            if blockedIcons.contains(p.id) {
                out.append(Finding(id: "icon-\(p.id)", severity: .info,
                                   title: "macOS is blocking \(p.name)'s Dock colour",
                                   detail: "Claude updates remove it. To let Deck for Claude put it back, turn on Deck for Claude under Privacy & Security → App Management. The profile works either way.",
                                   fix: .allowIconChanges(profileID: p.id)))
            }

            if let cmd = p.codeCommand, !code.commandIntact(cmd) {
                out.append(Finding(id: "cmd-\(p.id)", severity: .warning,
                                   title: "`\(cmd)` is missing",
                                   detail: "The terminal command for \(p.name) was deleted or replaced.",
                                   fix: .repairCommand(profileID: p.id)))
            }
        }

        if let cmd = profiles.compactMap(\.codeCommand).first, let path = shellPath, !code.binDirOnPATH(path) {
            out.append(Finding(id: "path", severity: .warning,
                               title: "~/.local/bin isn't on your PATH",
                               detail: "Add it in your shell profile so \(cmd) is found.",
                               fix: nil))
        }
        return out
    }
}
