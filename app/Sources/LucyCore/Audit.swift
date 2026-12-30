import Foundation

/// The installed lucy-audit: whether it's safe to run with admin rights, and what each check says to do.
public struct Audit: Sendable {
    public static let shared = URL(fileURLWithPath: "/Library/Lucy", isDirectory: true)
    public let folder: URL
    public init(folder: URL = Audit.shared) { self.folder = folder }

    public var program: URL { folder.appendingPathComponent("bin/lucy-audit") }

    public enum State: Sendable, Equatable { case ready, missing, unsafe }

    /// The app asks macOS to run her with admin rights, so first make sure that only an administrator
    /// could have changed her. lucy-audit checks the rest of her own files before she reads them.
    public var state: State {
        guard FileManager.default.fileExists(atPath: program.path) else { return .missing }
        return Self.onlyRootCanChange(program.path) ? .ready : .unsafe
    }

    /// Whether her startup file is there. That's what `lucy-audit schedule on` leaves behind.
    public static var runsByHerself: Bool { FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/looks.lucy.audit.plist") }

    static func onlyRootCanChange(_ path: String) -> Bool {
        var path = path
        while true {
            guard onlyRootCanChangeThis(path) else { return false }
            if path == "/" { return true }
            path = (path as NSString).deletingLastPathComponent
        }
    }

    /// The same for one file or folder, without the folders it's in.
    static func onlyRootCanChangeThis(_ path: String) -> Bool {
        var about = stat()
        return lstat(path, &about) == 0 && about.st_uid == 0 && about.st_mode & S_IFMT != S_IFLNK && about.st_mode & 0o022 == 0 && !letsOthersWrite(path)
    }

    /// macOS has a second kind of permission, which the ordinary ones don't show.
    private static func letsOthersWrite(_ path: String) -> Bool {
        #if canImport(Darwin)
        guard let list = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return errno != ENOENT }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        guard let text = acl_to_text(list, nil) else { return true }
        defer { acl_free(UnsafeMutableRawPointer(text)) }
        return grantsWriting(String(cString: text))
        #else
        return false
        #endif
    }

    static func grantsWriting(_ list: String) -> Bool {
        list.split(separator: "\n").contains { line in
            line.contains(":allow") && ["write", "append", "add_", "delete", "chown"].contains { line.contains($0) }
        }
    }

    // Reads the same files lucy-audit does, so the steps always match the version that's installed.
    private static let fixesScript = """
        emulate -R zsh; setopt no_nomatch extended_glob typeset_silent
        source "$1/lib/core.zsh" && source "$1/lib/settings.zsh" || exit 1
        for part in cis more watch; do source "$1/checks/$part.zsh" || exit 1; done
        for id in $CHECK_IDS; do print -rN -- "$id" "$CHECK_FIX[$id]"; done
        """

    /// What to do about each check, by its ID. Empty when she isn't there or can't be trusted.
    public func fixes(zsh: String = "/bin/zsh") -> [String: String] {
        guard state == .ready else { return [:] }
        return Self.fixes(in: folder, zsh: zsh)
    }

    static func fixes(in folder: URL, zsh: String) -> [String: String] {
        output(of: zsh, ["-fc", fixesScript, "lucy", folder.path]).map { pairs(String(decoding: $0, as: UTF8.self)) } ?? [:]
    }

    /// What a program prints, or nil when it fails.
    static func output(of program: String, _ words: [String]) -> Data? {
        let task = Process(), out = Pipe()
        task.executableURL = URL(fileURLWithPath: program)
        task.arguments = words
        task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "en_US.UTF-8"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? data : nil
    }

    static func pairs(_ text: String) -> [String: String] {
        var parts = text.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        guard parts.popLast() == "" else { return [:] }
        guard parts.count % 2 == 0 else { return [:] }
        return Dictionary(stride(from: 0, to: parts.count, by: 2).map { (parts[$0], parts[$0 + 1]) }, uniquingKeysWith: { first, _ in first })
    }
}

extension Audit {
    /// Only for the screenshots, which are drawn from the repository instead of the installed copy.
    public static func stepsForPictures(in folder: URL) -> [String: String] { fixes(in: folder, zsh: "/bin/zsh") }
}
