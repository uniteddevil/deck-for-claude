import Foundation

public enum ProfileColor: String, Codable, CaseIterable, Sendable {
    case orange, red, yellow, green, teal, blue, purple, pink

    /// Hue rotation applied to Claude's own (orange) icon. Orange is the original. Measured so the
    /// Dock icon lands on the same hue as `hex`; CIHueAdjust doesn't rotate by HSB degrees.
    public var hueDegrees: Double {
        switch self {
        case .orange: return 0
        case .red: return 352
        case .yellow: return 35
        case .green: return 123
        case .teal: return 163
        case .blue: return 224
        case .purple: return 254
        case .pink: return 320
        }
    }

    /// sRGB hex used by the UI swatches and menu bar badge.
    public var hex: UInt32 {
        switch self {
        case .orange: return 0xD97757
        case .red: return 0xD9534F
        case .yellow: return 0xE0B341
        case .green: return 0x5BAA6A
        case .teal: return 0x3FAFA6
        case .blue: return 0x4A86D8
        case .purple: return 0x8E6BD1
        case .pink: return 0xD66BA8
        }
    }
}

public struct Profile: Codable, Identifiable, Hashable, Sendable {
    /// Slug; also the folder name. Never changes after creation.
    public var id: String
    public var name: String
    public var color: ProfileColor
    public var createdAt: Date
    /// Name of the installed terminal command (e.g. "claude-work"), if any.
    public var codeCommand: String?

    public init(id: String, name: String, color: ProfileColor, createdAt: Date = Date(), codeCommand: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.createdAt = createdAt
        self.codeCommand = codeCommand
    }

    public var initial: String { String(name.trimmingCharacters(in: .whitespaces).first.map { Character($0.uppercased()) } ?? "?") }
}

public enum DeckError: LocalizedError {
    case claudeNotInstalled
    case invalidName
    case commandExists(String)
    case defaultClaudeRunning
    case profileNotEmpty
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .claudeNotInstalled: return "Claude Desktop isn't installed at /Applications/Claude.app."
        case .invalidName: return "Give the profile a name with at least one letter or number."
        case .commandExists(let n): return "A file named \(n) already exists in ~/.local/bin and wasn't created by Deck for Claude."
        case .defaultClaudeRunning: return "Quit your regular Claude first (⌘Q). Its data can't be copied while it's running."
        case .profileNotEmpty: return "This profile already has data. History can only be imported into an empty profile."
        case .failed(let m): return m
        }
    }
}

public func slugify(_ s: String) -> String {
    var out = ""
    var lastDash = true
    for ch in s.lowercased() {
        if ch.isASCII, ch.isLetter || ch.isNumber {
            out.append(ch)
            lastDash = false
        } else if !lastDash {
            out.append("-")
            lastDash = true
        }
    }
    while out.hasSuffix("-") { out.removeLast() }
    return out
}

/// Numeric dotted-version compare: -1, 0, 1.
public func compareVersions(_ a: String, _ b: String) -> Int {
    let pa = a.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    let pb = b.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    for i in 0..<max(pa.count, pb.count) {
        let x = i < pa.count ? pa[i] : 0
        let y = i < pb.count ? pb[i] : 0
        if x != y { return x < y ? -1 : 1 }
    }
    return 0
}
