import AppKit
import LucyCore
import SwiftUI

// MARK: - Movement

/// Everything that moves in the app starts fast and settles softly, and nothing takes longer than it has to.
enum Ease {
    static let press = Animation.easeOut(duration: 0.12)
    static let quick = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.22)
    static let count = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.9)
}

/// Gives a little when it's pressed.
struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Ease.press, value: configuration.isPressed)
    }
}

/// Every ordinary button: flat, with a clear edge, and still readable when it's switched off.
struct Flat: ButtonStyle {
    var strong = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let filled = strong && enabled
        configuration.label
            .font(controlSize == .small ? .callout : .body)
            .foregroundStyle(filled ? Look.paper : enabled ? Look.ink : Look.soft)
            .padding(.horizontal, controlSize == .small ? 8 : 12).padding(.vertical, controlSize == .small ? 2 : 4)
            .background(filled ? Look.green : enabled ? Look.card : .clear, in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(filled ? Look.green : enabled && over ? Look.green : Look.line) }
            .scaleEffect(configuration.isPressed && !still ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Ease.press, value: configuration.isPressed)
            .contentShape(Rectangle())
            .onHover { inside in withAnimation(Ease.press) { over = inside } }
    }
}

/// A place to type, in her own colours. macOS's own one turns brown on the dark page, and with a style like
/// this it draws the example as dark as real words. So the example is drawn on top, and goes when somebody types.
struct Typing: View {
    let hint: String
    @Binding var text: String
    @FocusState private var typing: Bool

    var body: some View {
        TextField(hint, text: $text, prompt: Text(verbatim: "")).textFieldStyle(.plain).focused($typing)
            .overlay(alignment: .leading) {
                if text.isEmpty { Text(hint).foregroundStyle(Look.soft.opacity(0.9)).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Look.card, in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(typing ? Look.green : Look.soft.opacity(0.6)) }
    }
}

/// A new page slides up a few points while it appears.
struct Arrive: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var here = false
    func body(content: Content) -> some View {
        content.opacity(here ? 1 : 0).offset(y: here || still ? 0 : 8)
            .onAppear { withAnimation(Ease.quick) { here = true } }
    }
}

/// The score counts up to its place, once.
struct Score: View {
    let score: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var now = 0

    var body: some View {
        Color.clear.frame(width: 0, height: 0).modifier(Digits(value: Double(now)))
            .onAppear { show() }
            .onChange(of: score) { show() }
            .accessibilityLabel("\(score)")
    }
    private func show() { withAnimation(still ? nil : Ease.count) { now = score } }

    private struct Digits: ViewModifier, Animatable {
        var value: Double
        nonisolated var animatableData: Double { get { value } set { value = newValue } }
        func body(content: Content) -> some View {
            Text("\(Int(value.rounded()))").font(.system(size: 68, weight: .heavy)).monospacedDigit()
        }
    }
}

/// Printed dots, like the shading in a comic. They grow towards the bottom right, behind her.
struct Dots: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 11
            for row in 0...Int(size.height / step * 1.2) {
                for column in 0...Int(size.width / step) {
                    let x = CGFloat(column) * step + (row % 2 == 0 ? 0 : step / 2), y = CGFloat(row) * step * 0.87
                    let strength = (x / size.width - 0.42) * 1.1 + (y / size.height - 0.5) * 0.45
                    let r = min(4.6, max(0, strength * 6.5))
                    if r > 0.5 { context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Look.deepTeal)) }
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Severity

