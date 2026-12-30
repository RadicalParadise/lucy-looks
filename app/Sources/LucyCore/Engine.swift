import Foundation

/// The copy of lucy-audit that travels inside the app: one archive, and the fingerprint it should have.
public struct Engine: Sendable, Equatable {
    public let archive: URL
    public let fingerprint: String

    /// Nil when there's no archive, or no proper fingerprint to compare it with.
    public init?(archive: URL?, fingerprint: String?) {
        guard let archive, let fingerprint, FileManager.default.fileExists(atPath: archive.path),
              fingerprint.range(of: "^[0-9a-f]{64}\\z", options: .regularExpression) != nil else { return nil }
        self.archive = archive
        self.fingerprint = fingerprint
    }

    public static let bundled = Engine(archive: Bundle.main.url(forResource: "engine", withExtension: "tar"),
                                       fingerprint: Bundle.main.object(forInfoDictionaryKey: "LucyEngine") as? String)

    /// Set up leaves the fingerprint beside the installed copy, so the app can tell whether it's the same one.
    public func isInstalled(in folder: URL) -> Bool {
        guard let data = try? Store.contents(folder.appendingPathComponent("engine.sha256"), limit: 200) else { return false }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == fingerprint
    }

    // This part runs with admin rights. Any program of this person's could change the archive, so it's
    // first copied to a new folder that only root can touch. That copy is compared with the fingerprint,
    // and nothing in it runs before it matches.
    static let setUpScript = """
        emulate -R zsh
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        umask 077
        stop() { print -ru2 -- "$1"; exit 1 }
        base=$4
        T=$(mktemp -d "$base/lucy-setup.XXXXXXXX") || stop "Couldn't make a folder in $base"
        trap '[[ $T == "$base"/lucy-setup.* ]] && rm -rf -- "$T"' EXIT
        [[ -f $1 && ! -L $1 ]] && head -c 20000000 -- "$1" >"$T/engine.tar" || stop "The app's copy of Lucy can't be read"
        sum=$(shasum -a 256 <"$T/engine.tar") && [[ ${sum%% *} == "$2" ]] || stop "The app's copy of Lucy was changed, so nothing was installed. Build the app again"
        mkdir "$T/engine" && tar -xf "$T/engine.tar" -C "$T/engine" && chown -R 0:0 "$T/engine" && chmod -R go-w "$T/engine" || stop "The app's copy of Lucy can't be unpacked"
        "$T/engine/bin/lucy-install" >/dev/null || exit 1
        print -r -- "$2" >"$base/Lucy/engine.sha256" && chmod 644 "$base/Lucy/engine.sha256"
        # An update writes the startup files again when they're there, because a new version can change them.
        if [[ $3 == yes || -e "$base/LaunchDaemons/looks.lucy.audit.plist" ]]; then
          why=$("$base/Lucy/bin/lucy-audit" schedule on 2>&1 >/dev/null) || stop "Lucy is installed, but she can't run by herself yet: ${why#lucy-audit: }"
        fi
        exit 0
        """

    // Gives the app itself to the system, so another program of this person's can't change what's inside it.
    // It works on a copy in a folder that only root can touch: changing the owner of files that somebody else
    // can still swap would hand out admin rights. The old copy goes to the Trash.
    static let protectScript = """
        emulate -R zsh
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        umask 077
        stop() { print -ru2 -- "$1"; exit 1 }
        app=$1 base=$3
        [[ -d $app && ! -L $app ]] || stop "Lucy isn't in the Applications folder"
        T=$(mktemp -d "$base/lucy-app.XXXXXXXX") || stop "Couldn't make a folder in $base"
        trap '[[ $T == "$base"/lucy-app.* ]] && rm -rf -- "$T"' EXIT
        ditto --noqtn "$app" "$T/Lucy.app" || stop "The app couldn't be copied"
        [[ -z "$(find "$T/Lucy.app" ! -type f ! -type d)" ]] || stop "There's something in the app that doesn't belong there"
        chown -R 0:0 "$T/Lucy.app" && chmod -R u=rwX,go=rX "$T/Lucy.app" && chmod -R u-s,g-s "$T/Lucy.app" || stop "The copy couldn't be protected"
        codesign --verify --strict "$T/Lucy.app" 2>/dev/null && grep -qF -- "<string>$2</string>" "$T/Lucy.app/Contents/Info.plist" || stop "The app was changed after it was built, so it was left alone. Download it again"
        who=$(stat -f %u /dev/console) && home=$(dscl . -read "/Users/$(id -un "$who")" NFSHomeDirectory) && trash="${home#*: }/.Trash" || stop "Couldn't find your Trash"
        [[ -d $trash && ! -L $trash ]] || stop "Couldn't find your Trash"
        old="$trash/Lucy-$(date +%s).app"
        mv -n "$app" "$old" && [[ ! -e $app ]] || stop "macOS didn't let her replace the app"
        mv -n "$T/Lucy.app" "$app" || { mv -n "$old" "$app"; stop "The protected copy couldn't be put in place" }
        """

