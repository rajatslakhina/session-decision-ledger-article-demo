#!/usr/bin/env python3
"""Flip or remove each comparison, clamp and guard in Sources/DecisionLedger, run `swift test`, and
expect a failure. Every pattern must match exactly once before anything runs.

Not mutated, because no input can tell the mutant apart (equivalent mutants):
- Digest `length(compactHeader) <= room` -> `<`: at equality, prefix(room) is the whole header.
- Digest `clip`'s `length(text) <= limit` -> `<`: at equality, prefix(text, limit) is the whole text.
- Digest `prefix(max(0, room))` -> `prefix(room)`: with the 200-character minimum, `room`
  can't go negative (the last line is under 70 characters).
- DecisionID `i + 2 < chars.count` -> `<=`: the extra position can only hold "D-" with
  no digits, which is never a citation.
- DecisionID `i = j` -> `i = i + 1`: the skipped positions are digits, which can't start
  a citation, so only the speed changes.

Usage (from the repo root): python3 Scripts/mutation-test.py
Exit 0 when every mutant is killed; 1 when one survives or a pattern doesn't match once.
"""
import pathlib
import subprocess
import sys
import time

S = "Sources/DecisionLedger/"
MUTANTS = [
    # Digest
    (S + "Digest.swift", "max(characterLimit, Self.minimumDigestLimit)", "characterLimit"),
    (S + "Digest.swift", "if Self.length(full) <= limit", "if Self.length(full) < limit"),
    (S + "Digest.swift", "if Self.length(short) <= limit", "if Self.length(short) < limit"),
    (S + "Digest.swift", "if used + 1 + Self.length(line) + footerCost > limit { break }",
     "if used + 1 + Self.length(line) + footerCost >= limit { break }"),
    (S + "Digest.swift", "while shown < entries.count {", "while shown <= entries.count {"),
    (S + "Digest.swift", "let showsAll = shown + 1 == entries.count", "let showsAll = false"),
    (S + "Digest.swift", "let tail = shown == entries.count ? [] : [", "let tail = ["),
    (S + "Digest.swift", "let name = Self.fileName(source)", "let name = source"),
    (S + "Digest.swift", 'let rest = (body + tail).joined(separator: "\\n")', 'let rest = ""'),
    (S + "Digest.swift", "if shown == 0 {", "if shown < 0 {"),
    (S + "Digest.swift", "return inForce == 1", "return inForce < 1"),
    (S + "Digest.swift", '(left == 1 ? "entry" : "entries")', '("entries")'),
    (S + "Digest.swift", "static func length(_ text: String) -> Int { text.utf16.count }",
     "static func length(_ text: String) -> Int { text.count }"),
    (S + "Digest.swift", "if used + size > limit { break }", "if used + size >= limit { break }"),
    # Fences
    (S + "Fence.swift", 'guard let first = line.first, first == "`" || first == "~" else', 'guard let first = line.first, first == "`" else'),
    (S + "Fence.swift", "guard count >= 3 else { return nil }", "guard count >= 4 else { return nil }"),
    (S + "Fence.swift", "return run >= count && line.dropFirst(run).allSatisfy(\\.isWhitespace)", "return run >= count"),
    (S + "Fence.swift", "return run >= count &&", "return run == count &&"),
    # DecisionID
    (S + "DecisionID.swift", "guard !number.isEmpty, number.allSatisfy", "guard number.allSatisfy"),
    (S + "DecisionID.swift", "max(0, 3 - digits.count)", "3 - digits.count"),
    (S + "DecisionID.swift", "lhs.digits.count < rhs.digits.count", "lhs.digits.count > rhs.digits.count"),
    (S + "DecisionID.swift", "if j > i + 2, !gluedAfter", "if j >= i + 2, !gluedAfter"),
    (S + "DecisionID.swift", 'chars[i - 1].isNumber || chars[i - 1] == "-"', "chars[i - 1].isNumber"),
    (S + "DecisionID.swift", "let gluedAfter = j < chars.count && (chars[j].isLetter || chars[j].isNumber)",
     "let gluedAfter = false"),
    # Parser and validation
    (S + "DecisionLedger.swift", 'if line.hasPrefix("#") {', 'if line.hasPrefix("#") && false {'),
    (S + "DecisionLedger.swift", "if open.isClosed(by: line) { fence = nil }", "if true { fence = nil }"),
    (S + "DecisionLedger.swift", "if let open = fence { throw .unclosedFence", "if let open = fence, false { throw .unclosedFence"),
    (S + "DecisionLedger.swift", 'if namesDecision(line.drop(while: { $0 == "#" })) {', "if false {"),
    (S + "DecisionLedger.swift", 'guard rest.first == "D" || rest.first == "d" else', 'guard rest.first == "D" else'),
    (S + "DecisionLedger.swift", "return rest.first?.isASCIIDigit == true", "return true"),
    (S + "DecisionLedger.swift", 'text.hasPrefix("\\u{FEFF}") ? String(text.dropFirst()) : text', "text"),
    (S + "DecisionLedger.swift", "guard !title.isEmpty else { throw .malformedHeading(line: lineNumber) }", ""),
    (S + "DecisionLedger.swift", "check = value.isEmpty ? nil : value", "check = value"),
    (S + "DecisionLedger.swift", "if path.contains(cursor) { throw", "if path.contains(cursor) { break }; if false { throw"),
    (S + "DecisionLedger.swift", "if d.why.trimmingCharacters(in: .whitespaces).isEmpty {", "if d.why.isEmpty {"),
    (S + "DecisionLedger.swift", "if next == d.id { throw", "if false { throw"),
    (S + "DecisionLedger.swift", "if byID[next] == nil { throw", "if false { throw"),
    # Handoff lint
    (S + "HandoffLint.swift", "if section == .evidence, fenceLines > limit {", "if section == .evidence, fenceLines >= limit {"),
    (S + "HandoffLint.swift", "let limit = max(0, maxPastedLines)", "let limit = maxPastedLines"),
    (S + "HandoffLint.swift", "if open.isClosed(by: line) {", "if true {"),
    (S + "HandoffLint.swift", "if section == .ruledOut { findings.append(.notAListItem(.ruledOut, line: open.line)) }", ""),
    (S + "HandoffLint.swift", "if section == .evidence { evidenceFences += 1 }", ""),
    (S + "HandoffLint.swift", "            if let s = section { seen[s]?.items += 1 }\n        }", "        }"),
    (S + "HandoffLint.swift", "if let open = fence { finishFence(open) }", ""),
    (S + "HandoffLint.swift", "if let info = seen[.evidence], evidenceFences > 0, evidenceItems == 0 {",
     "if let info = seen[.evidence], evidenceFences > 0, evidenceItems < 0 {"),
    (S + "HandoffLint.swift", 'let body = note.hasPrefix("\\u{FEFF}") ? String(note.dropFirst()) : note', "let body = note"),
    (S + "HandoffLint.swift", "                section = nil\n", ""),
    (S + "HandoffLint.swift", 'let indented = raw.first == " " || raw.first == "\\t"', 'let indented = raw.first == " "'),
    (S + "HandoffLint.swift", "if indented, item != nil, !isListItem(line) {", "if false {"),
    (S + "HandoffLint.swift", "guard s == .evidence || s == .ruledOut else { continue }", "guard s == .evidence else { continue }"),
    (S + "HandoffLint.swift", "if closeEnd - j == width {", "if closeEnd - j >= width {"),
    (S + "HandoffLint.swift", "if !content.trimmingCharacters(in: .whitespaces).isEmpty { return true }", "return true"),
    (S + "HandoffLint.swift", "return entry.kind == .ruledOut && entry.isActive", "return entry.kind == .ruledOut"),
    (S + "HandoffLint.swift", 'line.hasPrefix("+ ") { return true }', 'line.hasPrefix("+ ") { return false }'),
    (S + "HandoffLint.swift", "guard !digits.isEmpty else { return false }", ""),
    (S + "HandoffLint.swift", 'return rest.hasPrefix(". ") || rest.hasPrefix(") ")', "return false"),
    (S + "HandoffLint.swift", "guard !ids.isEmpty else { return [.ruledOutWithoutID(line: lineNumber)] }", ""),
    (S + "HandoffLint.swift", ".filter { ledger.decision($0) == nil }", ".filter { _ in false }"),
    (S + "HandoffLint.swift", "if info.items == 0 {", "if info.items < 0 {"),
    # Restatement
    (S + "RestatementCheck.swift", "if !citedSet.contains(current.id) {", "if citedSet.contains(current.id) {"),
    (S + "RestatementCheck.swift", "guard !entry.isActive, let current", "guard entry.isActive, let current"),
    (S + "RestatementCheck.swift", "where required.contains(entry.kind) && !citedSet.contains(entry.id)",
     "where !citedSet.contains(entry.id)"),
    (S + "RestatementCheck.swift", "reasons.append(.unknown(id))", "_ = id"),
    # Command line
    (S + "LedgerCommand.swift", "value >= DecisionLedger.minimumDigestLimit, value <= maxDigestLimit",
     "value > DecisionLedger.minimumDigestLimit, value <= maxDigestLimit"),
    (S + "LedgerCommand.swift", "value >= DecisionLedger.minimumDigestLimit, value <= maxDigestLimit",
     "value >= DecisionLedger.minimumDigestLimit, value < maxDigestLimit"),
    (S + "LedgerCommand.swift", "guard !ledger.decisions.isEmpty else {", "guard true else {"),
    (S + "DecisionLedger.swift", "if let separator = rest.first, separators.contains(separator) {", "if false {"),
    (S + "LedgerCommand.swift", "guard let value = Int(raw), value >= 0 else", "guard let value = Int(raw), value > 0 else"),
    (S + "LedgerCommand.swift", 'let source = ledgerPath == "-" ? "DECISIONS.md" : ledgerPath', "let source = ledgerPath"),
    (S + "LedgerCommand.swift", "guard result[name] == nil else", "guard true else"),
    (S + "LedgerCommand.swift", "guard i + 1 < args.count else", "guard i + 1 <= args.count else"),
    (S + "LedgerCommand.swift", "if let extra = options.keys.sorted().first(where: { !known.contains($0) }) {",
     "if let extra = (nil as String?) {"),
    (S + "LedgerCommand.swift", 'options["--require-ruled-out"] != nil', 'options["--require-ruled-out"] == nil'),
    (S + "LedgerCommand.swift", "exitCode: verdict.outcome == .proceed ? 0 : 1", "exitCode: 0"),
    (S + "LedgerCommand.swift", "exitCode: report.isClean ? 0 : 1", "exitCode: 0"),
]