/// Three bars, filled from the left. The word says the same, so nobody depends on the colour.
struct Bars: View {
    let weight: Weight
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { bar in
                Rectangle().fill(bar <= weight.bars ? Look.color(weight) : Look.line).frame(width: 4, height: CGFloat(3 + bar * 4))
            }
        }
        .frame(height: 15, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

struct Severity: View {
    let weight: Weight
    var body: some View {
        HStack(spacing: 7) {
            Bars(weight: weight)
            Text(weight.word).font(.callout.weight(weight == .minor ? .regular : .semibold)).foregroundStyle(Look.color(weight))
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The start of a group: how bad it is, how many there are, and what that means.
struct SeverityHeading: View {
    let weight: Weight
    let count: Int
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 7) {
                Text(weight.word).fontWeight(.bold)
                Text("\(count)").monospacedDigit()
            }
            .foregroundStyle(weight == .minor ? Look.ink : Look.paper)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(weight == .minor ? .clear : Look.color(weight), in: RoundedRectangle(cornerRadius: 3))
            .overlay { if weight == .minor { RoundedRectangle(cornerRadius: 3).stroke(Look.soft) } }
            Bars(weight: weight)
            Text(weight.meaning).font(.callout).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Checks

/// One check that opens in a pop-up when it's clicked.
struct CheckRow<Lead: View>: View {
    @ObservedObject var model: Model
    let check: Check
    var isNewest = true
    var showsSeverity = false
    @ViewBuilder let lead: Lead
    @State private var over = false
    private var detail: String { isNewest ? model.contents.exempt[check.id].map { "Your reason: \($0)" } ?? check.detail : check.detail }

    var body: some View {
        Button { model.shown = Shown(check: check, isNewest: isNewest) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                lead
                VStack(alignment: .leading, spacing: 2) {
                    Text(check.title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(Look.soft).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if showsSeverity { Severity(weight: check.weight).frame(width: 96, alignment: .leading) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(over ? Look.green : Look.soft).offset(x: over ? 2 : 0)
            }
            .padding(.vertical, 10).padding(.horizontal, 10)
            .background(over ? Look.card : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .padding(.horizontal, -10)
        .onHover { inside in withAnimation(Ease.press) { over = inside } }
        .accessibilityHint("Shows the details")
    }
}

/// The pop-up: what she saw, what to do about it one step at a time, and leaving it out.
public struct CheckDetails: View {
    @ObservedObject var model: Model
    let shown: Shown
    @State private var exempting: Bool
    @State private var reason = ""

    init(model: Model, shown: Shown, exempting: Bool = false) {
        self.model = model
        self.shown = shown
        _exempting = State(initialValue: exempting)
    }

    /// For LucyShots: the first check that needs fixing.
    public static func still(_ model: Model, exempting: Bool) -> CheckDetails? {
        model.newest?.checks(.fail).first { model.canExempt($0) }.map { CheckDetails(model: model, shown: Shown(check: $0, isNewest: true), exempting: exempting) }
    }

    private var check: Check { shown.check }
    private var steps: [Step] { check.outcome == .fail ? Step.steps(from: model.fixes[check.id] ?? "") : [] }
    private var canApprove: Bool { shown.isNewest && model.approvals?.lists.contains { $0.id == check.id } == true }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Severity(weight: check.weight)
                    Text("·").foregroundStyle(Look.soft)
                    Text(check.area).font(.callout).foregroundStyle(Look.soft)
                    Spacer()
                    Text(model.isExempt(check) && shown.isNewest ? "Exempt" : check.word).fontWeight(.semibold).foregroundStyle(model.isExempt(check) && shown.isNewest ? Look.soft : Look.color(check.outcome))
                }
                Text(check.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
            Look.line.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if exempting { exemption } else { details }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Look.line.frame(height: 1)
            buttons.padding(.horizontal, 24).padding(.vertical, 14)
        }
        .foregroundStyle(Look.ink)
        .buttonStyle(Flat())
        .background(Look.paper)
    }

    @ViewBuilder private var details: some View {
        block("What she saw") { Text(check.detail).textSelection(.enabled) }
        if !steps.isEmpty {
            block("How to fix it") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { number, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(number + 1)").fontWeight(.bold).monospacedDigit().foregroundStyle(Look.green).frame(width: 16, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.text).textSelection(.enabled)
                                if let command = step.command { Command(text: command) }
                            }
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
            }
        } else if check.outcome == .fail {
            Text("Update her checks in Settings to see the steps.").foregroundStyle(Look.soft)
        }
        if canApprove { Text("Only you can say whether this belongs on this Mac.") }
        if shown.isNewest, let why = model.contents.exempt[check.id] {
            block("Why it's exempt") { Text(why).textSelection(.enabled) }
        }
        if !check.source.isEmpty { Text("Where this check comes from: \(check.source)").font(.callout).foregroundStyle(Look.soft).textSelection(.enabled) }
    }

    @ViewBuilder private var exemption: some View {
        block("Leave this check out?") {
            Text("It leaves the score from her next check-up. She still lists it as exempt, with your reason, and you can undo it in Settings.")
        }
        if check.weight == .critical {
            Notice(title: "This one is critical", text: "While it's exempt, the result can say “All clear” even when this is still open.")
        }
        block("Why don't you need it?") {
            Typing(hint: "Such as: I use AirDrop every day", text: $reason)
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if exempting {
                Text("macOS will ask for your password.").font(.callout).foregroundStyle(Look.soft)
                Spacer()
                Button("Back") { withAnimation(Ease.quick) { exempting = false } }.keyboardShortcut(.cancelAction)
                Button("Exempt it") {
                    model.shown = nil
                    model.start(.exempt(check.id, tidy))
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(Flat(strong: true))
                .disabled(!AdminJob.isReason(tidy) || model.busy)
            } else {
                if shown.isNewest, check.outcome != .notHere || model.isExempt(check) {
                    if model.isExempt(check) {
                        Button("Count it again") { model.shown = nil; model.start(.countAgain(check.id)) }.disabled(model.busy || !model.canExempt(check))
                    } else if model.canExempt(check) {
                        Button("Exempt…") { withAnimation(Ease.quick) { exempting = true } }.disabled(model.busy)
                    }
                }
                Spacer()
                if Step.useSystemSettings(steps) {
                    Button("Open System Settings") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app")) }
                }
                if canApprove { Button("Look at it…") { model.approveNext = true; model.shown = nil }.disabled(model.busy) }
                Button("Close") { model.shown = nil }.keyboardShortcut(.cancelAction)
            }
        }
    }
    private var tidy: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func block<Words: View>(_ title: String, @ViewBuilder _ words: () -> Words) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            words()
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
