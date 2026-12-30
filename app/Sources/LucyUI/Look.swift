import AppKit
import LucyCore
import SwiftUI

/// Lucy's colours. Green is the only accent. Red is kept for things that are really wrong.
enum Look {
    static let teal = Color(nsColor: rgb(0x14363F))
    static let paper = both(0xF6F7F4, 0x12201F)
    static let card = both(0xFFFFFF, 0x1A2B2C)
    static let line = both(0xDDE3DE, 0x2C4042)
    static let ink = both(0x14262B, 0xEEF3EF)
    static let soft = both(0x51626A, 0xA9B9B8)
    static let green = both(0x2F7003, 0x8EE04F)
    static let red = both(0xB3261E, 0xFF9C92)
    static let deepTeal = Color(nsColor: rgb(0x0C262E))
    static let onTeal = Color(nsColor: rgb(0xF5F7F2))
    static let softOnTeal = Color(nsColor: rgb(0xB9CCC8))
    static let greenOnTeal = Color(nsColor: rgb(0x8EE04F))
    static let redOnTeal = Color(nsColor: rgb(0xFFAFA6))

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    private static func both(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) })
    }

    static func color(_ weight: Weight) -> Color {
        switch weight {
        case .critical: red
        case .important: ink
        case .minor: soft
        }
    }

    static func color(_ outcome: Outcome) -> Color {
        switch outcome {
        case .fail: red
        case .pass: green
        case .waiting, .unknown: ink
        case .accepted, .notHere: soft
        }
    }
}

public enum Art {
    /// Where the pictures are. LucyShots points this at the repository.
    nonisolated(unsafe) public static var folder = Bundle.main.resourceURL

    static func file(_ name: String) -> NSImage? { folder.flatMap { NSImage(contentsOf: $0.appendingPathComponent("\(name).png")) } }
    static func image(_ name: String) -> Image { file(name).map(Image.init(nsImage:)) ?? Image(systemName: "eyeglasses") }

    /// Her glasses, simple enough for the menu bar. macOS picks the colour.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 24, height: 16), flipped: false) { _ in
            let turn = NSAffineTransform()
            turn.translateX(by: 12, yBy: 8); turn.rotate(byDegrees: 7); turn.translateX(by: -12, yBy: -8); turn.concat()
            NSColor.black.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.8
            path.appendOval(in: NSRect(x: 2, y: 3.2, width: 8.6, height: 8.6))
            path.appendOval(in: NSRect(x: 13.4, y: 3.2, width: 8.6, height: 8.6))
            path.move(to: NSPoint(x: 10.4, y: 8.4))
            path.curve(to: NSPoint(x: 13.6, y: 8.4), controlPoint1: NSPoint(x: 11.2, y: 9.8), controlPoint2: NSPoint(x: 12.8, y: 9.8))
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
