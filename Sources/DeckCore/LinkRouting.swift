import CoreServices
import Foundation

/// Which Claude should receive a `claude://` link.
public enum LinkTarget: Equatable, Sendable {
    case defaultClaude
    case profile(String)

    /// Compact form for UserDefaults.
    public var stored: String {
        switch self {
        case .defaultClaude: return "default"
        case .profile(let id): return "profile:" + id
        }
    }

    public init?(stored: String?) {
        guard let s = stored else { return nil }
        if s == "default" { self = .defaultClaude }
        else if s.hasPrefix("profile:"), s.count > 8 { self = .profile(String(s.dropFirst(8))) }
        else { return nil }
    }
}

/// Claude registers itself for `claude://` by bundle ID, and every profile's copy shares that ID,
/// so macOS hands sign-in and connector callbacks to the regular Claude whichever one asked for
/// them. Deck for Claude catches the links and passes each to the Claude the person was just using.
public enum LinkRouting {
    public static let scheme = "claude"

    /// The Claude to send a link to: the one last in front if it's still open, else the only
    /// profile that hasn't signed in yet, else the regular Claude.
    public static func choose(lastActive: LinkTarget?, runningProfiles: Set<String>,
                              signedOutRunning: [String], defaultRunning: Bool) -> LinkTarget {
        switch lastActive {
        case .defaultClaude? where defaultRunning: return .defaultClaude
        case .profile(let id)? where runningProfiles.contains(id): return .profile(id)
        default: break
        }
        if signedOutRunning.count == 1, let only = signedOutRunning.first { return .profile(only) }
        return .defaultClaude
    }
}

/// Who macOS currently sends a URL scheme to.
public enum URLOwner {
    public static func current(_ scheme: String) -> String? {
        LSCopyDefaultHandlerForURLScheme(scheme as CFString)?.takeRetainedValue() as String?
    }

    @discardableResult
    public static func set(_ scheme: String, to bundleID: String) -> Bool {
        LSSetDefaultHandlerForURLScheme(scheme as CFString, bundleID as CFString) == noErr
    }
}
