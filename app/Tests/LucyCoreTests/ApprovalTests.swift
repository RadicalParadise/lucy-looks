import Foundation
import Testing
@testable import LucyCore

/// Goes the whole way with Lucy's real code: she says what's waiting, a person ticks, she approves it.
@Suite struct Approving {
    let store = fresh()
    static let script = """
        emulate -R zsh; setopt no_nomatch extended_glob typeset_silent; zmodload zsh/datetime
        LUCY_DIR=$1 STORE=$2 RUN_=2027-01-02-030405; shift 2
        for part in core settings audit report store; do source "$LUCY_DIR/lib/$part.zsh" || exit 70; done
        for part in cis more watch; do source "$LUCY_DIR/checks/$part.zsh" || exit 70; done
        die() { print -ru2 -- "$1"; exit 1 }; owned_safely() { true }; is_admin() { false }
        if [[ $1 == start ]]; then
          mkdir -p "$STORE"/{runs/$RUN_/seen,approved,pending}; S="signed:ABCDE12345:x"
          print -r -- "tool \\\"a\\\"$TAB$S${NL}zed$TAB$S" >"$STORE/runs/$RUN_/seen/watch_helpers"; : >"$STORE/runs/$RUN_/seen/watch_ssh"
          print x >"$STORE/runs/$RUN_/results.json"; folder_sha "$STORE/runs/$RUN_"; add_record run $RUN_ "$VALUE" alex
        elif [[ $1 == changes ]]; then list_changes
        else approve_changes "$@"; fi
        """
    func lucy(_ words: String...) throws -> (code: Int32, out: String, err: String) { try run(zsh, ["-fc", Self.script, "lucy", home.path, store.path] + words) }
    func waiting() throws -> Approvals? { Approvals(json: Data(try lucy("changes").out.utf8)) }

    @Test func onlyWhatWasTickedIsApproved() throws {
        #expect(try lucy("start").err == "")
        let all = try #require(try waiting())
        let helpers = try #require(all.lists.first { $0.id == "watch_helpers" }), ssh = try #require(all.lists.first { $0.id == "watch_ssh" })
        #expect(helpers.changes.map(\.name) == ["tool \"a\"", "zed"] && ssh.numbers == [0] && ssh.together == [0])
        #expect(all.answers([]).isEmpty)
        let answers = all.answers([.init(list: "watch_helpers", number: 2), .init(list: "watch_ssh", number: 0), .init(list: "watch_nothing", number: 1), .init(list: "watch_ssh", number: 9)])
        #expect(answers.count == 2 && AdminJob.approve(answers).isSound)
        let end = try run(zsh, ["-fc", Self.script, "lucy", home.path, store.path, "--exactly"] + answers)
        #expect(end.code == 0 && end.err == "")
        let left = try #require(try waiting())
        #expect(left.lists.map(\.id) == ["watch_helpers"] && left.lists[0].changes.map(\.name) == ["tool \"a\""])
        // The old answer doesn't count twice.
        #expect(try run(zsh, ["-fc", Self.script, "lucy", home.path, store.path, "--exactly"] + answers).code == 1)
    }

    @Test func oddOutputLeavesNothingToTick() {
        func list(_ id: String, _ print: String, _ number: Int) -> String {
            "{\"id\":\"\(id)\",\"title\":\"t\",\"weight\":\"minor\",\"fingerprint\":\"\(print)\",\"shown_again\":false,\"changes\":[{\"number\":\(number),\"name\":\"n\",\"kind\":\"new\",\"before\":null,\"now\":\"x\",\"alone\":true,\"apple\":false}]}"
        }
        let sum = String(repeating: "a", count: 64)
        func read(_ lists: String...) -> Approvals? { Approvals(json: Data("{\"report\":\"r\",\"lists\":[\(lists.joined(separator: ","))]}".utf8)) }
        #expect(read(list("watch_x", sum, 1))?.lists.first?.together == [])
        #expect(read(list("watch_x", sum, 2)) == nil && read(list("watch_x", "b", 1)) == nil && read(list("x'; id", sum, 1)) == nil)
        #expect(read(list("watch_x", sum, 1), list("watch_x", sum, 1)) == nil && Approvals(json: Data()) == nil)
    }
}
