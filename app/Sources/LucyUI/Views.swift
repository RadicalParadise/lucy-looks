import AppKit
import LucyCore
import SwiftUI

public struct MainView: View {
    @ObservedObject var model: Model
    public init(model: Model) { self.model = model }

    public var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
            Group {
                switch model.page {
                case .overview: Overview(model: model)
                case .everything: Everything(model: model)
                case .past: Past(model: model)
                case .settings: SettingsPage(model: model)
                }
            }
            .modifier(Arrive())
            .id(model.page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Look.paper)
        }
        .foregroundStyle(Look.ink)
        .buttonStyle(Flat())
        .frame(minWidth: 820, minHeight: 560)
        .sheet(item: $model.shown, onDismiss: { if model.approveNext { model.approveNext = false; model.approving = true } }) {
            CheckDetails(model: model, shown: $0).frame(width: 560, height: 480)
        }
        .sheet(isPresented: $model.approving) { Approving(model: model).frame(width: 640, height: 560) }
    }
}

struct Sidebar: View {
    @ObservedObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var mark

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Art.image("wordmark").resizable().scaledToFit().frame(width: 128).padding(.bottom, 18).padding(.leading, 6)
                .accessibilityLabel("Lucy Looks")
            ForEach(Array(Page.allCases.enumerated()), id: \.element) { number, page in
                Button { model.page = page; model.opened = nil } label: {
                    Text(page.rawValue)
                        .fontWeight(model.page == page ? .semibold : .regular)
                        .foregroundStyle(model.page == page ? Look.onTeal : Look.softOnTeal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7).padding(.horizontal, 10)
                        .background(alignment: .leading) { if model.page == page { Look.greenOnTeal.frame(width: 3).matchedGeometryEffect(id: "mark", in: mark) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: .command)
                .accessibilityAddTraits(model.page == page ? .isSelected : [])
            }
            .animation(still ? nil : Ease.quick, value: model.page)
            Spacer()
            // Before she's set up, the button is beside the words that explain it.
            if !(model.showsSetUp && model.page == .overview) { MainButton(model: model) }
        }
        .padding(16)
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .background(Look.teal)
    }
}

/// The one green button: sets her up when she isn't there yet, and checks this Mac when she is.
struct MainButton: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).colorScheme(.dark)
                    Text(doing).foregroundStyle(Look.onTeal)
                }
                if model.job == .check || model.waitingForFirst { small("This can take a few minutes.") }
            } else {
                let ready = model.needsSetUp ? model.canSetUp : model.canCheck
                Button { model.needsSetUp ? model.start(.setUp) : model.check() } label: {
                    Text(model.needsSetUp ? "Set up Lucy" : "Check now").fontWeight(.semibold).foregroundStyle(ready ? Look.teal : Look.softOnTeal)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(ready ? Look.greenOnTeal : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .overlay { RoundedRectangle(cornerRadius: 5).stroke(ready ? .clear : Look.softOnTeal) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .disabled(!ready)
                .keyboardShortcut("r", modifiers: .command)
                small(ready ? "macOS will ask for your password." : "She can't be set up from here.")
            }
        }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Look.softOnTeal).fixedSize(horizontal: false, vertical: true)
    }
    private var doing: String {
        switch model.job {
        case .setUp: "Setting up…"
        case .update: "Updating…"
        case .scheduleOn, .scheduleOff, .email, .everyDays, .exempt, .countAgain: "Changing…"
        case .verify: "Comparing…"
        case .protect: "Protecting…"
        case .approve: "Approving…"
        case .check, nil: "Looking…"
        }
    }
}

// MARK: - Overview

struct Overview: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            // Outside the scrolling part, so the score stays in sight and a visible scroll bar doesn't cut into it.
            if let report = model.newest { Headline(report: report, comparison: model.comparison, left: Set(model.contents.exempt.keys)) } else if model.showsSetUp { Welcome(model: model) }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let report = model.newest {
                        Notices(model: model)
                        Fixes(model: model, report: report)
                        ForYou(model: model, checks: report.checks(.waiting))
                        Unchecked(model: model, checks: report.checks(.unknown).filter { !model.isExempt($0) })
                        Exempted(model: model)
                        if let comparison = model.comparison { Changes(comparison: comparison) }
                    } else if model.showsSetUp {
                        Notices(model: model)
                    } else if model.loaded {
                        Nothing(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(28)
            }
        }
    }
}

