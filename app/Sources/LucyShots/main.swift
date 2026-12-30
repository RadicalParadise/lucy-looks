// Draws the app's windows to pictures, from made-up reports. Never part of the app itself.
//   LucyShots REPORTS REPOSITORY PICTURES
//   LucyShots --set-up-command APP     what that app asks macOS to run for Set up, for admin-run-test
import AppKit
import LucyCore
import LucyUI
import SwiftUI

let words = CommandLine.arguments
if words.count == 3, words[1] == "--set-up-command" {
    let app = Bundle(path: words[2])
    let engine = Engine(archive: app?.url(forResource: "engine", withExtension: "tar"), fingerprint: app?.object(forInfoDictionaryKey: "LucyEngine") as? String)
    guard let command = AdminJob.setUp.command(engine: engine) else { print("That app has no engine"); exit(1) }
    print(command)
    exit(0)
}
guard words.count == 4 else { print("LucyShots REPORTS REPOSITORY PICTURES"); exit(64) }
let (reports, repository, pictures) = (URL(fileURLWithPath: words[1]), URL(fileURLWithPath: words[2]), URL(fileURLWithPath: words[3]))
Art.folder = repository.appendingPathComponent("app/art")

@MainActor func draw() async throws {
    try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
    for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        for (page, title) in [(Page.overview, "overview"), (.everything, "checks"), (.past, "past"), (.settings, "settings"), (.overview, "set-up"), (.overview, "approve"),
                              (.overview, "steps"), (.overview, "exempt"), (.past, "past-report"),
                              (.overview, "critical"), (.overview, "exempt-critical"), (.overview, "may-notify"), (.overview, "notify-off")] {
            let first = title == "set-up"
            let model = await Model.still(store: first ? reports.appendingPathComponent("nothing") : reports, installed: repository, page: page, setUp: first, opened: title == "past-report", oldest: title.hasSuffix("critical"), notifies: title == "may-notify" ? nil : title != "notify-off")
            let popUp = ["steps", "exempt", "exempt-critical"].contains(title) ? CheckDetails.still(model, exempting: title != "steps") : nil
            let size = popUp != nil ? NSSize(width: 560, height: 480) : NSSize(width: 940, height: ["overview", "critical", "settings"].contains(title) ? 1320 : 720)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: look)
            let view = NSHostingView(rootView: popUp.map { AnyView($0.frame(width: size.width, height: size.height)) } ?? (title == "approve" ? AnyView(Approving(model: model)) : AnyView(MainView(model: model))))
            window.contentView = view
            window.setContentSize(size)
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(1500))
            view.layoutSubtreeIfNeeded()
            guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
            picture.size = size
            view.cacheDisplay(in: view.bounds, to: picture)
            try picture.representation(using: .png, properties: [:])!.write(to: pictures.appendingPathComponent("\(title)-\(name).png"))
            window.orderOut(nil)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do { try await draw() } catch { print(error); exit(1) }
    exit(0)
}
app.run()
