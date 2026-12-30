import Foundation

/// What's waiting for a person to approve, as `lucy-audit changes` tells it.
public struct Approvals: Decodable, Equatable, Sendable {
    public struct Change: Decodable, Equatable, Sendable {
        public enum Kind: String, Decodable, Sendable { case new, gone, changed }
        public let number: Int, name: String, kind: Kind
        public let before: String?, now: String?
        public let alone: Bool   // needs a decision of its own, such as something unsigned
        public let apple: Bool   // only uses Apple's own programs
    }
    public struct List: Decodable, Equatable, Sendable, Identifiable {
        public let id: String, title: String, weight: String, fingerprint: String
        public let shown_again: Bool
        public let changes: [Change]

        /// Nothing is there, and a person still has to say that's right. lucy-audit calls that number 0.
        public var numbers: [Int] { changes.isEmpty ? [0] : changes.map(\.number) }
        /// The ones that may be ticked together.
        public var together: [Int] { changes.isEmpty ? [0] : changes.filter { !$0.alone }.map(\.number) }
    }
    public let report: String
    public let lists: [List]

    /// Nil when anything about it is odd. Then there's nothing to tick.
    public init?(json: Data) {
        guard let read = try? JSONDecoder().decode(Self.self, from: json), Set(read.lists.map(\.id)).count == read.lists.count,
              read.lists.allSatisfy({ list in
                  AdminJob.isAnswer("\(list.id):\(list.fingerprint):0") && list.changes.map(\.number) == Array(1..<(list.changes.count + 1))
              }) else { return nil }
        self = read
    }

    public struct Tick: Hashable, Sendable {
        public let list: String, number: Int
        public init(list: String, number: Int) { self.list = list; self.number = number }
    }

    /// Only numbers and fingerprints, so lucy-audit approves exactly what was on the screen, or nothing.
    public func answers(_ ticks: Set<Tick>) -> [String] {
        lists.compactMap { list in
            let picked = list.numbers.filter { ticks.contains(Tick(list: list.id, number: $0)) }
            return picked.isEmpty ? nil : "\(list.id):\(list.fingerprint):" + picked.map(String.init).joined(separator: ",")
        }
    }
}

extension Audit {
    /// Asks the installed lucy-audit, without admin rights. Nil when she can't say, or when she's an older version.
    public func approvals(store: URL) -> Approvals? {
        guard state == .ready else { return nil }
        return Self.output(of: "/bin/zsh", ["-f", program.path, "changes", "--store", store.path]).flatMap(Approvals.init)
    }
}
