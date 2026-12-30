import AppKit
import SwiftUI

/// Her glasses, looking around the desktop when a check-up starts. They're drawn on a see-through window that
/// lets every click through. They can't see anything: this needs no permission, and reads nothing from the screen.
@MainActor final class Glasses {
    static let setting = "glassesOnDesktop"
    static var wanted: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && (UserDefaults.standard.object(forKey: setting) as? Bool ?? true)
    }

    private var panel: NSPanel?
    private var ending: Task<Void, Never>?

    /// Where she looks, as parts of the screen's width and height, how far she leans, and how long she stays.
    private static let stops: [(x: CGFloat, y: CGFloat, lean: CGFloat, stay: Double)] = [
        (0.22, 0.72, 5, 0.7), (0.30, 0.30, -6, 0.6), (0.55, 0.22, 3, 0.5), (0.78, 0.38, -5, 0.8), (0.62, 0.66, 7, 0.6), (0.50, 0.50, 0, 0.9)
    ]
    private static let travel = 1.3

    func look(on chosen: NSScreen? = nil) {
        guard panel == nil, let screen = chosen ?? NSApp.keyWindow?.screen ?? NSScreen.main, let picture = Art.file("glasses") else { return }
        let area = screen.visibleFrame
        let panel = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityElement(false)
        let view = NSView(frame: NSRect(origin: .zero, size: area.size))
        view.wantsLayer = true
        panel.contentView = view

        let glasses = CALayer()
        let width = min(260, area.width * 0.2)
        glasses.contents = picture
        glasses.contentsGravity = .resizeAspect
        glasses.bounds = CGRect(x: 0, y: 0, width: width, height: width * picture.size.height / picture.size.width)
        view.layer?.addSublayer(glasses)

        // From the menu bar, along every stop, and back. The two copies of a stop are where she holds still.
        let home = CGPoint(x: area.width * 0.86, y: area.height + width)
        var points = [home], leans: [CGFloat] = [0], times = [0.0], now = 0.0
        for stop in Self.stops {
            let point = CGPoint(x: area.width * stop.x, y: area.height * stop.y)
            now += Self.travel
            points.append(point); leans.append(stop.lean); times.append(now)
            now += stop.stay
            // A small glance to the side while she's there.
            points.append(CGPoint(x: point.x + (stop.lean < 0 ? -14 : 14), y: point.y + 4)); leans.append(stop.lean * 0.4); times.append(now)
        }
        now += Self.travel
        points.append(home); leans.append(0); times.append(now)

        let ease = Array(repeating: CAMediaTimingFunction(controlPoints: 0.4, 0, 0.25, 1), count: points.count - 1)
        let move = CAKeyframeAnimation(keyPath: "position"), lean = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        move.values = points.map { NSValue(point: $0) }
        lean.values = leans.map { $0 * .pi / 180 }
        for animation in [move, lean] {
            animation.keyTimes = times.map { NSNumber(value: $0 / now) }
            animation.timingFunctions = ease
            animation.duration = now
        }
        glasses.position = home
        glasses.add(move, forKey: "move")
        glasses.add(lean, forKey: "lean")

        self.panel = panel
        panel.orderFrontRegardless()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(now))
            if !Task.isCancelled { self?.close() }
        }
    }

    /// The check-up ended before she had looked everywhere.
    func stop() {
        guard let panel else { return }
        ending?.cancel()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        } completionHandler: { Task { @MainActor [weak self] in self?.close() } }
    }

    private func close() {
        panel?.orderOut(nil)
        panel = nil
        ending = nil
    }
}