    /// Only ever for the app in the Applications folder.
    public static let home = "/Applications/Lucy.app"
    func protectCommand(app: String = Engine.home, base: String = "/Library") -> String {
        ["/bin/zsh", "-fc", Self.protectScript, "lucy-protect", app, fingerprint, base].map(AdminJob.shellWord).joined(separator: " ")
    }

    /// Whether only an administrator can change what's inside the app. Somebody with admin rights
    /// can still put a different app in its place, because every administrator can write in Applications.
    public static func isProtected(_ app: String = Engine.home) -> Bool {
        [app, app + "/Contents", app + "/Contents/MacOS", app + "/Contents/MacOS/Lucy", app + "/Contents/Info.plist", app + "/Contents/Resources/engine.tar"]
            .allSatisfy(Audit.onlyRootCanChangeThis)
    }

    func setUpCommand(schedule: Bool, base: String = "/Library") -> String {
        (["/bin/zsh", "-fc", Self.setUpScript, "lucy-setup", archive.path, fingerprint, schedule ? "yes" : "no", base]).map(AdminJob.shellWord).joined(separator: " ")
    }
}

/// Everything the app ever asks macOS to do with admin rights. There's nothing else.
public enum AdminJob: Equatable, Sendable {
    case check, scheduleOn, scheduleOff
    case setUp               // install her, and let her run by herself
    case update              // install her, and leave the schedule as it is
    case approve([String])   // what lucy-audit calls ID:FINGERPRINT:NUMBERS. Never a name
    case email(String?)      // where the monthly report goes, or nowhere
    case everyDays(Int)
    case exempt(String, String)  // a check's ID, and the reason somebody typed
    case countAgain(String)
    case verify(String)          // a code from one of her emails
    case protect                 // give the app to the system

    /// How the app tells its second copy what to do. That one reads it back with the same rules.
    public var words: [String] {
        switch self {
        case .check: ["check"]
        case .scheduleOn: ["schedule-on"]
        case .scheduleOff: ["schedule-off"]
        case .setUp: ["set-up"]
        case .update: ["update"]
        case .approve(let answers): ["approve"] + answers
        case .email(let address): ["email"] + (address.map { [$0] } ?? [])
        case .everyDays(let days): ["every-days", String(days)]
        case .exempt(let check, let reason): ["exempt", check, reason]
        case .countAgain(let check): ["count-again", check]
        case .verify(let code): ["verify", code]
        case .protect: ["protect"]
        }
    }

    public init?(words: [String]) {
        guard let first = words.first else { return nil }
        let rest = Array(words.dropFirst())
        switch (first, rest.count) {
        case ("check", 0): self = .check
        case ("schedule-on", 0): self = .scheduleOn
        case ("schedule-off", 0): self = .scheduleOff
        case ("set-up", 0): self = .setUp
        case ("update", 0): self = .update
        case ("approve", 1...): self = .approve(rest)
        case ("email", 0): self = .email(nil)
        case ("email", 1): self = .email(rest[0])
        case ("every-days", 1): guard let days = Int(rest[0]) else { return nil }; self = .everyDays(days)
        case ("exempt", 2): self = .exempt(rest[0], rest[1])
        case ("count-again", 1): self = .countAgain(rest[0])
        case ("verify", 1): self = .verify(rest[0])
        case ("protect", 0): self = .protect
        default: return nil
        }
        guard isSound else { return nil }
    }

