import Foundation
import Testing
@testable import LucyCore

let home = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let zsh = ["/bin/zsh", "/usr/bin/zsh"].first { FileManager.default.isExecutableFile(atPath: $0) }!

func fresh() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("lucy-test-\(UUID().uuidString)", isDirectory: true) }
func madeUp() throws -> URL {
    let to = fresh(), task = Process()
    task.executableURL = URL(fileURLWithPath: zsh)
    task.arguments = ["-f", home.appendingPathComponent("app/tools/made-up-reports.zsh").path, to.path]
    try task.run()
    task.waitUntilExit()
    #expect(task.terminationStatus == 0)
    return to
}
func newest(_ store: URL) -> URL {
    let runs = store.appendingPathComponent("runs")
    return runs.appendingPathComponent(try! FileManager.default.contentsOfDirectory(atPath: runs.path).sorted().last!)
}

@Suite struct Folder {
    @Test func readsWhatLucyReallyWrites() throws {
        let store = try madeUp()
        defer { try? FileManager.default.removeItem(at: store) }
        let all = Store(folder: store).read()
        #expect(all.access == .ready && all.reports.count == 4 && all.unreadable.isEmpty && all.stopped == nil)
        #expect(all.reports.map(\.started) == all.reports.map(\.started).sorted(by: >))
        for r in all.reports {
            // The app works out these words by itself, so make sure they're the ones she uses.
            let text = try String(contentsOf: store.appendingPathComponent("runs/\(r.id)/summary.txt"), encoding: .utf8)
            #expect(text.contains("Score: \(r.score) out of 100. \(r.verdictWords)."))
            #expect(FileManager.default.fileExists(atPath: Store(folder: store).page(of: r).path))
        }
        #expect(all.reports[0].checks(.waiting).count == 1 && all.reports[3].verdict == .red)
        #expect(all.daysLate(at: Date()) == nil)
        #expect(all.daysLate(at: Date(timeIntervalSinceNow: 12 * 86400)) == 12)
    }
    @Test func aDamagedNewestReportIsNotSkippedQuietly() throws {
        let store = try madeUp()
        defer { try? FileManager.default.removeItem(at: store) }
        #expect(!Store(folder: store).read().newestIsUnreadable)
        try Data("{}".utf8).write(to: newest(store).appendingPathComponent("results.json"))
        let all = Store(folder: store).read()
        #expect(all.newestIsUnreadable && all.reports.count == 3 && all.unreadable.count == 1)
    }
    @Test func aLinkIsNotAReport() throws {
        let store = try madeUp()
        defer { try? FileManager.default.removeItem(at: store) }
        let file = newest(store).appendingPathComponent("results.json"), other = store.appendingPathComponent("elsewhere")
        try FileManager.default.moveItem(at: file, to: other)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: other)
        #expect(Store(folder: store).read().newestIsUnreadable)
    }
    @Test func saysWhyThereIsNothing() throws {
        #expect(Store(folder: fresh()).read().access == .missing)
        guard geteuid() != 0 else { return }  // root can open everything
        let store = try madeUp(), runs = store.appendingPathComponent("runs").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: runs)
        #expect(Store(folder: store).read().access == .notAllowed)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runs)
        try FileManager.default.removeItem(at: store)
    }
    @Test func readsWhyAScheduledRunStopped() throws {
        let store = try madeUp()
        defer { try? FileManager.default.removeItem(at: store) }
        try Data("Her settings are wrong.\nMore".utf8).write(to: store.appendingPathComponent("stopped"))
        #expect(Store(folder: store).read().stopped == "Her settings are wrong.")
    }
    @Test func onlyRealRunNamesCount() {
        #expect(Store.isRunName("2026-12-28-091500") && Store.isRunName("2026-12-28-091500b"))
        #expect(!Store.isRunName("../2026-12-28-091500") && !Store.isRunName(".DS_Store") && !Store.isRunName("2026-12-28-091500x"))
    }
    @Test func readsTheDaysBetweenCheckUps() {
        #expect(Store.everyDays(in: "# every_days = 3\nevery_days = 14\n") == 14)
        #expect(Store.everyDays(in: "every_days = 400") == 7 && Store.everyDays(in: "") == 7)
    }
}

@Suite struct Installed {
    @Test func everyCheckHasSteps() throws {
        let fixes = Audit.fixes(in: home, zsh: zsh)
        let store = try madeUp()
        defer { try? FileManager.default.removeItem(at: store) }
        let ids = Store(folder: store).read().reports[0].checks.map(\.id)
        #expect(ids.count > 100 && ids.allSatisfy { !(fixes[$0] ?? "").isEmpty })
    }
    @Test func neverTrustsACopyOthersCanChange() throws {
        let copy = fresh()
        try FileManager.default.createDirectory(at: copy.appendingPathComponent("bin"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: copy) }
        #expect(Audit(folder: copy).state == .missing)
        try Data("x".utf8).write(to: copy.appendingPathComponent("bin/lucy-audit"))
        #expect(Audit(folder: copy).state == .unsafe)  // it's in a folder anybody can write to
        #expect(Audit(folder: copy).fixes(zsh: zsh).isEmpty)
        #expect(Audit.onlyRootCanChange("/usr/bin/env") || Audit.onlyRootCanChange("/bin/ls"))
    }
    @Test func seesTheOtherKindOfPermission() {
        #expect(Audit.grantsWriting("!#acl 1\nuser:X:alex:501:allow:write,append"))
        #expect(!Audit.grantsWriting("!#acl 1\ngroup:X:everyone:12:deny:delete"))
        #expect(!Audit.grantsWriting("!#acl 1\nuser:X:alex:501:allow:read"))
    }
    @Test func oddOutputGivesNoSteps() {
        #expect(Audit.pairs("a\0b\0") == ["a": "b"])
        #expect(Audit.pairs("a\0b\0c\0").isEmpty && Audit.pairs("a\0b").isEmpty && Audit.pairs("").isEmpty)
    }
}
