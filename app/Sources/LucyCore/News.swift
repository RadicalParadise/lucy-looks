import Foundation

/// What's worth a notification, in the app's own words. Each piece is told once: when its value is new.
public struct News: Sendable, Equatable {
    public let kind: String   // one of a few fixed names
    public let value: String  // what makes this one different from the last
    public let title: String
    public let text: String

    public static func about(_ contents: Store.Contents, at now: Date) -> [News] {
        let day = now.formatted(.iso8601.year().month().day())
        var all: [News] = []
        // These come back every day until they're solved.
        if let stopped = contents.stopped { all.append(News(kind: "stopped", value: "\(day) \(stopped)", title: "Lucy couldn't check this Mac", text: stopped)) }
        if let days = contents.daysLate(at: now) {
            all.append(News(kind: "late", value: day, title: "Lucy hasn't checked this Mac for \(days) days", text: "Open her and choose Check now."))
        }
        if contents.newestIsUnreadable, let bad = contents.unreadable.first {
            all.append(News(kind: "unreadable", value: bad.id, title: "Lucy's newest report can't be read", text: "Somebody may have changed it. Open her to see what to do."))
        } else if let report = contents.reports.first {
            let left = Set(contents.exempt.keys)
            var text = report.verdictWords + "."
            if let fix = report.amounts(.fail, without: left) { text += " To fix: \(fix)." }
            let waiting = report.count(.waiting)
            if waiting > 0 { text += " \(waiting) \(waiting == 1 ? "question" : "questions") for you." }
            all.append(News(kind: "report", value: report.id, title: "Lucy checked this Mac: \(report.score) out of 100", text: text))
        }
        return all
    }
}
