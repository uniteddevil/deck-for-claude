import AppKit
import DeckCore
import SwiftUI

extension ProfileColor {
    var swiftUI: Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    var ns: NSColor {
        NSColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private func adjusted(brightness: CGFloat, saturation: CGFloat) -> Color {
        let c = ns.usingColorSpace(.deviceRGB) ?? ns
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(nsColor: NSColor(hue: h, saturation: min(1, s * saturation), brightness: min(1, b * brightness), alpha: 1))
    }

    /// Top of a profile card.
    var light: Color { adjusted(brightness: 1.05, saturation: 0.95) }
    /// Bottom of a profile card. Dark enough that white text on it clears 4.5:1 for every colour.
    var deep: Color { adjusted(brightness: 0.48, saturation: 1.15) }
}

enum Badge {
    /// Menu bar indicator: the frontmost profile's colour and initial, or a neutral template glyph.
    static func menuBar(_ profile: Profile?) -> NSImage {
        guard let p = profile else {
            let img = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: "Deck for Claude")
                ?? NSImage(size: NSSize(width: 18, height: 18))
            img.isTemplate = true
            return img
        }
        let size = NSSize(width: 20, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let r = rect.insetBy(dx: 1, dy: 1)
            p.color.ns.setFill()
            NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: NSColor.white,
            ]
            let s = NSAttributedString(string: p.initial, attributes: attrs)
            let sz = s.size()
            s.draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2))
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Small coloured dot for menu items (non-template so the colour survives).
    static func dot(_ c: ProfileColor, filled: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let r = rect.insetBy(dx: 1.5, dy: 1.5)
            c.ns.setFill()
            c.ns.setStroke()
            let path = NSBezierPath(ovalIn: r)
            path.lineWidth = 1.5
            if filled { path.fill() } else { path.stroke() }
            return true
        }
        img.isTemplate = false
        return img
    }
}
