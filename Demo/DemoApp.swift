import SwiftUI
import DecisionLedger
import DecisionLedgerExamples

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup { RootView(screen: LaunchOptions.screen(from: ProcessInfo.processInfo.arguments)) }
    }
}

/// `-screen ledger|restate|handoff` picks the first tab (default: ledger).
enum LaunchOptions {
    static let screens = ["ledger", "restate", "handoff"]
    static func screen(from arguments: [String]) -> String {
        guard let i = arguments.firstIndex(of: "-screen"), arguments.indices.contains(i + 1),
              screens.contains(arguments[i + 1]) else { return "ledger" }
        return arguments[i + 1]
    }
}

struct RootView: View {
    @State private var tab: String
    init(screen: String) { _tab = State(initialValue: screen) }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { LedgerView() }
                .tabItem { Label("Ledger", systemImage: "list.bullet.rectangle") }.tag("ledger")
            NavigationStack { RestateView() }
                .tabItem { Label("Restate", systemImage: "checkmark.shield") }.tag("restate")
            NavigationStack { HandoffView() }
                .tabItem { Label("Handoff", systemImage: "arrow.right.doc.on.clipboard") }.tag("handoff")
        }
    }
}

struct SampleBanner: View {
    var body: some View {
        Text("Sample data: an invented checkout refactor")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Ledger

struct LedgerView: View {
    let ledger = Examples.ledger
    var digest: String { ledger.digest() }

    var body: some View {
        List {
            Section { SampleBanner() }
            Section("DECISIONS.md · \(ledger.active.count) of \(ledger.decisions.count) in force · digest \(digest.count) chars") {
                ForEach(ledger.decisions, id: \.id) { entry in
                    EntryRow(entry: entry)
                }
            }
        }
        .navigationTitle("Decision ledger")
        .navigationBarTitleDisplayMode(.inline)
        .listSectionSpacing(.compact)
    }
}

struct EntryRow: View {
    let entry: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.id.description).font(.system(.subheadline, design: .monospaced)).bold()
                KindBadge(kind: entry.kind)
                if case .superseded(let next) = entry.status {
                    Text("superseded by \(next.description)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(entry.title)
                .font(.subheadline)
                .strikethrough(!entry.isActive)
                .foregroundStyle(entry.isActive ? .primary : .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct KindBadge: View {
    let kind: DecisionKind
    var color: Color {
        switch kind {
        case .constraint: .red
        case .decision: .blue
        case .ruledOut: .orange
        }
    }
    var body: some View {
        Text(kind.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Restatement

struct RestateView: View {
    let ledger = Examples.ledger

    var body: some View {
        List {
            Section { SampleBanner() }
            VerdictSection(title: "Restated after compaction",
                           text: Examples.restatementAfterCompaction,
                           verdict: RestatementCheck.evaluate(Examples.restatementAfterCompaction, against: ledger))
            VerdictSection(title: "Restated from the hook's digest",
                           text: Examples.restatementFromDigest,
                           verdict: RestatementCheck.evaluate(Examples.restatementFromDigest, against: ledger))
        }
        .navigationTitle("Restatement check")
        .navigationBarTitleDisplayMode(.inline)
        .listSectionSpacing(.compact)
    }
}

struct VerdictSection: View {
    let title: String
    let text: String
    let verdict: RestatementVerdict

    var body: some View {
        Section(title) {
            HStack {
                Text(verdict.outcome == .proceed ? "PROCEED" : "HOLD")
                    .font(.headline)
                    .foregroundStyle(verdict.outcome == .proceed ? .green : .red)
                Spacer()
                Text("cited \(verdict.cited.map(\.description).joined(separator: ", "))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(Array(verdict.reasons.enumerated()), id: \.offset) { _, reason in
                Label {
                    Text(LedgerCommand.describe(reason))
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                }
                .font(.subheadline)
            }
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Handoff

struct HandoffView: View {
    let ledger = Examples.ledger

    var body: some View {
        List {
            Section { SampleBanner() }
            ReportSection(title: "Phase 2 handoff, first draft", note: Examples.handoffDraft,
                          report: HandoffLint.lint(Examples.handoffDraft, ledger: ledger))
            ReportSection(title: "Phase 2 handoff, fixed", note: Examples.handoffFixed,
                          report: HandoffLint.lint(Examples.handoffFixed, ledger: ledger))
        }
        .navigationTitle("Handoff lint")
        .navigationBarTitleDisplayMode(.inline)
        .listSectionSpacing(.compact)
    }
}

struct ReportSection: View {
    let title: String
    let note: String
    let report: HandoffReport

    /// The note with line numbers, so "line 7" in a finding can be checked on screen.
    var numbered: String {
        note.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .filter { !$0.element.isEmpty }
            .map { String(format: "%2d  ", $0.offset + 1) + $0.element }
            .joined(separator: "\n")
    }

    var body: some View {
        Section(title) {
            Text(report.isClean ? "CLEAN" : "\(report.findings.count) findings")
                .font(.headline)
                .foregroundStyle(report.isClean ? .green : .red)
            ForEach(Array(report.findings.enumerated()), id: \.offset) { _, finding in
                Label {
                    Text(LedgerCommand.describe(finding))
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                }
                .font(.subheadline)
            }
            Text(numbered)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