struct Headline: View {
    let report: Report
    let comparison: Comparison?
    var left = Set<String>()

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Score(score: report.score)
                    Text("out of 100").foregroundStyle(Look.softOnTeal)
                }
                .accessibilityElement(children: .combine)
                Text(report.verdictWords).font(.title2.weight(.semibold))
                    .foregroundStyle(report.verdict == .red ? Look.redOnTeal : report.verdict == .green ? Look.greenOnTeal : Look.onTeal)
                if let amounts = report.amounts(.fail, without: left) { Text("To fix: \(amounts)").fontWeight(.medium) }
                Text(line).foregroundStyle(Look.softOnTeal).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 24)
            Spacer(minLength: 12)
            Art.image("figure").resizable().scaledToFit().frame(height: 190).padding(.top, 14).accessibilityHidden(true)
        }
        .foregroundStyle(Look.onTeal)
        .padding(.leading, 28).padding(.trailing, 20)
        .background { Look.teal.overlay { Dots() } }
    }

    private var line: String {
        var text = "Checked \(report.started.formatted(date: .long, time: .shortened))"
        if let change = comparison?.scoreChange, change != 0 {
            text += ", \(abs(change)) \(abs(change) == 1 ? "point" : "points") \(change > 0 ? "up" : "down") from the time before"
        }
        return text + "."
    }
}

/// What she'd do, and the button that does it.
struct Welcome: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(model.audit == .unsafe ? "Lucy needs setting up again" : "Set up Lucy on this Mac").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(Look.softOnTeal).fixedSize(horizontal: false, vertical: true)
                MainButton(model: model).frame(width: 220, alignment: .leading).padding(.top, 6)
            }
            .frame(maxWidth: 440, alignment: .leading)
            .padding(.vertical, 28)
            Spacer(minLength: 12)
            Art.image("figure").resizable().scaledToFit().frame(height: 220).padding(.top, 14).accessibilityHidden(true)
        }
        .foregroundStyle(Look.onTeal)
        .padding(.leading, 28).padding(.trailing, 20)
        .background { Look.teal.overlay { Dots() } }
    }

    private var text: String {
        if model.engine == nil { return "This copy of the app doesn't have her checks inside it. Build it with make-app.zsh." }
        if model.fromDiskImage { return "Quit Lucy, drag her into the Applications folder, and open her from there. Then she can set herself up." }
        if model.audit == .unsafe { return "Other programs could have changed her checks, so the app won't run them with admin rights. Setting her up again puts in a fresh copy. The old one goes to the Trash, and your reports stay." }
        return "This puts her checks in /Library/Lucy, where only an administrator can change them. She then looks at this Mac straight away, and every \(model.contents.everyDays) days after that. She only looks. You decide what to change."
    }
}

struct Notices: View {
    @ObservedObject var model: Model

    var body: some View {
        Said(model: model)
        MayNotify(model: model)
        if model.needsSetUp, !model.showsSetUp { Notice(title: model.audit == .missing ? "Lucy isn't installed any more" : "Other programs could have changed Lucy", text: "These are her old results, and the app won't run her like this. Choose Set up Lucy to put in a fresh copy. Your reports stay.") }
        if let stopped = model.contents.stopped { Notice(title: "Her last scheduled check-up didn't finish", text: stopped) }
        if let days = model.contents.daysLate(at: Date()) {
            Notice(title: "This is \(days) days old", text: "She should look every \(model.contents.everyDays) days, so the score may not be true any more. Choose Check now.")
        }
        if !model.contents.unreadable.isEmpty {
            Notice(title: "\(model.contents.unreadable.count) of her older reports can't be read", text: "To see whether somebody changed them, run this in Terminal:", command: "sudo /Library/Lucy/bin/lucy-audit verify")
        }
    }
}

/// Her notifications need a yes from the person, so she says why before macOS asks.
struct MayNotify: View {
    @ObservedObject var model: Model
    @AppStorage("notificationsLater") private var later = false

