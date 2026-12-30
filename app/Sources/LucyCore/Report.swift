import Foundation

/// How one check ended. The words are the ones lucy-audit writes.
public enum Outcome: String, Sendable, CaseIterable {
    case fail, waiting, unknown, accepted, pass
    case notHere = "not_here"

    public var word: String {
        switch self {
        case .pass: "Pass"
        case .fail: "Fix"
        case .accepted: "Accepted"
        case .waiting: "For you"
        case .unknown: "Couldn't check"
        case .notHere: "Doesn't apply"
        }
    }
}

public enum Weight: String, Sendable, CaseIterable {
    case critical, important, minor

    public var word: String { rawValue.capitalized }

    /// What it means for the person, and for the score. The numbers are the ones lucy-audit adds up.
    public var meaning: String {
        switch self {
        case .critical: "Do these today. While one is open, the whole result stays red."
        case .important: "Do these this week. Each one counts three times as much as a minor one."
        case .minor: "Do these when you have time. Each one counts for a little."
        }
    }
    /// How many of the three bars are filled in.
    public var bars: Int { 3 - rank }

    public var rank: Int {
        switch self {
        case .critical: 0
        case .important: 1
        case .minor: 2
        }
    }
}

public struct Check: Sendable, Identifiable, Equatable {
    public let id: String
    public let outcome: Outcome
    public let detail: String
    public let title: String
    public let area: String
    public let weight: Weight
    public let source: String
    public var leftOut = false  // somebody exempted it, so it isn't in the score

    public var word: String { leftOut ? "Exempt" : outcome.word }
}

public enum Verdict: String, Sendable { case red, amber, green }

public struct ReportProblem: Error, Equatable, CustomStringConvertible {
    public let description: String
    public init(_ text: String) { description = text }
}

/// One run of lucy-audit, as it wrote it in results.json.
public struct Report: Sendable, Identifiable, Equatable {
    public let id: String  // the name of its folder
    public let started: Date
    public let score: Int
    public let verdict: Verdict
    public let scoring: Int
    public let macOS: String
    public let version: String
    public let checks: [Check]

    public func count(_ outcome: Outcome) -> Int { checks.count { $0.outcome == outcome } }

    /// Everything with this outcome, most important first. Otherwise in the audit's own order.
    public func checks(_ outcome: Outcome) -> [Check] {
        checks.enumerated().filter { $0.element.outcome == outcome }
            .sorted { ($0.element.weight.rank, $0.offset) < ($1.element.weight.rank, $1.offset) }
            .map(\.element)
    }

    /// The same, in groups. A group with nothing in it is left out.
    public func groups(_ outcome: Outcome, without left: Set<String> = []) -> [(weight: Weight, checks: [Check])] {
        let all = checks(outcome).filter { !left.contains($0.id) }
        return Weight.allCases.map { weight in (weight, all.filter { $0.weight == weight }) }.filter { !$0.checks.isEmpty }
    }

    /// Such as "1 critical, 4 important and 9 minor". Nil when there are none.
    public func amounts(_ outcome: Outcome, without left: Set<String> = []) -> String? {
        let parts = groups(outcome, without: left).map { "\($0.checks.count) \($0.weight.rawValue)" }
        guard let last = parts.last else { return nil }
        return parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The areas in the audit's own order.
    public var areas: [String] {
        var seen = Set<String>()
        return checks.map(\.area).filter { seen.insert($0).inserted }
    }

    public var verdictWords: String {
        let critical = { (o: Outcome) in checks.contains { $0.outcome == o && $0.weight == .critical } }
        switch verdict {
        case .red: return "Needs attention now"
        case .green: return "All clear"
        case .amber:
            if critical(.unknown) { return "Can't say yet" }
            if critical(.waiting) { return "Waiting for you" }
            return count(.fail) > 0 ? "Some things to improve" : "Good, with some gaps"
        }
    }
}

extension Report {
    private struct File: Decodable {
        struct Row: Decodable {
            let id, result, detail, title, area, weight: String
            let source: String?
            let left_out: Bool?
        }
        let lucy, started, macos, verdict: String
        let score, scoring: Int
        let counts: [String: Int]
        let results: [Row]
    }

    /// Reads results.json. Whatever she can't be sure about is an error or "couldn't check", never a pass.
    public init(id: String, json: Data) throws {
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: json) } catch { throw ReportProblem("It isn't in a form this app can read") }
        guard let verdict = Verdict(rawValue: file.verdict) else { throw ReportProblem("It has a result this app doesn't know") }
        guard (0...100).contains(file.score) else { throw ReportProblem("Its score is out of range") }
        guard let started = Self.time(file.started) else { throw ReportProblem("It has no usable date") }
        guard !file.results.isEmpty else { throw ReportProblem("It has no checks in it") }
        guard Set(file.results.map(\.id)).count == file.results.count else { throw ReportProblem("It has the same check twice") }

        self.id = id
        self.started = started
        self.verdict = verdict
        score = file.score
        scoring = file.scoring
        macOS = file.macos
        version = file.lucy
        checks = file.results.map {
            Check(id: $0.id, outcome: Outcome(rawValue: $0.result) ?? .unknown, detail: $0.detail, title: $0.title,
                  area: $0.area, weight: Weight(rawValue: $0.weight) ?? .critical, source: $0.source ?? "",
                  leftOut: $0.result == Outcome.notHere.rawValue && $0.left_out == true)
        }
        for outcome in Outcome.allCases where file.counts[outcome.rawValue] != count(outcome) {
            throw ReportProblem("Its totals don't match its checks")
        }
        // A green result with something open can't come from lucy-audit.
        if verdict == .green, count(.fail) + count(.unknown) + count(.waiting) > 0 { throw ReportProblem("Its result doesn't match its checks") }
        if verdict != .red, checks.contains(where: { $0.outcome == .fail && $0.weight == .critical }) { throw ReportProblem("Its result doesn't match its checks") }
    }

    static func time(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return format.date(from: text)
    }
}
