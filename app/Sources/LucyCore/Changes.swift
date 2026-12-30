import Foundation

/// What is different between two reports.
public struct Change: Sendable, Identifiable, Equatable {
    public enum Direction: Int, Sendable { case worse, better, other }
    public let check: Check
    public let before: Outcome?  // nil when the older report didn't have this check
    public var id: String { check.id }

    public var direction: Direction {
        let open: Set<Outcome> = [.fail, .waiting, .unknown]
        let now = check.outcome
        guard let before else { return open.contains(now) ? .worse : .other }
        if now == .fail { return .worse }
        if before == .fail { return now == .pass ? .better : .other }
        if open.contains(now) { return open.contains(before) ? .other : .worse }
        return open.contains(before) && now == .pass ? .better : .other
    }
}

public struct Comparison: Sendable, Equatable {
    public let older: Report
    public let changes: [Change]
    /// nil when the two were scored in different ways, so nobody compares them.
    public let scoreChange: Int?

    public init(_ newer: Report, since older: Report) {
        self.older = older
        let before = Dictionary(uniqueKeysWithValues: older.checks.map { ($0.id, $0.outcome) })
        changes = newer.checks.enumerated()
            .filter { before[$0.element.id] != $0.element.outcome }
            .map { ($0.offset, Change(check: $0.element, before: before[$0.element.id])) }
            .sorted { ($0.1.direction.rawValue, $0.1.check.weight.rank, $0.0) < ($1.1.direction.rawValue, $1.1.check.weight.rank, $1.0) }
            .map(\.1)
        scoreChange = newer.scoring == older.scoring ? newer.score - older.score : nil
    }
}