    var body: some View {
        if model.audit == .ready, model.runsByHerself, let state = model.notifies, state != .yes, !later {
            VStack(alignment: .leading, spacing: 4) {
                Text("May Lucy notify you?").fontWeight(.semibold)
                Text(state == .no
                    ? "macOS has her notifications switched off. To see when a check-up is done, choose Lucy in Notification settings and allow them."
                    : "She tells you when a check-up is done, or when one didn't finish. macOS asks you to confirm it at the top right of your screen. Choose Allow there.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if state == .no { Button("Open Notification settings") { model.openNotificationSettings() } }
                    else { Button("Let her notify me") { model.askToNotify() } }
                    Button("Not now") { later = true }
                }
                .padding(.top, 6)
            }
            .padding(.leading, 14).padding(.vertical, 2)
            .overlay(alignment: .leading) { Look.green.frame(width: 3) }
        }
    }
}

/// How the last thing somebody asked for went.
struct Said: View {
    @ObservedObject var model: Model

    var body: some View {
        if let problem = model.problem { Notice(title: problem.title, text: problem.text) }
        if let note = model.note {
            Text(note).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.leading, 14).padding(.vertical, 2)
                .overlay(alignment: .leading) { Look.green.frame(width: 3) }
        }
    }
}

struct Notice: View {
    let title: String, text: String
    var command: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold).foregroundStyle(Look.red)
            Text(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let command { Command(text: command) }
        }
        .padding(.leading, 14).padding(.vertical, 2)
        .overlay(alignment: .leading) { Look.red.frame(width: 3) }
    }
}

/// Something to paste in Terminal.
struct Command: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
                Task { try? await Task.sleep(for: .seconds(2)); copied = false }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 6).padding(.horizontal, 10)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 4))
        .overlay { RoundedRectangle(cornerRadius: 4).stroke(Look.line) }
        .padding(.top, 4)
    }
}