    /// Whether the parts that differ each time look exactly as they should.
    var isSound: Bool {
        switch self {
        case .approve(let answers): !answers.isEmpty && answers.allSatisfy(Self.isAnswer)
        case .email(let address?): Self.isAddress(address)
        case .everyDays(let days): (1...31).contains(days)
        case .exempt(let check, let reason): Self.isCheck(check) && Self.isReason(reason)
        case .countAgain(let check): Self.isCheck(check)
        case .verify(let code): Self.isCode(code)
        default: true
        }
    }
    /// What notices a change to Lucy herself can't be left out. lucy-audit refuses these too.
    public static let alwaysOn: Set = ["watch_settings", "lucy_protected"]
    static func isCheck(_ text: String) -> Bool { text.count <= 100 && !alwaysOn.contains(text) && text.range(of: "^[a-z][a-z0-9_-]*\\z", options: .regularExpression) != nil }
    /// One line of ordinary text. Nothing invisible, and nothing that turns the text around it.
    public static func isReason(_ text: String) -> Bool {
        let odd: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned]
        return (1...200).contains(text.count) && text == text.trimmingCharacters(in: .whitespacesAndNewlines)
            && !text.hasPrefix("-") && !text.unicodeScalars.contains { odd.contains($0.properties.generalCategory) }
    }
    public static func isCode(_ text: String) -> Bool { text.range(of: "^[0-9a-f]{64}\\z", options: .regularExpression) != nil }
    static func isAnswer(_ text: String) -> Bool { text.range(of: "^watch_[a-z_]+:[0-9a-f]{64}:[0-9]{1,5}(,[0-9]{1,5})*\\z", options: .regularExpression) != nil }
    public static func isAddress(_ text: String) -> Bool { text.count <= 254 && text.range(of: "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\z", options: .regularExpression) != nil }

    /// Nothing from a report ends up in here except a check's ID, which has to look like one: no name, no path.
    /// Setting up and updating also protect the app, when it's in the Applications folder. If that part
    /// doesn't work she's still installed, and Settings says that the app isn't protected.
    public func command(engine: Engine?, andProtect: Bool = false) -> String? {
        guard isSound else { return nil }
        let lucy = "/Library/Lucy/bin/lucy-audit "
        switch self {
        case .check: return lucy + "run"
        case .scheduleOn: return lucy + "schedule on"
        case .scheduleOff: return lucy + "schedule off"
        case .setUp, .update:
            guard let engine else { return nil }
            return engine.setUpCommand(schedule: self == .setUp) + (andProtect ? " && { " + engine.protectCommand() + " 2>/dev/null || true; }" : "")
        case .approve(let answers): return lucy + "approve --exactly " + answers.map(Self.shellWord).joined(separator: " ")
        case .email(let address): return lucy + "set report.to" + (address.map { " " + Self.shellWord($0) } ?? "")
        case .everyDays(let days): return lucy + "set every_days \(days)"
        case .exempt(let check, let reason): return lucy + "exempt " + check + " " + Self.shellWord(reason)
        case .countAgain(let check): return lucy + "unexempt " + check
        case .verify(let code): return lucy + "verify " + code + " >&2"  // macOS only passes on what's said there
        case .protect: return engine?.protectCommand()
        }
    }

    var prompt: String {
        switch self {
        case .check: "Lucy needs an administrator to look at the protected parts of this Mac. She only looks."
        case .scheduleOn: "Lucy needs an administrator to run by herself."
        case .scheduleOff: "Lucy needs an administrator to stop running by herself."
        case .setUp: "Lucy needs an administrator to install her checks and run by herself."
        case .update: "Lucy needs an administrator to update her checks."
        case .approve: "Lucy needs an administrator to approve what you ticked."
        case .email(nil): "Lucy needs an administrator to stop emailing her reports."
        case .email(let address?): "Lucy needs an administrator to email her reports to \(address)."
        case .everyDays(let days): "Lucy needs an administrator to look every \(days == 1 ? "day" : "\(days) days")."
        case .exempt: "Lucy needs an administrator to leave a check out."
        case .countAgain: "Lucy needs an administrator to count a check again."
        case .verify: "Lucy needs an administrator to compare that code with her record."
        case .protect: "Lucy needs an administrator to protect her app from other programs."
        }
    }

    public func appleScript(engine: Engine?, andProtect: Bool = false) -> String? {
        command(engine: engine, andProtect: andProtect).map { "do shell script \(Self.scriptWord($0)) with prompt \(Self.scriptWord(prompt)) with administrator privileges" }
    }

    /// One word for the shell, whatever is in it.
    static func shellWord(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    /// One piece of text for AppleScript, whatever is in it.
    static func scriptWord(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
