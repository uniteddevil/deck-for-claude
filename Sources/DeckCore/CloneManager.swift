import AppKit
import CoreImage
import Foundation

/// Each profile runs from its own copy of Claude.app so (a) the running Dock tile can wear the
/// profile's colour and (b) a process's bundle path tells us which profile it belongs to.
///
/// The copy is an APFS clone (`cp -c`): near-zero disk until Claude self-updates it. The colour
/// is a Finder custom icon (metadata outside the code seal) rather than an edited .icns, so the
/// bundle's identity and Anthropic signature survive and Keychain keeps releasing
/// "Claude Safe Storage" to it — logins keep working.
public struct CloneManager {
    public enum State: Equatable { case missing, current, behind, ahead }

    public let paths: DeckPaths
    private let fm = FileManager.default

    public init(paths: DeckPaths) { self.paths = paths }

    public func version(of app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let d = NSDictionary(contentsOf: plist) else { return nil }
        return d["CFBundleShortVersionString"] as? String ?? d["CFBundleVersion"] as? String
    }

    public var sourceVersion: String? { version(of: paths.claudeApp) }
    public var sourceInstalled: Bool { fm.fileExists(atPath: paths.claudeApp.path) }

    public func state(of id: String) -> State {
        let clone = paths.cloneURL(id)
        guard fm.fileExists(atPath: clone.path), let cv = version(of: clone) else { return .missing }
        guard let sv = sourceVersion else { return .current }
        switch compareVersions(cv, sv) {
        case ..<0: return .behind
        case 0: return .current
        default: return .ahead
        }
    }

    /// Finder custom icons are stored as an `Icon\r` file inside the bundle folder.
    public func hasCustomIcon(_ id: String) -> Bool {
        fm.fileExists(atPath: paths.cloneURL(id).path + "/Icon\r")
    }

    /// Makes sure a usable, correctly-coloured clone exists. Only ever moves a clone *forward*:
    /// a clone that self-updated past /Applications is left alone (re-cloning would downgrade
    /// a profile whose data a newer build has already opened).
    @discardableResult
    public func ensureClone(for profile: Profile, isRunning: Bool) throws -> URL {
        guard sourceInstalled else { throw DeckError.claudeNotInstalled }
        let clone = paths.cloneURL(profile.id)
        try fm.createDirectory(at: paths.appsDir, withIntermediateDirectories: true)

        switch state(of: profile.id) {
        case .missing:
            try? fm.removeItem(at: clone)
            try cloneBundle(to: clone)
        case .behind where !isRunning:
            try fm.removeItem(at: clone)
            try cloneBundle(to: clone)
        default:
            break
        }
        // A self-update swaps the bundle directory and takes the Finder icon with it.
        if !hasCustomIcon(profile.id) { applyTint(for: profile) }
        return clone
    }

    private func cloneBundle(to dst: URL) throws {
        let r = try runProcess("/bin/cp", ["-c", "-R", paths.claudeApp.path, dst.path])
        guard r.status == 0 else { throw DeckError.failed("Couldn't copy Claude.app: \(r.stderr)") }
        // The copy isn't a fresh download; don't let Gatekeeper treat it like one.
        _ = try? runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dst.path])
    }

    @discardableResult
    public func applyTint(for profile: Profile) -> Bool {
        let clone = paths.cloneURL(profile.id)
        guard let img = Self.tintedIcon(from: paths.claudeApp, hueDegrees: profile.color.hueDegrees) else { return false }
        return NSWorkspace.shared.setIcon(img, forFile: clone.path, options: [])
    }

    public func removeClone(_ id: String) { try? fm.removeItem(at: paths.cloneURL(id)) }

    /// Claude's own icon, hue-rotated. Orange (0°) returns the original.
    public static func tintedIcon(from app: URL, hueDegrees: Double) -> NSImage? {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        var iconName = (info?["CFBundleIconFile"] as? String) ?? "electron.icns"
        if !iconName.hasSuffix(".icns") { iconName += ".icns" }
        let icns = app.appendingPathComponent("Contents/Resources/\(iconName)")
        guard let src = NSImage(contentsOf: icns) else { return nil }
        if hueDegrees == 0 { return src }

        var rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
        guard let cg = src.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let ci = CIImage(cgImage: cg)
        guard let f = CIFilter(name: "CIHueAdjust") else { return nil }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(hueDegrees * .pi / 180, forKey: kCIInputAngleKey)
        guard let out = f.outputImage,
              let rendered = CIContext().createCGImage(out, from: ci.extent) else { return nil }
        return NSImage(cgImage: rendered, size: NSSize(width: 1024, height: 1024))
    }
}