struct Part<Content: View>: View {
    let title: String
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let hint { Text(hint).font(.callout).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 0) { content }.padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Fixes: View {
    @ObservedObject var model: Model
    let report: Report

    var body: some View {
        let groups = report.groups(.fail, without: Set(model.contents.exempt.keys))
        if groups.isEmpty {
            Part(title: "Nothing to fix", hint: model.contents.exempt.isEmpty ? "Everything she could check is as it should be." : "Everything she counts is as it should be.") { EmptyView() }
        } else {
            Part(title: "Fix first", hint: "Each of these should be true, but isn't yet. Click one to see the steps.") {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(groups, id: \.weight) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            SeverityHeading(weight: group.weight, count: group.checks.count).padding(.bottom, 2)
                            ForEach(Array(group.checks.enumerated()), id: \.element.id) { number, check in
                                if number > 0 { Look.line.frame(height: 1) }
                                CheckRow(model: model, check: check) { EmptyView() }
                            }
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
    }
}

/// The checks somebody left out, so nobody forgets about them.
struct Exempted: View {
    @ObservedObject var model: Model

    var body: some View {
        let count = model.contents.exempt.count
        if count > 0 {
            Part(title: "Exempt", hint: "\(count) \(count == 1 ? "check doesn't" : "checks don't") count, because you left \(count == 1 ? "it" : "them") out.") {
                Button(count == 1 ? "See it in Settings" : "See them in Settings") { model.page = .settings }
            }
        }
    }
}

struct ForYou: View {
    @ObservedObject var model: Model
    let checks: [Check]

    var body: some View {
        if let approvals = model.approvals {
            if !approvals.lists.isEmpty {
                Part(title: "Only you can say", hint: "She found these, and needs a person to say whether they belong.") {
                    Button("Look at them…") { model.approving = true }.disabled(model.busy).padding(.bottom, 6)
                    Rows(model: model, checks: checks)
                }
            } else if !checks.isEmpty {
                Part(title: "Only you can say", hint: "You've approved these since her last report. Choose Check now to count them.") { Rows(model: model, checks: checks) }
            }
        } else if !checks.isEmpty {
            // An older lucy-audit can only ask in Terminal.
            Part(title: "Only you can say", hint: "She found these, and needs a person to say whether they belong. Paste this in Terminal, and she'll show you each one. If you don't recognise something, don't approve it.") {
                Command(text: "sudo /Library/Lucy/bin/lucy-audit approve").padding(.bottom, 6)
                Rows(model: model, checks: checks)
            }
        }
    }
}

/// Every change with a tick box of its own. Nothing is ticked beforehand.
public struct Approving: View {
    @ObservedObject var model: Model
    public init(model: Model) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Do these belong on this Mac?").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text("Tick only what you recognise. She keeps asking about the rest.").foregroundStyle(Look.soft)
            }
            .padding(24)
            Look.line.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let problem = model.problem { Notice(title: problem.title, text: problem.text) }
                    if let lists = model.approvals?.lists, !lists.isEmpty {
                        ForEach(lists) { list in
                            Part(title: list.title, hint: list.shown_again ? "She records more about these now, so she shows all of them again." : nil) { rows(list) }
                        }
                    } else { Text("There's nothing left to approve.").foregroundStyle(Look.soft) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Look.line.frame(height: 1)
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text("macOS will ask for your password.").font(.callout).foregroundStyle(Look.soft)
                Spacer()
                Button("Close") { model.approving = false }.keyboardShortcut(.cancelAction)
                Button("Approve \(model.ticks.count) ticked") {
                    if let answers = model.approvals?.answers(model.ticks), !answers.isEmpty { model.start(.approve(answers)) }
                }
                .buttonStyle(Flat(strong: true))
                .disabled(model.ticks.isEmpty || model.busy)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .foregroundStyle(Look.ink)
        .buttonStyle(Flat())
        .background(Look.paper)
    }

    @ViewBuilder private func rows(_ list: Approvals.List) -> some View {
        if list.changes.isEmpty {
            box(list, 0) { Text("There's nothing here, and that's right") }
        } else {
            if list.together.count > 2 {
                Button("Tick these \(list.together.count)") { model.ticks.formUnion(list.together.map { .init(list: list.id, number: $0) }) }.controlSize(.small).padding(.bottom, 4)
            }
            ForEach(list.changes.filter { !$0.alone }, id: \.number) { row(list, $0) }
            ForEach(list.changes.filter(\.alone), id: \.number) { row(list, $0) }
        }
    }

    private func row(_ list: Approvals.List, _ change: Approvals.Change) -> some View {
        box(list, change.number) {
            VStack(alignment: .leading, spacing: 2) {
                if change.alone { Text("Look at this one by itself. Lucy can't tell who made it, or it runs a script.").font(.callout).foregroundStyle(Look.red) }
                Text("\(word(change)): \(change.name)").fontWeight(.medium)
                if let before = change.before { Text("Before: \(before)").font(.callout).foregroundStyle(Look.soft) }
                if let now = change.now { Text("Now: \(now)").font(.callout).foregroundStyle(Look.soft) }
                if change.apple { Text("Only uses Apple's own programs").font(.callout).foregroundStyle(Look.soft) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
    private func word(_ change: Approvals.Change) -> String {
        switch change.kind {
        case .new: "New"
        case .gone: "Gone"
        case .changed: "Changed"
        }
    }

    private func box<Words: View>(_ list: Approvals.List, _ number: Int, @ViewBuilder _ words: () -> Words) -> some View {
        let tick = Approvals.Tick(list: list.id, number: number)
        return Toggle(isOn: Binding(get: { model.ticks.contains(tick) }, set: { on in if on { model.ticks.insert(tick) } else { model.ticks.remove(tick) } }), label: words)
            .toggleStyle(TickBox()).disabled(model.busy).padding(.vertical, 6)
    }
}

/// The ordinary tick box nearly disappears on her background, so this one has a clear edge.
struct TickBox: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 3).fill(configuration.isOn ? Look.green : Look.card)
                    .overlay { RoundedRectangle(cornerRadius: 3).stroke(configuration.isOn ? Look.green : Look.soft, lineWidth: 1.5) }
                    .overlay { if configuration.isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Look.paper) } }
                    .frame(width: 16, height: 16).opacity(enabled ? 1 : 0.5)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "ticked" : "not ticked")
    }
}

struct Unchecked: View {
    @ObservedObject var model: Model
    let checks: [Check]

    var body: some View {
        if !checks.isEmpty {
            Part(title: "Couldn't check", hint: "She doesn't know about these, so they count against the score.") { Rows(model: model, checks: checks) }
        }
    }
}

struct Changes: View {
    let comparison: Comparison

