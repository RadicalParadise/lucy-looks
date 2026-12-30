import Foundation
import LucyCore

/// Doing one of the AdminJobs. The app has no admin rights: macOS shows its own password window, and Lucy never
/// sees what's typed. This happens in a second copy of the app, because it waits until the job is done.
public enum Admin {
    static let flag = "--as-administrator"

    enum Ending: Equatable { case done, cancelled, failed(String) }

    /// The second copy: does the job, prints what went wrong, and ends. Returns when this isn't the second copy.
    public static func runIfAsked(_ words: [String] = CommandLine.arguments) {
        guard let at = words.firstIndex(of: flag) else { return }
        guard let job = AdminJob(words: Array(words[(at + 1)...])), let script = job.appleScript(engine: .bundled, andProtect: Bundle.main.bundlePath == Engine.home && !Engine.isProtected()),
              let command = NSAppleScript(source: script) else { print("The app doesn't know how to do that"); exit(1) }
        var problem: NSDictionary?
        command.executeAndReturnError(&problem)
        guard let problem else { exit(0) }
        if problem[NSAppleScript.errorNumber] as? Int == -128 { exit(2) }
        print(problem[NSAppleScript.errorMessage] as? String ?? "macOS didn't say why")
        exit(1)
    }

    static func run(_ job: AdminJob) async -> Ending {
        guard let app = Bundle.main.executableURL else { return .failed("The app can't find itself") }
        return await Task.detached {
            let task = Process(), out = Pipe()
            task.executableURL = app
            task.arguments = [flag] + job.words
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = out
            task.standardError = FileHandle.nullDevice
            do { try task.run() } catch { return .failed("macOS couldn't start her") }
            let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            task.waitUntilExit()
            switch task.terminationStatus {
            case 0: return .done
            case 2: return .cancelled
            default: return .failed(firstLine(said))
            }
        }.value
    }

    static func firstLine(_ text: String) -> String {
        var line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "She stopped without saying why"
        for name in ["lucy-audit: ", "lucy-install: "] where line.hasPrefix(name) { line.removeFirst(name.count) }
        return line
    }
}
