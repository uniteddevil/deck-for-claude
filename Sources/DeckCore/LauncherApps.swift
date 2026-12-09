import AppKit
import Foundation

/// A small app per profile that is safe to keep in the Dock. Pinning the running Claude copy is a
/// trap: the Dock opens it without --user-data-dir, on the default account. This one goes through
/// `deck launch` instead, and is our own bundle, so its colour is a real icon that stays put.
public struct LauncherApps {
    public let paths: DeckPaths
    private let fm = FileManager.default
    private static let idKey = "DeckProfileID"

    public init(paths: DeckPaths) { self.paths = paths }

    /// This profile's launcher, if it has one.
    public func existing(for p: Profile) -> URL? {
        candidates(for: p).first { owner(of: $0) == p.id }
    }

    private func candidates(for p: Profile) -> [URL] {
        let safe = p.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return ["Claude \(safe).app", "Claude \(safe) (\(p.id)).app"]
            .map { paths.launchersDir.appendingPathComponent($0, isDirectory: true) }
    }

    private func owner(of app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?[Self.idKey] as? String
    }

    /// Creates the launcher, or rewrites it in place (same path, so a Dock pin keeps working).
    @discardableResult
    public func install(for p: Profile, deckTool: URL) throws -> URL {
        // Never write over an app we didn't make.
        guard let app = candidates(for: p).first(where: { !fm.fileExists(atPath: $0.path) || owner(of: $0) == p.id }) else {
            throw DeckError.failed("~/Applications already has other apps with this launcher's name.")
        }
        try? fm.removeItem(at: app)
        let macOS = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        let name = app.deletingPathExtension().lastPathComponent
        let info: [String: Any] = [
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundleIdentifier": "dev.gopal.ClaudeDeck.launcher." + p.id,
            "CFBundleExecutable": "launch",
            "CFBundleIconFile": "icon",
            "CFBundlePackageType": "APPL",
            "LSUIElement": true,  // no second bouncing tile while it hands over
            "LSArchitecturePriority": ["arm64", "x86_64"],  // a script must not be mistaken for Intel-only
            Self.idKey: p.id,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))

        func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        #!/bin/sh
        # Opens one Claude profile. Made by Deck for Claude; safe to delete.
        DECK=\(quote(deckTool.path))
        [ -x "$DECK" ] || exec /usr/bin/open -b dev.gopal.ClaudeDeck
        # Deck for Claude routes sign-in links and repairs relaunches, so have it running (hidden).
        /usr/bin/pgrep -xq ClaudeDeck || /usr/bin/open -gj -b dev.gopal.ClaudeDeck
        exec "$DECK" launch \(quote(p.id))

        """
        let exe = macOS.appendingPathComponent("launch")
        try script.write(to: exe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)

        if let icon = CloneManager.tintedIcon(from: paths.claudeApp, hueDegrees: p.color.hueDegrees) {
            try writeICNS(icon, to: resources.appendingPathComponent("icon.icns"))
        }
        _ = try? runProcess("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        return app
    }

    public func remove(for p: Profile) {
        if let app = existing(for: p) { try? fm.removeItem(at: app) }
    }

    private func writeICNS(_ image: NSImage, to url: URL) throws {
        let set = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset", isDirectory: true)
        try fm.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: set) }
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = points * scale
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
                NSGraphicsContext.restoreGraphicsState()
                let file = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try rep.representation(using: .png, properties: [:])?.write(to: set.appendingPathComponent(file))
            }
        }
        let r = try runProcess("/usr/bin/iconutil", ["-c", "icns", set.path, "-o", url.path])
        guard r.status == 0 else { throw DeckError.failed("Couldn't make the launcher icon: \(r.stderr)") }
    }
}
