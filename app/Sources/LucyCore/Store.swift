import Foundation

/// The folder where lucy-audit keeps her reports. The app only ever reads it.
public struct Store: Sendable {
    public static let shared = URL(fileURLWithPath: "/Library/Application Support/Lucy", isDirectory: true)

    public enum Access: Sendable, Equatable { case ready, missing, notAllowed }
    public struct Unreadable: Sendable, Equatable, Identifiable {
        public let id: String
        public let reason: String
    }
    public struct Contents: Sendable, Equatable {
        public var access = Access.ready
        public var reports: [Report] = []  // newest first
        public var unreadable: [Unreadable] = []
        public var stopped: String?  // why the last scheduled check-up didn't finish
        public var everyDays = 7
        public var emailTo: String?  // where the monthly report goes
        public var exempt: [String: String] = [:]  // the checks somebody left out, and why
        public init() {}

        /// The newest folder is what counts. When that one can't be read, an older score isn't today's.
        public var newestIsUnreadable: Bool {
            guard let bad = unreadable.first?.id else { return false }
            return reports.first.map { bad > $0.id } ?? true
        }
        /// lucy-tell also gives her two days before she says a check-up is late.
        public func daysLate(at now: Date) -> Int? {
            guard let last = reports.first?.started else { return nil }
            let days = Int(now.timeIntervalSince(last) / 86400)
            return days > everyDays + 2 ? days : nil
        }
    }

    public let folder: URL
    public init(folder: URL = Store.shared) { self.folder = folder }

    public func page(of report: Report) -> URL { folder.appendingPathComponent("runs/\(report.id)/report.html") }

    public func read() -> Contents {
        var all = Contents()
        let files = FileManager.default
        let runs = folder.appendingPathComponent("runs", isDirectory: true)
        let names: [String]
        do { names = try files.contentsOfDirectory(atPath: runs.path) } catch {
            all.access = Self.isDenied(error) ? .notAllowed : .missing
            return all
        }
        for name in names.filter(Self.isRunName).sorted(by: >) {
            do {
                let data = try Self.contents(runs.appendingPathComponent("\(name)/results.json"), limit: 5_000_000)
                all.reports.append(try Report(id: name, json: data))
            } catch let problem as ReportProblem { all.unreadable.append(.init(id: name, reason: problem.description)) }
            catch { all.unreadable.append(.init(id: name, reason: "It couldn't be opened")) }
        }
        if let data = try? Self.contents(folder.appendingPathComponent("stopped"), limit: 20_000) {
            let line = String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
            all.stopped = line.isEmpty ? "She didn't say why" : line
        }
        if let data = try? Self.contents(folder.appendingPathComponent("settings.conf"), limit: 200_000) {
            let settings = String(decoding: data, as: UTF8.self)
            all.everyDays = Self.everyDays(in: settings)
            all.emailTo = Self.setting("report.to", in: settings)
            all.exempt = Self.exempt(in: settings)
        }
        return all
    }

    /// The working folders of check-ups. lucy-audit makes one when it starts, and takes it away at the end.
    public var working: Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".work.") })
    }

    static func exempt(in settings: String) -> [String: String] {
        var found: [String: String] = [:]
        for line in settings.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0].hasPrefix("skip."), !parts[1].isEmpty { found[String(parts[0].dropFirst(5))] = parts[1] }
        }
        return found
    }

    static func isRunName(_ name: String) -> Bool {
        name.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}b*$", options: .regularExpression) != nil
    }

    static func everyDays(in settings: String) -> Int {
        setting("every_days", in: settings).flatMap(Int.init).flatMap { (1...31).contains($0) ? $0 : nil } ?? 7
    }

    static func setting(_ name: String, in settings: String) -> String? {
        for line in settings.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == name, !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }

    /// Only an ordinary file, never a link, and never more than the limit.
    static func contents(_ file: URL, limit: Int) throws -> Data {
        let about = try FileManager.default.attributesOfItem(atPath: file.path)
        guard about[.type] as? FileAttributeType == .typeRegular else { throw ReportProblem("It isn't an ordinary file") }
        guard let size = about[.size] as? NSNumber, size.intValue <= limit else { throw ReportProblem("It's far bigger than a report should be") }
        return try Data(contentsOf: file)
    }

    private static func isDenied(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileReadNoPermission.rawValue { return true }
        let under = error.userInfo[NSUnderlyingErrorKey] as? NSError
        return [error, under].contains { $0?.domain == NSPOSIXErrorDomain && ($0?.code == Int(EACCES) || $0?.code == Int(EPERM)) }
    }
}
