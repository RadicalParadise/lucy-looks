import AppKit
import LucyCore
import SwiftUI

public enum Page: String, CaseIterable, Identifiable, Sendable {
    case overview = "Overview", everything = "Every check", past = "Past reports", settings = "Settings"
    public var id: String { rawValue }
}

/// A check that somebody clicked on, and whether it's from the newest report.
struct Shown: Identifiable, Equatable {
    let check: Check
    let isNewest: Bool
    var id: String { check.id }
}

@MainActor public final class Model: ObservableObject {
    /// The one the app uses. Pictures and tests make their own.
    static let shared = Model()

    @Published var contents = Store.Contents()
    @Published var fixes: [String: String] = [:]
    @Published var audit = Audit.State.ready
    @Published var job: AdminJob?          // what macOS is doing for her right now
    @Published var waitingForFirst = false  // she was just set up, and her first check-up is still going
    @Published var runsByHerself = false
    @Published var upToDate = true          // whether the installed copy is the one in this app
    @Published var approvals: Approvals?    // what's waiting for a person. Nil when she can't say
    @Published var ticks: Set<Approvals.Tick> = []
    @Published var approving = false        // whether that window is open
    @Published var problem: Problem?
    @Published var note: String?            // something that went well, and is worth saying
    @Published public var page = Page.overview { didSet { if page != oldValue { opened = nil; note = nil } } }
    @Published var shown: Shown?            // the check in the pop-up
    var approveNext = false                 // the pop-up closes first, and then the approving window opens
    @Published var opened: Report?          // the past report that's open
    @Published var notifies: Notifier.Allowed?  // nil until macOS has answered, so nothing flashes up before that
    @Published var atLogin = false
    @Published var isProtected = true       // whether only an administrator can change the app itself
    @Published var loaded = false

    let store: Store
    let installed: Audit
    var engine = Engine.bundled
    private var timer: Timer?
    private var watching: [Watching] = []
    private var soon: Task<Void, Never>?
    private var workingBefore = Set<String>()
    private var glasses: Glasses?
    private var notifier: Notifier?
    var openWindow: () -> Void = {}

    public init(store: Store = Store(), installed: Audit = Audit()) {
        self.store = store
        self.installed = installed
    }

    var newest: Report? { contents.newestIsUnreadable ? nil : contents.reports.first }
    var comparison: Comparison? {
        guard let newest, contents.reports.count > 1 else { return nil }
        return Comparison(newest, since: contents.reports[1])
    }
    var busy: Bool { job != nil || waitingForFirst }
    var canCheck: Bool { audit == .ready && !busy }
    var needsSetUp: Bool { loaded && audit != .ready }
    /// Nothing to show yet except how to set her up. An old report, or one that can't be read, comes first.
    var showsSetUp: Bool { needsSetUp && newest == nil && !contents.newestIsUnreadable && contents.access != .notAllowed }
    var canSetUp: Bool { needsSetUp && engine != nil && !busy && !fromDiskImage }
    /// Opened from the disk image, or from Downloads. macOS then runs a downloaded app from a hidden folder.
    var fromDiskImage: Bool { ["/Volumes/", "/AppTranslocation/"].contains { Bundle.main.bundlePath.contains($0) } }
    var canUpdate: Bool { audit == .ready && engine != nil && !upToDate }

    struct Problem: Equatable { let title: String, text: String }

    /// Whether somebody left this check out. Her newest report may still have the old answer.
    func isExempt(_ check: Check) -> Bool { contents.exempt[check.id] != nil }
    /// Exempting needs the checks that came with this app, because older ones don't know how.
    func canExempt(_ check: Check) -> Bool { audit == .ready && upToDate && !AdminJob.alwaysOn.contains(check.id) }
    /// The app is where it should be, so it can be protected.
    static var isAtHome: Bool { Bundle.main.bundlePath == Engine.home }

    /// Looks now, and again when something changes in her folder. The timer is only for a report that's getting old.
    public func start() {
        guard timer == nil else { return }
        notifier = Notifier.real()
        notifier?.open = { [weak self] in self?.page = .overview; self?.openWindow() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in Task { @MainActor in await self?.reload() } }
        timer?.tolerance = 600
        Task { await reload() }
    }

