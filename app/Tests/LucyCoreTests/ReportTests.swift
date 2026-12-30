import Foundation
import Testing
@testable import LucyCore

func row(_ id: String, _ result: String, _ weight: String = "minor") -> String {
    #"{"id": "\#(id)", "result": "\#(result)", "detail": "d", "title": "t \#(id)", "area": "A", "weight": "\#(weight)", "who": "everyone", "source": "", "seconds": 0.1}"#
}
func json(_ rows: [String], counts: [String: Int], score: String = "80", verdict: String = "amber", scoring: Int = 3,
          started: String = "2026-12-28T09:00:00+0200") -> Data {
    let all = Outcome.allCases.map { "\"\($0.rawValue)\": \(counts[$0.rawValue] ?? 0)" }.joined(separator: ", ")
    return Data("""
        {"lucy": "0.3.0", "checks_fingerprint": "a", "settings_fingerprint": "b", "started": "\(started)", "finished": "x", "admin": true,
         "locked": true, "scoring": \(scoring), "macos": "macOS 26", "score": \(score), "verdict": "\(verdict)", "counts": {\(all)}, "results": [\(rows.joined(separator: ","))]}
        """.utf8)
}
func report(_ rows: [(String, String)], scoring: Int = 3, score: Int = 80) throws -> Report {
    var counts: [String: Int] = [:]
    for r in rows { counts[r.1, default: 0] += 1 }
    return try Report(id: "r", json: json(rows.map { row($0.0, $0.1) }, counts: counts, score: "\(score)", scoring: scoring))
}

@Suite struct Reading {
    @Test func readsAReport() throws {
        let r = try Report(id: "x", json: json([row("a", "pass"), row("b", "fail"), row("c", "fail", "important")], counts: ["pass": 1, "fail": 2]))
        #expect(r.score == 80)
        #expect(r.checks(.fail).map(\.id) == ["c", "b"])
        #expect(r.started == Date(timeIntervalSince1970: 1_798_441_200))
        #expect(r.verdictWords == "Some things to improve")
    }
    @Test func anUnknownWordIsNeverAPass() throws {
        // The audit would count its own new word, so the totals stop matching and the report is refused.
        #expect(throws: ReportProblem.self) { try Report(id: "x", json: json([row("a", "splendid")], counts: [:])) }
        let r = try Report(id: "x", json: json([row("a", "splendid")], counts: ["unknown": 1]))
        #expect(r.checks[0].outcome == .unknown)
    }
    @Test func anUnknownWeightCountsAsCritical() throws {
        let r = try Report(id: "x", json: json([row("a", "unknown", "huge")], counts: ["unknown": 1]))
        #expect(r.checks[0].weight == .critical)
        #expect(r.verdictWords == "Can't say yet")
    }
    @Test(arguments: [
        json([row("a", "pass")], counts: ["pass": 2]),
        json([row("a", "fail")], counts: ["fail": 1], verdict: "green"),
        json([row("a", "fail", "critical")], counts: ["fail": 1], verdict: "amber"),
        json([row("a", "pass")], counts: ["pass": 1], score: "101", verdict: "green"),
        json([row("a", "pass")], counts: ["pass": 1], score: "-1", verdict: "green"),
        json([row("a", "pass")], counts: ["pass": 1], score: "null", verdict: "green"),
        json([row("a", "pass")], counts: ["pass": 1], verdict: "purple"),
        json([row("a", "pass"), row("a", "pass")], counts: ["pass": 2]),
        json([], counts: [:], verdict: "green"),
        json([row("a", "pass")], counts: ["pass": 1], started: "yesterday"),
        Data("{".utf8), Data(),
    ])
    func refusesAReportThatDoesNotAddUp(_ data: Data) {
        #expect(throws: ReportProblem.self) { try Report(id: "x", json: data) }
    }
}

@Suite struct Comparing {
    @Test func sortsWhatChanged() throws {
        let old = try report([("a", "pass"), ("b", "fail"), ("c", "pass"), ("d", "fail"), ("e", "pass"), ("g", "unknown")], score: 70)
        let new = try report([("a", "fail"), ("b", "pass"), ("c", "unknown"), ("d", "accepted"), ("e", "pass"), ("f", "waiting"), ("g", "not_here")])
        let c = Comparison(new, since: old)
        #expect(c.scoreChange == 10)
        #expect(c.changes.filter { $0.direction == .worse }.map(\.id) == ["a", "c", "f"])
        #expect(c.changes.filter { $0.direction == .better }.map(\.id) == ["b"])
        // Accepting a problem, or a check that no longer applies, isn't an improvement.
        #expect(c.changes.filter { $0.direction == .other }.map(\.id) == ["d", "g"])
    }
    @Test func losingSightOfAProblemIsNotBetter() throws {
        let c = Comparison(try report([("a", "unknown")]), since: try report([("a", "fail")]))
        #expect(c.changes.map(\.direction) == [.other])
    }
    @Test func scoresCountedDifferentlyAreNotCompared() throws {
        #expect(Comparison(try report([("a", "pass")], scoring: 4), since: try report([("a", "pass")])).scoreChange == nil)
    }
}