def main() -> int:
    bad = []
    for path, old, _ in MUTANTS:
        count = pathlib.Path(path).read_text().count(old)
        if count != 1:
            bad.append(f"{path}: pattern found {count} times: {old}")
    if bad:
        print("BAD patterns:\n" + "\n".join(bad))
        return 1
    start = time.time()
    survivors = []
    for n, (path, old, new) in enumerate(MUTANTS, 1):
        file = pathlib.Path(path)
        original = file.read_text()
        file.write_text(original.replace(old, new, 1))
        try:
            build = subprocess.run(["swift", "build", "--build-tests"], capture_output=True, text=True, timeout=900)
            if build.returncode != 0:
                # A mutant that doesn't compile proves nothing about the tests.
                killed, outcome = False, "COMPILE ERROR (not a kill)"
            else:
                result = subprocess.run(["swift", "test"], capture_output=True, text=True, timeout=900)
                killed = result.returncode != 0
                outcome = "killed" if killed else "SURVIVED"
        except subprocess.TimeoutExpired:
            killed, outcome = False, "SURVIVED (timeout)"
        finally:
            file.write_text(original)
        print(f"{n:2}/{len(MUTANTS)} {outcome}: {path}: {old!r} -> {new!r}", flush=True)
        if not killed:
            survivors.append(old)
    print(f"{len(MUTANTS) - len(survivors)} of {len(MUTANTS)} killed in {time.time() - start:.0f}s")
    return 1 if survivors else 0


if __name__ == "__main__":
    sys.exit(main())