    var body: some View {
        let day = comparison.older.started.formatted(date: .long, time: .omitted)
        if comparison.changes.isEmpty {
            Part(title: "Since \(day)", hint: "Nothing changed.") { EmptyView() }
        } else {
            Part(title: "Since \(day)") {
                ForEach(Array(comparison.changes.enumerated()), id: \.element.id) { number, change in
                    if number > 0 { Look.line.frame(height: 1) }
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(word(change)).fontWeight(.semibold)
                            .foregroundStyle(change.direction == .better ? Look.green : change.check.outcome == .fail ? Look.red : Look.ink)
                            .frame(width: 104, alignment: .leading)
                        Text(change.check.title)
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private func word(_ change: Change) -> String {
        if change.direction == .better { return change.before == .fail ? "Fixed" : "Now fine" }
        return change.check.outcome == .fail ? "Went wrong" : change.check.outcome.word
    }
}

/// Rows with how each one ended. Clicking one opens the details.
struct Rows: View {
    @ObservedObject var model: Model
    let checks: [Check]
    var isNewest = true

    var body: some View {
        ForEach(Array(checks.enumerated()), id: \.element.id) { number, check in
            if number > 0 { Look.line.frame(height: 1) }
            CheckRow(model: model, check: check, isNewest: isNewest, showsSeverity: true) {
                let left = isNewest && model.isExempt(check)
                Text(left ? "Exempt" : check.word).fontWeight(.semibold).foregroundStyle(left ? Look.soft : Look.color(check.outcome)).frame(width: 104, alignment: .leading)
            }
        }
    }
}

/// There's no score to show, so say why instead of showing an old or empty one.
struct Nothing: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.title.weight(.bold))
            Text(text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 480, alignment: .leading)
            if let bad = model.contents.unreadable.first, model.contents.newestIsUnreadable {
                Text("\(bad.reason).").foregroundStyle(Look.soft)
                Command(text: "sudo /Library/Lucy/bin/lucy-audit verify")
            }
            Said(model: model)
            if model.problem == nil, let stopped = model.contents.stopped { Notice(title: "Her last scheduled check-up didn't finish", text: stopped) }
        }
        .padding(.top, 12)
    }

    private var title: String {
        if model.contents.newestIsUnreadable { return "Her newest report can't be read" }
        if model.contents.access == .notAllowed { return "Only an administrator can see her reports" }
        return model.waitingForFirst ? "She's looking at this Mac for the first time" : "She hasn't looked at this Mac yet"
    }
    private var text: String {
        if model.contents.newestIsUnreadable { return "An older score wouldn't be true today, so the app doesn't show one. This checks whether somebody changed her reports. After that, choose Check now for a new one." }
        if model.contents.access == .notAllowed { return "They list this Mac's weak spots. Sign in with an administrator's account to read them." }
        return model.waitingForFirst ? "Her score shows up here when she's done. That can take a few minutes." : "Choose Check now. macOS asks for your password, and it takes a few minutes."
    }
}

// MARK: - Every check

struct Everything: View {
    @ObservedObject var model: Model

    var body: some View {
        if let report = model.newest { CheckList(model: model, report: report, isNewest: true) }
        else { Text("There's no report to show.").foregroundStyle(Look.soft).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
}

/// Every check in one report, with ways to narrow it down.
struct CheckList: View {
    @ObservedObject var model: Model
    let report: Report
    let isNewest: Bool
    @State private var words = ""
    @State private var only: Outcome?
    @State private var weight: Weight?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Typing(hint: "Find a check", text: $words).frame(maxWidth: 220)
                Picker("Result", selection: $only) {
                    Text("Any").tag(Outcome?.none)
                    ForEach(Outcome.allCases, id: \.self) { outcome in Text("\(outcome.word) (\(report.count(outcome)))").tag(Outcome?.some(outcome)) }
                }
                .fixedSize()
                Picker("Severity", selection: $weight) {
                    Text("Any").tag(Weight?.none)
                    ForEach(Weight.allCases, id: \.self) { Text($0.word).tag(Weight?.some($0)) }
                }
                .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.vertical, 16)
            Look.line.frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if isNewest { Said(model: model) }
                    let found = report.checks.filter(matches)
                    if found.isEmpty { Text("No check matches that.").foregroundStyle(Look.soft) }
                    ForEach(report.areas.filter { area in found.contains { $0.area == area } }, id: \.self) { area in
                        Part(title: area) { Rows(model: model, checks: found.filter { $0.area == area }, isNewest: isNewest) }
                    }
                }
                .padding(28)
            }
        }
    }

    private func matches(_ check: Check) -> Bool {
        if let only, check.outcome != only { return false }
        if let weight, check.weight != weight { return false }
        return words.isEmpty || [check.title, check.detail, check.area, check.id].contains { $0.localizedCaseInsensitiveContains(words) }
    }
}

