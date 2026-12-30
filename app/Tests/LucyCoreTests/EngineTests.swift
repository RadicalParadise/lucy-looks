import Foundation
import Testing
@testable import LucyCore

func run(_ program: String, _ words: [String]) throws -> (code: Int32, out: String, err: String) {
    let task = Process(), out = Pipe(), err = Pipe()
    task.executableURL = URL(fileURLWithPath: program)
    task.arguments = words
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = out
    task.standardError = err
    try task.run()
    let said = (out.fileHandleForReading.readDataToEndOfFile(), err.fileHandleForReading.readDataToEndOfFile())
    task.waitUntilExit()
    return (task.terminationStatus, String(decoding: said.0, as: UTF8.self), String(decoding: said.1, as: UTF8.self))
}

@Suite struct AskingMacOS {
    @Test func aStrangeFolderNameStaysOneWord() throws {
        for name in ["plain", "it's", "a b", "$(touch /tmp/x)", "\"; rm -rf /; \"", "back\\slash", "`id`", "two\nlines", "'; id; '"] {
            #expect(try run("/bin/sh", ["-c", "printf %s " + AdminJob.shellWord(name)]).out == name)
        }
        #expect(AdminJob.scriptWord("a\"b\\c") == "\"a\\\"b\\\\c\"")
    }

    @Test func onlySetUpNeedsTheArchive() throws {
        #expect(AdminJob.check.command(engine: nil) == "/Library/Lucy/bin/lucy-audit run")
        #expect(AdminJob.setUp.appleScript(engine: nil) == nil && AdminJob.update.appleScript(engine: nil) == nil)
        #expect(AdminJob.scheduleOff.appleScript(engine: nil)?.hasSuffix("with administrator privileges") == true)
    }

    @Test func theSecondCopyReadsBackTheSameJob() {
        let answer = "watch_startup:" + String(repeating: "0a", count: 32) + ":1,3"
        for job in [AdminJob.check, .scheduleOn, .scheduleOff, .setUp, .update, .approve([answer, answer]), .email(nil), .email("a.b+c@example.com"), .everyDays(14),
                    .exempt("os_safari_prevent_cross-site_tracking_enable", "It's \"fine\" $(id)"), .countAgain("open_ports"), .verify(String(repeating: "0f", count: 32)), .protect] {
            #expect(AdminJob(words: job.words) == job)
        }
        #expect(AdminJob.approve([answer]).command(engine: nil) == "/Library/Lucy/bin/lucy-audit approve --exactly '\(answer)'")
        #expect(AdminJob.email(nil).command(engine: nil) == "/Library/Lucy/bin/lucy-audit set report.to")
    }

