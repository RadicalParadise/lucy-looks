import AppKit
import LucyCore
import ServiceManagement
import UserNotifications

/// Notifications under Lucy's own name and icon. While macOS allows them, a small file tells lucy-tell
/// to leave the news to the app, so nothing is said twice. When it doesn't, lucy-tell carries on as before.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Allowed: Equatable { case unknown, yes, no }

    var open: () -> Void = {}
    private let center = UNUserNotificationCenter.current()
    private let told = UserDefaults.standard
    nonisolated private static let marker = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lucy-tell/app-tells")

    /// Nil outside the real app, because macOS stops a program that asks without having a name.
    static func real() -> Notifier? { Bundle.main.bundleIdentifier == "looks.lucy.app" ? Notifier() : nil }

    private override init() {
        super.init()
        center.delegate = self
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            try? FileManager.default.removeItem(at: Self.marker)
        }
    }

    /// macOS asks only once. After that, only the person can change it, in System Settings.
    func ask() async -> Allowed {
        _ = try? await center.requestAuthorization(options: [.alert])
        return await allowed()
    }

    func allowed() async -> Allowed {
        let state = await center.notificationSettings().authorizationStatus
        let answer: Allowed = state == .notDetermined ? .unknown : state == .denied ? .no : .yes
        mark(answer == .yes)
        return answer
    }

    private func mark(_ on: Bool) {
        let files = FileManager.default
        guard on else { try? files.removeItem(at: Self.marker); return }
        try? files.createDirectory(at: Self.marker.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? "\(ProcessInfo.processInfo.processIdentifier)\n".write(to: Self.marker, atomically: true, encoding: .utf8)
    }

    /// Says what's new. The very first time, what's already there isn't news.
    func tell(_ contents: Store.Contents, quietly: Bool) {
        let first = told.string(forKey: "told.report") == nil
        for news in News.about(contents, at: Date()) where told.string(forKey: "told.\(news.kind)") != news.value {
            told.set(news.value, forKey: "told.\(news.kind)")
            if first || quietly { continue }
            let note = UNMutableNotificationContent()
            note.title = news.title
            note.body = news.text
            center.add(UNNotificationRequest(identifier: news.kind, content: note, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async { await MainActor.run { open() } }
}

/// Whether macOS opens her when somebody logs in. She then only shows her menu bar icon.
@MainActor enum AtLogin {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }

    /// The first time she runs by herself, so her notifications work after a restart too. Never again after that.
    static func setOnce() {
        guard Bundle.main.bundlePath == Engine.home, !UserDefaults.standard.bool(forKey: "atLoginWasSet") else { return }
        UserDefaults.standard.set(true, forKey: "atLoginWasSet")
        try? set(true)
    }
}