// MARK: - Past reports

struct Past: View {
    @ObservedObject var model: Model

    var body: some View {
        if let report = model.opened { PastReport(model: model, report: report).modifier(Arrive()) } else { list }
    }

    private var list: some View {
        ScrollView {
            Part(title: "Past reports", hint: model.contents.reports.isEmpty ? "There are none yet." : "Click one to see every check in it. They list weak spots, so keep them to yourself.") {
                ForEach(model.contents.unreadable) { bad in
                    HStack(spacing: 14) {
                        Text("–").frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bad.id.prefix(10)).fontWeight(.semibold)
                            Text("Can't be read. \(bad.reason).").font(.callout).foregroundStyle(Look.red)
                        }
                    }
                    .padding(.vertical, 10)
                    Look.line.frame(height: 1)
                }
                ForEach(Array(model.contents.reports.enumerated()), id: \.element.id) { number, report in
                    if number > 0 { Look.line.frame(height: 1) }
                    PastRow(report: report) { model.opened = report }
                }
            }
            .padding(28)
        }
    }
}

private struct PastRow: View {
    let report: Report
    let open: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Text("\(report.score)").font(.title2.weight(.bold)).monospacedDigit().frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.started.formatted(date: .long, time: .shortened)).fontWeight(.semibold)
                    Text("\(report.verdictWords). \(report.amounts(.fail).map { "To fix: \($0)" } ?? "Nothing to fix").")
                        .font(.callout).foregroundStyle(report.verdict == .red ? Look.red : Look.soft)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(over ? Look.green : Look.soft).offset(x: over ? 2 : 0)
            }
            .padding(.vertical, 10).padding(.horizontal, 10)
            .background(over ? Look.card : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .padding(.horizontal, -10)
        .onHover { inside in withAnimation(Ease.press) { over = inside } }
        .accessibilityLabel("The report from \(report.started.formatted(date: .long, time: .omitted)), \(report.score) out of 100")
    }
}

struct PastReport: View {
    @ObservedObject var model: Model
    let report: Report

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                Button { model.opened = nil } label: { Label("All reports", systemImage: "chevron.left") }.keyboardShortcut("[", modifiers: .command)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.started.formatted(date: .long, time: .shortened)).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text("\(report.score) out of 100. \(report.verdictWords).").foregroundStyle(report.verdict == .red ? Look.red : Look.soft)
                }
                Spacer()
                Button("Open in browser") { model.open(report) }
            }
            .padding(.horizontal, 28).padding(.top, 20)
            CheckList(model: model, report: report, isNewest: report.id == model.newest?.id)
        }
    }
}

// MARK: - Settings

struct SettingsPage: View {
    @ObservedObject var model: Model
    @State private var address = ""
    @State private var code = ""
    @AppStorage(Glasses.setting) private var glasses = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Said(model: model)
                if model.audit == .ready {
                    Part(title: "Running by herself", hint: schedule) {
                        Button(model.runsByHerself ? "Turn off" : "Turn on") { model.start(model.runsByHerself ? .scheduleOff : .scheduleOn) }.disabled(model.busy)
                        if model.approvals != nil {
                            Picker("Look every", selection: Binding(get: { model.contents.everyDays }, set: { model.start(.everyDays($0)) })) {
                                ForEach(Array(Set([1, 7, 14, 30, model.contents.everyDays])).sorted(), id: \.self) { Text($0 == 1 ? "day" : "\($0) days").tag($0) }
                            }
                            .fixedSize().disabled(model.busy).padding(.top, 8)
                        }
                    }
                    Part(title: "Notifications", hint: notifications) {
                        Toggle("Open Lucy when I log in, only in the menu bar", isOn: Binding(get: { model.atLogin }, set: { model.setAtLogin($0) }))
                            .toggleStyle(TickBox()).disabled(!Model.isAtHome)
                        if !Model.isAtHome { Text("This works once Lucy is in the Applications folder.").font(.callout).foregroundStyle(Look.soft).padding(.leading, 26).padding(.top, 2) }
                        if model.notifies == .no {
                            Button("Open Notification settings") { model.openNotificationSettings() }.padding(.top, 8)
                        } else if model.notifies == .unknown {
                            Button("Let her notify me") { model.askToNotify() }.padding(.top, 8)
                        }
                    }
                    exempt
                    if model.approvals != nil { email }
                    Part(title: "Glasses on the desktop") {
                        Toggle("Show her glasses looking around when you choose Check now", isOn: $glasses).toggleStyle(TickBox())
                        Text("Only a drawing. She can't see your screen, and clicks go straight through.").font(.callout).foregroundStyle(Look.soft).padding(.leading, 26).padding(.top, 2)
                    }
                    if model.engine != nil {
                        Part(title: "Her checks", hint: checks) {
                            if model.canUpdate { Button("Use the ones in this app") { model.start(.update) }.disabled(model.busy) }
                        }
                        Part(title: "The app itself", hint: app) {
                            if !model.isProtected { Button("Protect it") { model.start(.protect) }.disabled(model.busy) }
                        }
                    }
                } else {
                    Part(title: "Not set up yet", hint: "Choose Set up Lucy first. Her settings show up here after that.") { EmptyView() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(28)
        }
    }