    private func watch() {
        guard timer != nil, watching.count < 2 else { return }
        watching = [store.folder, store.folder.appendingPathComponent("runs")].compactMap { folder in
            Watching(folder) { [weak self] in Task { @MainActor in self?.somethingChanged() } }
        }
    }

    private func somethingChanged() {
        let working = store.working
        // A new working folder means that the password was right and she has started.
        if job == .check, glasses == nil, !working.subtracting(workingBefore).isEmpty, Glasses.wanted {
            glasses = Glasses()
            glasses?.look()
        }
        soon?.cancel()
        soon = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await reload(everything: false) }
        }
    }

    /// Without `everything` it only asks her what's waiting when there's a new report, because that takes a program.
    public func reload(everything: Bool = true) async {
        let store = store, installed = installed, engine = engine
        let (contents, audit, runsByHerself, upToDate, isProtected) = await Task.detached {
            (store.read(), installed.state, Audit.runsByHerself, engine?.isInstalled(in: installed.folder) ?? true, Engine.isProtected())
        }.value
        let isNew = contents != self.contents
        if isNew { self.contents = contents }
        self.audit = audit
        self.runsByHerself = runsByHerself
        self.upToDate = upToDate
        self.isProtected = isProtected || !Self.isAtHome
        if everything || isNew {
            let approvals = await Task.detached { installed.approvals(store: store.folder) }.value
            // A tick belongs to what was on the screen, so it goes when that changes.
            if approvals != self.approvals { self.approvals = approvals; ticks = [] }
        }
        loaded = true
        // Again after every update of lucy-audit, which always comes with a new report.
        if fixes.isEmpty || contents.reports.first?.version != fixesVersion {
            fixes = await Task.detached { installed.fixes() }.value
            fixesVersion = contents.reports.first?.version
        }
        watch()
        if let notifier {
            notifies = await notifier.allowed()
            if audit == .ready, runsByHerself { AtLogin.setOnce() }
            atLogin = AtLogin.on
            // Somebody who's looking at the window sees it there.
            if notifies == .yes { notifier.tell(contents, quietly: job == .check && NSApp.isActive) }
        }
    }

    /// macOS asks its question only after somebody chose this. Closing that question counts as a no.
    func askToNotify() {
        Task { if let notifier { notifies = await notifier.ask() } }
    }
    func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    func setAtLogin(_ on: Bool) {
        do { try AtLogin.set(on) } catch { problem = Problem(title: "macOS didn't change that", text: error.localizedDescription) }
        atLogin = AtLogin.on
    }
    private var fixesVersion: String?

    func check() {
        guard canCheck else { return }
        start(.check)
    }

    /// Asks macOS to do one job, then looks at what's there now.
    func start(_ job: AdminJob) {
        guard !busy else { return }
        self.job = job
        problem = nil
        note = nil
        workingBefore = store.working
        let before = contents.reports.first?.id
        Task {
            let ending = await Admin.run(job)
            fixesVersion = nil  // the steps may come from a new version now
            await reload()
            self.job = nil
            glasses?.stop()
            glasses = nil
            switch (ending, job) {
            case (.cancelled, _): break
            case (.failed(let why), _): problem = Problem(title: Self.couldNot(job), text: why)
            case (.done, .check) where contents.reports.first?.id == before && !contents.newestIsUnreadable:
                problem = Problem(title: Self.couldNot(job), text: "She finished, but there's no new report")
            case (.done, .check): page = .overview
            case (.done, .approve): if approvals?.lists.isEmpty == true { approving = false }
            case (.done, .setUp): await waitForFirst(after: before)
            case (.done, .update): note = "Her checks are up to date. Her two startup files are new as well, so her next report asks about them. That's expected."
            case (.done, .exempt(let id, _)): note = "\(title(id)) is exempt. The score changes at her next check-up."
            case (.done, .countAgain(let id)): note = "\(title(id)) counts again from her next check-up."
            case (.done, .verify): note = "That code is in her record, and nothing up to then was rewritten. Somebody who has seen one of her emails could copy its code, so still don't click, pay or log in because of an email."
            case (.done, .protect): note = "Only an administrator can change the app now. The old copy is in the Trash."
            case (.done, _): break
            }
        }
    }

    /// Her schedule starts with a check-up at once, unless there's a recent report already.
    private func waitForFirst(after before: String?) async {
        guard contents.reports.isEmpty else { return }
        waitingForFirst = true
        defer { waitingForFirst = false }
        // Up to twenty minutes. Verifying a big app such as Xcode can take macOS a long time.
        for _ in 0..<400 where contents.reports.first?.id == before && contents.stopped == nil && !contents.newestIsUnreadable {
            try? await Task.sleep(for: .seconds(3))
            await reload()
        }
    }

    private func title(_ id: String) -> String { contents.reports.first?.checks.first { $0.id == id }.map { "“\($0.title)”" } ?? id }

    private static func couldNot(_ job: AdminJob) -> String {
        switch job {
        case .check: "Lucy couldn't check this Mac"
        case .setUp: "Lucy couldn't be set up"
        case .update: "Lucy couldn't be updated"
        case .scheduleOn, .scheduleOff, .everyDays: "The schedule couldn't be changed"
        case .approve: "Lucy couldn't approve these"
        case .email: "The email couldn't be changed"
        case .exempt, .countAgain: "The exemption couldn't be changed"
        case .verify: "Don't trust that code"
        case .protect: "The app couldn't be protected"
        }
    }

    func open(_ report: Report) { NSWorkspace.shared.open(store.page(of: report)) }

    /// For LucyShots: shows made-up reports and never asks macOS for anything.
    public static func still(store: URL, installed: URL, page: Page, setUp: Bool = false, opened: Bool = false, oldest: Bool = false, notifies: Bool? = true) async -> Model {
        let model = Model(store: Store(folder: store), installed: Audit(folder: installed))
        await model.reload()
        model.fixes = Audit.stepsForPictures(in: installed)
        model.audit = setUp ? .missing : .ready
        model.engine = Engine(archive: installed.appendingPathComponent("README.md"), fingerprint: String(repeating: "0", count: 64))
        model.runsByHerself = true
        model.upToDate = true
        model.approvals = Approvals(json: Data(madeUpApprovals.utf8))
        model.page = page
        if oldest { model.contents.reports = model.contents.reports.suffix(1) }
        model.ticks = [.init(list: "watch_startup", number: 1)]
        if opened { model.opened = model.contents.reports.last }
        model.notifies = notifies.map { $0 ? .yes : .no } ?? .unknown
        model.atLogin = true
        model.isProtected = true
        if let left = model.newest?.checks.first(where: { $0.outcome == .pass && $0.weight == .minor }) { model.contents.exempt = [left.id: "I use this every day"] }
        return model
    }

    private static let madeUpApprovals = """
        {"report": "made up", "lists": [
          {"id": "watch_browser_extensions", "title": "No unapproved browser extension is installed", "weight": "important", "fingerprint": "\(String(repeating: "0", count: 64))", "shown_again": false, "changes": [
            {"number": 1, "name": "Example Tabs in Safari", "kind": "new", "before": null, "now": "made by ABCDE12345", "alone": false, "apple": false}]},
          {"id": "watch_startup", "title": "Nothing new starts by itself", "weight": "critical", "fingerprint": "\(String(repeating: "0", count: 64))", "shown_again": false, "changes": [
            {"number": 1, "name": "/Library/LaunchAgents/com.example.sync.plist", "kind": "changed", "before": "/opt/sync 1.0, made by ABCDE12345", "now": "/opt/sync 2.0, made by ABCDE12345", "alone": false, "apple": false},
            {"number": 2, "name": "/Library/LaunchDaemons/example.helper.plist", "kind": "new", "before": null, "now": "runs a script, /usr/local/bin/helper.sh", "alone": true, "apple": false}]}]}
        """
}
