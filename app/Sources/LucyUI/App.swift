import AppKit
import SwiftUI

public struct LucyApp: App {
    @StateObject private var model = Model.shared
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    public init() {}

    public var body: some Scene {
        Window("Lucy", id: "main") {
            MainView(model: model)
                .onAppear { model.start() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.reload() } }
        }
        .defaultSize(width: 940, height: 720)
        MenuBarExtra {
            MenuBar(model: model)
        } label: {
            HStack {
                Image(nsImage: Art.menuBar)
                if let score = model.newest?.score { Text("\(score)") }
            }
            .accessibilityLabel(model.newest.map { "Lucy, \($0.score) out of 100" } ?? "Lucy")
            .modifier(Opening(model: model))
        }
    }
}

/// Lets a notification or the Dock open the window, which only SwiftUI can make.
private struct Opening: ViewModifier {
    let model: Model
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            model.openWindow = {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            model.start()
        }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    /// macOS opened her because somebody logged in. Then she's only in the menu bar, without a window or a Dock icon.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.eventID == AEEventID(kAEOpenApplication), event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            NSApp.windows.filter { $0.canBecomeMain }.forEach { $0.close() }
            NSApp.setActivationPolicy(.accessory)
        }
        Model.shared.start()
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { Model.shared.openWindow() }
        return hasVisibleWindows
    }

    // She stays in the menu bar when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct MenuBar: View {
    @ObservedObject var model: Model

    var body: some View {
        if let report = model.newest {
            Text("\(report.score) out of 100. \(report.verdictWords)")
            Text("Checked \(report.started.formatted(date: .abbreviated, time: .shortened))")
            if model.contents.stopped != nil || model.contents.daysLate(at: Date()) != nil { Text("Her last check-up is late or didn't finish") }
        } else { Text("There's no score to show") }
        Divider()
        Button("Open Lucy") { show() }
        if model.needsSetUp { Button("Set Up Lucy…") { show(); model.start(.setUp) }.disabled(!model.canSetUp) }
        else { Button(model.busy ? "Busy…" : "Check Now…") { show(); model.check() }.disabled(!model.canCheck) }
        Divider()
        Button("Quit Lucy") { NSApp.terminate(nil) }
    }

    private func show() { model.openWindow() }
}