    private var exempt: some View {
        let left = model.contents.exempt.sorted { title($0.key) < title($1.key) }
        return Part(title: "Exempt checks", hint: left.isEmpty ? "None. To leave one out, click it and choose Exempt." : "These don't count towards the score.") {
            ForEach(left, id: \.key) { id, reason in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(id)).fontWeight(.medium)
                        Text("Your reason: \(reason)").font(.callout).foregroundStyle(Look.soft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Count it again") { model.start(.countAgain(id)) }.disabled(model.busy || !model.upToDate)
                }
                .padding(.vertical, 9)
                if id != left.last?.key { Look.line.frame(height: 1) }
            }
        }
    }
    private func title(_ id: String) -> String { model.newest?.checks.first { $0.id == id }?.title ?? id }

    @ViewBuilder private var email: some View {
        if let to = model.contents.emailTo {
            Part(title: "Monthly email", hint: "On. She sends her newest report to \(to) once a month, from this Mac and your own account in the Mail app.") {
                Button("Turn off") { model.start(.email(nil)) }.disabled(model.busy)
            }
        } else {
            Part(title: "Monthly email", hint: "Off. When you turn it on, she sends her newest report once a month, from this Mac and your own account in the Mail app. If there's a report from this month, the first email goes out within the hour. The report lists this Mac's weak spots, and she needs to be running by herself.") {
                HStack {
                    Typing(hint: "Email address", text: $address).frame(width: 260)
                    Button("Turn on") { model.start(.email(address)) }.disabled(model.busy || !AdminJob.isAddress(address))
                }
            }
        }
        Part(title: "Is this email really hers?", hint: "Anyone can send an email with her name on it. Hers has a code of 64 characters at the end. Paste it here to compare it with her record. She never asks you to click a link, pay or log in.") {
            HStack {
                Typing(hint: "Code from the email", text: $code).frame(width: 260)
                Button("Compare") { model.start(.verify(tidyCode)) }.disabled(model.busy || !AdminJob.isCode(tidyCode))
            }
        }
    }

    private var tidyCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private var notifications: String {
        switch model.notifies {
        case .yes: "On. While Lucy is open, even if she's only in the menu bar, you hear about a new report within seconds."
        case .no: "macOS doesn't let this app notify you. Until you allow it, her helper does it, without her icon."
        case .unknown, nil: "Not allowed yet. Until then, her helper does it, without her icon."
        }
    }
    private var app: String {
        if !Model.isAtHome { return "Move Lucy to the Applications folder first. Then she can be protected from other programs." }
        return model.isProtected
            ? "Protected. Only an administrator can change what's inside it. A program with admin rights could still put a different app in its place."
            : "It belongs to your account, so any program you run could change it. Protecting it gives it to the system, and the old copy goes to the Trash."
    }
    private var schedule: String {
        model.runsByHerself
            ? "On. She looks every \(model.contents.everyDays) days and shows a notification, even when this app is closed. If your Mac was off, she catches up."
            : "Off. She only looks when you choose Check now."
    }
    private var checks: String {
        model.canUpdate
            ? "The installed checks aren't the same as the ones in this app. Replacing them keeps your reports, approvals and settings, and the old ones go to the Trash."
            : "Installed, and the same as the ones in this app."
    }
}
