import Foundation
import Testing
@testable import LucyCore

@Suite struct Cutting {
    @Test func aPathInSystemSettings() {
        #expect(Step.steps(from: "Open System Settings → Privacy & Security → FileVault and turn it on. Keep the recovery key somewhere safe.") ==
            [Step("Open System Settings."), Step("Choose Privacy & Security, then FileVault."), Step("Turn it on."), Step("Keep the recovery key somewhere safe.")])
        #expect(Step.steps(from: "Open System Settings → General → Software Update, click the ⓘ next to Automatic Updates and turn everything on.").map(\.text) ==
            ["Open System Settings.", "Choose General, then Software Update.", "Click the ⓘ next to Automatic Updates and turn everything on."])
        #expect(Step.steps(from: "Open System Settings → Apple Intelligence & Siri to turn it off yourself.").last == Step("Turn it off yourself."))
        #expect(Step.steps(from: "Open System Settings → Network → your connection → Details → Proxies. Turn off anything.").map(\.text) ==
            ["Open System Settings.", "Choose Network, then your connection, then Details, then Proxies.", "Turn off anything."])
    }
    @Test func aCommandToPaste() {
        #expect(Step.steps(from: "In Terminal, run: sudo launchctl disable system/org.apache.httpd") == [Step("Open Terminal and run this:", command: "sudo launchctl disable system/org.apache.httpd")])
        // This one isn't complete until somebody fills in the folder.
        #expect(Step.steps(from: "In Terminal, run: chmod -R go-rwx on the folder named here.").allSatisfy { $0.command == nil })
    }
    @Test func nothingStaysNothing() { #expect(Step.steps(from: "").isEmpty) }
}

@Suite struct Severity {
    @Test func groupsAndCounts() throws {
        let r = try Report(id: "x", json: json([row("a", "fail"), row("b", "fail", "critical"), row("c", "fail", "critical"), row("d", "pass", "important")], counts: ["fail": 3, "pass": 1], verdict: "red"))
        #expect(r.groups(.fail).map(\.weight) == [.critical, .minor])
        #expect(r.amounts(.fail) == "2 critical and 1 minor" && r.amounts(.fail, without: ["b", "c"]) == "1 minor" && r.amounts(.unknown) == nil)
        #expect(Weight.allCases.map(\.bars) == [3, 2, 1])
    }
}

@Suite struct Exempting {
    @Test func readsWhatWasLeftOut() {
        #expect(Store.exempt(in: "# skip.a = no\nskip.b = We use it = daily\nskip.c =\nevery_days = 7\n") == ["b": "We use it = daily"])
    }
}

@Suite struct Telling {
    let now = Date(timeIntervalSince1970: 1_798_441_200 + 3600)

    @Test func oneNewReport() throws {
        var contents = Store.Contents()
        contents.reports = [try Report(id: "2026-12-28-090000", json: json([row("a", "fail"), row("b", "fail", "important"), row("c", "waiting")], counts: ["fail": 2, "waiting": 1]))]
        #expect(News.about(contents, at: now) == [News(kind: "report", value: "2026-12-28-090000", title: "Lucy checked this Mac: 80 out of 100", text: "Some things to improve. To fix: 1 important and 1 minor. 1 question for you.")])
        contents.exempt = ["b": "why"]
        #expect(News.about(contents, at: now)[0].text.contains("To fix: 1 minor."))
        #expect(News.about(contents, at: now.addingTimeInterval(20 * 86400)).map(\.kind) == ["late", "report"])
    }
    @Test func anUnreadableReportIsNeverAScore() throws {
        var contents = Store.Contents()
        contents.reports = [try Report(id: "2026-12-28-090000", json: json([row("a", "pass")], counts: ["pass": 1], verdict: "green"))]
        contents.unreadable = [.init(id: "2026-12-29-090000", reason: "x")]
        contents.stopped = "Why"
        #expect(News.about(contents, at: now).map(\.kind) == ["stopped", "unreadable"])
        #expect(News.about(Store.Contents(), at: now).isEmpty)
    }
}