    @Test(arguments: [[], ["run"], ["check", "x"], ["approve"], ["approve", "watch_x:1:1"], ["approve", "watch_x:" + String(repeating: "a", count: 64) + ":1\n"],
                      ["approve", "watch_x:" + String(repeating: "a", count: 64) + ":1; id"], ["email", "a@b; id"], ["email", "a@b\n"], ["email", "-x"], ["email", ""], ["every-days", "0"], ["every-days", "7; id"],
                      ["exempt", "open_ports"], ["exempt", "open_ports", ""], ["exempt", "open_ports", "two\nlines"], ["exempt", "open_ports", " space"], ["exempt", "open_ports", "-x"],
                      ["exempt", "open_ports", "hid\u{202E}den"], ["exempt", "open_ports", String(repeating: "a", count: 201)], ["exempt", "a b", "why"], ["exempt", "x; id", "why"], ["exempt", "-x", "why"],
                      ["exempt", "watch_settings", "why"], ["exempt", "lucy_protected", "why"], ["count-again", "watch_settings"], ["count-again", "x\n"], ["verify", "abc"], ["verify", String(repeating: "a", count: 64) + "\n"], ["protect", "/x"]])
    func anythingOddIsNoJob(_ words: [String]) { #expect(AdminJob(words: words) == nil) }

    @Test func anOddAnswerIsNeverRun() {
        #expect(AdminJob.approve(["'; id; '"]).command(engine: nil) == nil && AdminJob.approve([]).command(engine: nil) == nil)
        #expect(AdminJob.email("a b@c").command(engine: nil) == nil && AdminJob.everyDays(99).command(engine: nil) == nil)
    }

    @Test func aReasonStaysOneWord() throws {
        let command = try #require(AdminJob.exempt("open_ports", "it's $(id); \"x\" `y`").command(engine: nil))
        #expect(try run("/bin/sh", ["-c", command.replacingOccurrences(of: "/Library/Lucy/bin/lucy-audit", with: "printf '%s|'")]).out == "exempt|open_ports|it's $(id); \"x\" `y`|")
    }

    @Test func protectingTheAppNeverStopsSetUp() throws {
        let engine = try #require(Engine(archive: URL(fileURLWithPath: #filePath), fingerprint: String(repeating: "a", count: 64)))
        #expect(AdminJob.setUp.command(engine: engine)?.contains("lucy-protect") == false)
        #expect(AdminJob.update.command(engine: engine, andProtect: true)?.hasSuffix("2>/dev/null || true; }") == true)
        #expect(AdminJob.check.command(engine: engine, andProtect: true) == "/Library/Lucy/bin/lucy-audit run" && AdminJob.protect.command(engine: nil) == nil)
    }

    @Test func aBadFingerprintIsNoEngine() {
        let file = URL(fileURLWithPath: #filePath)
        #expect(Engine(archive: file, fingerprint: String(repeating: "a", count: 64)) != nil)
        #expect(Engine(archive: file, fingerprint: String(repeating: "a", count: 64) + "\n") == nil)
        #expect(Engine(archive: file, fingerprint: "*") == nil && Engine(archive: file, fingerprint: nil) == nil)
        #expect(Engine(archive: URL(fileURLWithPath: "/nowhere"), fingerprint: String(repeating: "a", count: 64)) == nil)
    }
}

/// Runs the real set-up command with admin rights, on a pretend engine in a pretend /Library.
@Suite(.enabled(if: geteuid() == 0)) struct SettingUp {
    let base = fresh(), archive: URL, engine: Engine

    init() throws {
        let made = fresh(), files = FileManager.default
        try files.createDirectory(at: base, withIntermediateDirectories: true)
        try files.createDirectory(at: made.appendingPathComponent("bin"), withIntermediateDirectories: true)
        let audit = "#!/bin/sh\n[ -e '\(base.path)/refuse' ] && { echo 'lucy-audit: No' >&2; exit 1; }\necho \"$@\" >>'\(base.path)/asked'\n"
        try audit.write(to: made.appendingPathComponent("bin/lucy-audit"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\nmkdir -p '\(base.path)/Lucy/bin' && cp \"$(dirname \"$0\")/lucy-audit\" '\(base.path)/Lucy/bin/'\n"
            .write(to: made.appendingPathComponent("bin/lucy-install"), atomically: true, encoding: .utf8)
        archive = fresh().appendingPathExtension("it's \"odd\" $(id).tar")
        #expect(try run("/bin/sh", ["-c", "chmod +x \"$1\"/bin/*; tar -cf \"$2\" -C \"$1\" bin", "sh", made.path, archive.path]).code == 0)
        engine = Engine(archive: archive, fingerprint: String(try run("/usr/bin/shasum", ["-a", "256", archive.path]).out.drop { $0 == "\\" }.prefix(64)))!
    }
    private func there(_ name: String) -> Bool { FileManager.default.fileExists(atPath: base.appendingPathComponent(name).path) }
    private func leftovers() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasPrefix("lucy-setup.") } }

    @Test func installsAndTurnsOnTheSchedule() throws {
        #expect(!engine.isInstalled(in: base.appendingPathComponent("Lucy")))
        let end = try run("/bin/sh", ["-c", engine.setUpCommand(schedule: true, base: base.path)])
        #expect(end.code == 0 && end.err == "")
        #expect(try String(contentsOf: base.appendingPathComponent("asked"), encoding: .utf8) == "schedule on\n")
        #expect(engine.isInstalled(in: base.appendingPathComponent("Lucy")))
        #expect(try leftovers().isEmpty)
    }

    @Test func anUpdateLeavesTheScheduleAlone() throws {
        #expect(try run("/bin/sh", ["-c", engine.setUpCommand(schedule: false, base: base.path)]).code == 0)
        #expect(there("Lucy/bin/lucy-audit") && !there("asked"))
    }

    @Test func anUpdateRenewsTheScheduleWhenThereIsOne() throws {
        try FileManager.default.createDirectory(at: base.appendingPathComponent("LaunchDaemons"), withIntermediateDirectories: true)
        try Data().write(to: base.appendingPathComponent("LaunchDaemons/looks.lucy.audit.plist"))
        #expect(try run("/bin/sh", ["-c", engine.setUpCommand(schedule: false, base: base.path)]).code == 0)
        #expect(try String(contentsOf: base.appendingPathComponent("asked"), encoding: .utf8) == "schedule on\n")
    }

    @Test func aChangedArchiveNeverRuns() throws {
        let file = try FileHandle(forWritingTo: archive)
        try file.seekToEnd()
        try file.write(contentsOf: Data([0]))
        try file.close()
        let end = try run("/bin/sh", ["-c", engine.setUpCommand(schedule: true, base: base.path)])
        #expect(end.code == 1 && end.err.contains("was changed") && !there("Lucy") && !there("asked"))
        #expect(try leftovers().isEmpty)
    }

    @Test func aLinkIsRefused() throws {
        let real = archive.appendingPathExtension("real")
        try FileManager.default.moveItem(at: archive, to: real)
        try FileManager.default.createSymbolicLink(at: archive, withDestinationURL: real)
        #expect(try run("/bin/sh", ["-c", engine.setUpCommand(schedule: true, base: base.path)]).code == 1)
        #expect(!there("Lucy"))
    }

    @Test func saysWhenOnlyTheScheduleFailed() throws {
        try Data().write(to: base.appendingPathComponent("refuse"))
        let end = try run("/bin/sh", ["-c", engine.setUpCommand(schedule: true, base: base.path)])
        #expect(end.code == 1 && end.err == "Lucy is installed, but she can't run by herself yet: No\n")
    }
}
