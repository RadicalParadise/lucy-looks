import Foundation

/// One thing to do, and what to paste in Terminal if that's how it's done.
public struct Step: Sendable, Equatable {
    public let text: String
    public let command: String?
    public init(_ text: String, command: String? = nil) { self.text = text; self.command = command }

    /// Cuts what a check says to do into steps. The words stay the same, except around "Open System Settings → … and".
    public static func steps(from text: String) -> [Step] { sentences(text).flatMap(steps(in:)) }

    /// Whether the steps start in System Settings, so the app can offer to open it.
    public static func useSystemSettings(_ steps: [Step]) -> Bool { steps.contains { $0.text == openSettings } }

    static let openSettings = "Open System Settings."

    // A dot inside a name, such as org.apache.httpd, has no space after it.
    static func sentences(_ text: String) -> [String] {
        var found: [String] = [], now = ""
        let letters = Array(text)
        for (at, letter) in letters.enumerated() {
            now.append(letter)
            guard letter == ".", at + 2 < letters.count, letters[at + 1] == " ", letters[at + 2].isUppercase else { continue }
            found.append(now.trimmingCharacters(in: .whitespaces))
            now = ""
        }
        let last = now.trimmingCharacters(in: .whitespaces)
        return last.isEmpty ? found : found + [last]
    }

    private static func steps(in sentence: String) -> [Step] {
        let terminal = "In Terminal, run: ", settings = "Open System Settings → "
        if sentence.hasPrefix(terminal), !sentence.contains(" on the ") {
            return [Step("Open Terminal and run this:", command: String(sentence.dropFirst(terminal.count)))]
        }
        guard sentence.hasPrefix(settings) else { return [Step(sentence)] }
        let rest = String(sentence.dropFirst(settings.count))
        // Where the last arrow's name ends and the doing begins.
        let last = rest.range(of: " → ", options: .backwards)?.upperBound ?? rest.startIndex
        let ends = [" and ", ", ", " to "].compactMap { rest.range(of: $0, range: last..<rest.endIndex) }.min { $0.lowerBound < $1.lowerBound }
        let path = (ends.map { String(rest[..<$0.lowerBound]) } ?? rest).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var steps = [Step(openSettings), Step("Choose " + path.components(separatedBy: " → ").joined(separator: ", then ") + ".")]
        if let ends {
            let doing = String(rest[ends.upperBound...])
            steps.append(Step(doing.prefix(1).uppercased() + doing.dropFirst()))
        }
        return steps
    }
}
