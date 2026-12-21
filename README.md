# DecisionLedger

A small Swift package and command-line tool that keeps a long coding-agent session's decisions in a file. A hook prints them back into Claude Code's context after each compaction (tested live; see Verification status), and two checks flag a decision that was dropped.

By Rajat S. Lakhina, engineering lead for iOS and AI-assisted development. Article: [Claude Code Is Moving Compaction to Near 400K. Give Your Agent’s Decisions IDs.](https://medium.com/@er.rajatlakhina/claude-code-is-moving-compaction-to-near-400k-give-your-agents-decisions-ids-e537265f83db)

Claude Code 2.1.334 (1 December 2026) changed auto-compact's per-model auto setting "to near 400K on most current 1M models" ([changelog](https://code.claude.com/docs/en/changelog); "rolling out; on now with third-party providers or telemetry off"). On `auto` at 400K, "compaction runs at about 367K tokens", or "later in some cases" ([model configuration](https://code.claude.com/docs/en/model-config)). The summary "keeps your requests and key code snippets, but detailed instructions from early in the conversation may be lost" ([How Claude Code works](https://code.claude.com/docs/en/how-claude-code-works)). This repo is the demo for an article about planning long sessions around that.

<img src="docs/images/restate-cropped.png" alt="Restate tab of the demo on iOS Simulator, sample data: the restatement written after compaction gets HOLD because D-006 is missing and D-003 is superseded without D-005; the one written from the hook's digest gets PROCEED." width="300">

More screens from the same run: [Ledger tab](Demo/Screenshots/ledger.png) (the sample `DECISIONS.md`, 6 of 7 entries in force) and [Handoff tab](Demo/Screenshots/handoff.png) (the draft note's 4 findings above its numbered lines).

## What's in it

| Piece | What it does |
| --- | --- |
| `DecisionLedger.parse(_:)` | Parses and validates `DECISIONS.md`: unique IDs, a `Why:` on every entry, `superseded by` links that point at real entries without loops. Errors are typed (`LedgerError`) and carry line numbers. |
| `digest(source:characterLimit:)` | The text a `SessionStart` hook with the `compact` matcher prints: entries in force only, constraints first, then ruled-out approaches, then decisions. Only the file name of `source` is printed, never the full path. Never longer than the limit (default 4,000 characters, minimum 200): it drops `Why`/`Check` first, then switches to a one-line header and lists as many entries as fit, ending with how many it left out. At the minimum it still lists D-001 of the sample. |
| `RestatementCheck.evaluate(_:against:required:)` | Checks the restatement you ask the agent for before a risky edit. HOLD when an in-force entry of a required kind (constraints by default) isn't cited, when a superseded ID is cited without the entry now in force for it, or when a cited ID isn't in the ledger. |
| `HandoffLint.lint(_:ledger:maxPastedLines:)` | Checks a phase handoff note: sections Done, Ruled out, Evidence and Next exist and aren't empty; Evidence and Ruled out hold list items (`- `, `* `, `+ `, `1. `, `1) `), not paragraphs; every Evidence item has a command in an inline code span (any span counts; an indented line straight after an item continues it); a fenced block under Evidence is at most 3 lines (configurable); every Ruled out item cites an in-force `ruled-out` entry, and every ID it cites exists. |
| `ledger` (executable) | `digest`, `check-restatement`, `lint-handoff`. Exit 0 = clean, 1 = HOLD or findings, 2 = usage error, unreadable file, invalid ledger, or a ledger with no entries. `--file -` reads the ledger from standard input. |
| `DecisionLedgerExamples` | Sample data (an invented checkout refactor) used by the demo app and tests. It's demo data, not part of the versioned API, and can change in any release. The same text is in `Examples/`. |
| `Demo.xcodeproj` | A SwiftUI app with three tabs (Ledger, Restate, Handoff) showing the checks on the sample data. |

## The file format

```markdown
## D-006 [constraint] No network call from a view model's init
Why: it raced the auth refresh and signed users out on cold start.
Check: `swift test --filter ColdStartTests`

## D-003 [decision] Store money as Double
Status: superseded by D-005
Why: it matched the legacy API.
```

Kinds are `constraint`, `decision` and `ruled-out`. IDs compare by number, so `D-6` and `D-006` are the same ID. Inside an entry, only `Why:`, `Check:` and `Status:` lines are read; other lines are notes. Any other heading (`# Title`, `## Notes`) ends the entry. Fenced code blocks (```` ``` ```` or `~~~`, closed by the same character at least as many times, as in CommonMark) are skipped, so a fenced example of the format can't create or change an entry. An indented, unfenced example, or one inside an HTML comment, would be read. The parser fails closed: a fence that never closes, or a heading that names a decision in the wrong shape (`### D-007 …`, `## d-007`, `## D–007` with an en dash, `## D007`), is an error, because skipping it would silently drop an entry. A UTF-8 byte-order mark at the start of the file is ignored.

Requirements: declared minimum Swift 6.0 tools (Xcode 16), iOS 17 and macOS 14 for the package, iOS 18 for the demo app. Built and tested locally with Xcode 27.3 / Swift 6.4.4, and in CI with Xcode 26.6 / Swift 6.3.3; older toolchains are untested.

## How to run it

**The demo app:** clone the repo, open `Demo.xcodeproj`, pick an iPhone Simulator, Build & Run. No other setup. The scheme has a disabled `-screen restate` argument; enable it, and edit its value to `ledger`, `restate` or `handoff` to choose the first tab.

**The tool on the sample files:**

```bash
swift run ledger digest --file Examples/DECISIONS.md
swift run ledger check-restatement --file Examples/DECISIONS.md --restatement Examples/restatement-after-compaction.txt
swift run ledger lint-handoff --file Examples/DECISIONS.md --handoff Examples/handoff-phase-2-draft.md
```

The second command prints:

```text
HOLD (cited: D-001, D-002, D-003)
- D-006 is in force and wasn't restated
- D-003 is superseded; D-005 is in force and wasn't cited
```

**In your own project:** build the tool (`swift build -c release --product ledger`; the binary lands in `.build/release/ledger`). Put the hook in `.claude/settings.local.json` ("gitignored when Claude Code saves a setting to it", per the [hooks guide](https://code.claude.com/docs/en/hooks-guide)) if the binary path is personal, or in `.claude/settings.json` if every teammate builds the tool to the same project-relative path. The hook digests the committed file, so an edit made mid-session reaches the digest only once someone commits it. `HEAD:./DECISIONS.md` is relative to the project folder, so it also works when the project is a subfolder of the repository. If `git show` fails (the file isn't committed yet, say), `ledger` gets empty input and exits 2 instead of printing an empty digest:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "compact",
        "hooks": [
          { "type": "command",
            "command": "git -C \"$CLAUDE_PROJECT_DIR\" show HEAD:./DECISIONS.md | /path/to/ledger digest --file -" }
        ]
      }
    ]
  }
}
```

This follows the "Re-inject context after compaction" example in Anthropic's [hooks guide](https://code.claude.com/docs/en/hooks-guide), which says "Claude Code adds plain text your command writes to stdout to Claude's context." The `compact` matcher fires only after a compaction. For new, resumed and cleared sessions too, add a second `SessionStart` entry with the matcher `startup|resume|clear`. `--limit` accepts 200 to 9,999 characters, so the digest and its final newline stay at or under 10,000: Claude Code saves hook output over 10,000 characters to a file and gives Claude a preview instead ([changelog](https://code.claude.com/docs/en/changelog)). Lengths are counted in UTF-16 code units, the way JavaScript counts string length: a single-code-point emoji such as 😀 counts as 2, and flags or combined emoji count more. A hook runs with your user's permissions, so read Anthropic's [security considerations](https://code.claude.com/docs/en/hooks#security-considerations) before you add one to a shared settings file.

**As a library:**

```swift
.package(url: "https://github.com/rajatslakhina/session-decision-ledger-article-demo", from: "1.0.0")
// target dependency: .product(name: "DecisionLedger", package: "session-decision-ledger-article-demo")
```

## Questions you might have

**Why not put everything in CLAUDE.md?** The project-root CLAUDE.md is reloaded from disk after compaction ([context window docs](https://code.claude.com/docs/en/context-window#what-survives-compaction)), so it's right for rules that outlive the work. A refactor's decisions change weekly and need "superseded by"; keeping them in their own file keeps CLAUDE.md short.

**How is this different from Compact Instructions or `/compact` with a focus?** Those steer the summary ([How Claude Code works](https://code.claude.com/docs/en/how-claude-code-works)). The digest doesn't depend on the summary at all. Use both.

**Can the agent edit DECISIONS.md?** Yes, unless you stop it, and an agent that marks D-006 `superseded` removes it from the digest and from what the restatement check requires. Several things help. Have the agent propose entries and a person commit them, reviewed like code (a CODEOWNERS entry or PR review), and keep the agent from committing that file. Feed the hook and the check the committed version (`git show HEAD:./DECISIONS.md | ledger … --file -`), so a mid-session edit changes nothing until it's committed, and make `git commit` ask for approval in your permission settings, so a plain `git commit` by the agent needs your OK. That isn't a guarantee: other git commands (`commit-tree`, `cherry-pick`, a write into `.git`) can still move HEAD, and modes that skip approvals skip it too. So also check the file's history, and use the sandbox to keep commands out of `.git`. To see what changed during a session, run `git log -p <commit you started from>.. -- DECISIONS.md` and `git diff -- DECISIONS.md`. An `Edit` deny rule blocks some shell edits too, but Anthropic's [hooks guide](https://code.claude.com/docs/en/hooks-guide) says Claude "can change `.env` in other ways" even with those rules; to limit which files commands can write, configure the sandbox.

**How does a restatement reach the check?** Ask Claude to write its restatement, by ID, to a file such as `.claude/restatement.txt`, then run `git show HEAD:./DECISIONS.md | ledger check-restatement --file - --restatement .claude/restatement.txt`. No hook runs it for you.

**Why not run `/autocompact 1M`?** You can. The docs say compaction then runs at about 967K tokens, and that the 400K default is there "to lower the cost of long sessions". The session still compacts eventually.

**Can the agent cite an ID and still get it wrong?** Yes. Citing `D-006` says nothing about whether the agent read it correctly. It catches an entry that was dropped or a stale one that came back. The `Check:` commands, your tests and review are the proof.

**What does it cost?** One digest per compaction: 1,175 characters for the sample ledger (roughly 300 tokens at the common four-characters-per-token rule of thumb), never more than the limit (4,000 characters by default). It stays in context, so it's part of every request until the next compaction. Plus writing entries as you decide things, and a handoff note per phase.

**Has it caught a real dropped decision?** Not in a real project yet. In one live run on the sample (see Verification status), the decisions reached a compacted session only through the hook, since the conversation never mentioned them. Claude restated all six in-force IDs and the check said PROCEED; a control session without the hook could cite no IDs, and the check held.

**Why not auto memory, or the plan-mode plan?** Both reload after compaction. Auto memory is Claude's own notes, and since Claude Code 2.1.348 `MEMORY.md` "is no longer presented to Claude as instructions it must follow exactly" ([changelog](https://code.claude.com/docs/en/changelog)), which points strict rules at CLAUDE.md. The plan is Claude's plan for the current task. Neither has IDs, "superseded by", or a person who commits each entry.

**Do subagents get the digest?** I haven't checked whether `SessionStart` hook output reaches a subagent. If a subagent does risky work, name `DECISIONS.md` in its prompt and ask it to restate the constraints by ID too.

**Does it work with other agents?** The ledger file, the restatement check and the handoff lint work with any agent that can run a command or whose output you can save to a file. The `SessionStart` `compact` hook is a Claude Code feature.

**What does it not do?** It doesn't run the `Check:` commands, read the conversation, or know whether a reason is true. It doesn't stop the agent from editing; a HOLD is advice for you or your script. If `DECISIONS.md` is invalid, can't be read, or has no entries, `ledger digest` exits 2 with the error on stderr and prints nothing to stdout, so the session gets no digest after that compaction. Fix the file and the next compaction gets the digest again.

**Privacy?** The tool runs locally and sends nothing anywhere. What it prints goes into Claude's context after every compaction, so it's sent to your model provider with the rest of the conversation and saved in Claude Code's local session transcripts. Keep secrets, customer data and internal URLs out of `DECISIONS.md`. The digest prints the file name only, not your folder path.

**Security?** Whatever is in `DECISIONS.md` goes into Claude's context word for word after every compaction, so the file is also a prompt-injection path. That's another reason to review changes to it like code.

## Verification status

For the v1.0.0 release commit:

- **Build:** `swift build` and `swift build --build-tests` with warnings as errors, clean, on Xcode 27.3 / Swift 6.4.4 (macOS).
- **Tests:** 98 tests in 7 suites pass (`swift test`).
- **Mutation run:** `Scripts/mutation-test.py` killed 75 of 75 mutants.
- **Ledger tool:** the CI tool step (exact exit codes on `Examples/`, including exit 2 for empty input) passes locally.
- **Simulator:** `Scripts/simulator-run.sh` built the demo and opened all three screens on a fresh iPhone 18 Pro / iOS 27.3 simulator; the screenshots are in `Demo/Screenshots/`.
- **CI:** GitHub Actions (Xcode 26.6 / Swift 6.3.3) runs the library job and the Simulator job; the release was tagged only after both passed on this commit.
- **Live compaction test:** Claude Code 2.1.351, model Haiku, the sample ledger in a scratch repo, one run. The test conversation never mentioned a decision. After a manual compaction, the transcript showed the `SessionStart` hook with the `compact` matcher adding the digest. With file tools turned off, Claude restated all six in-force IDs and `ledger check-restatement` said PROCEED (exit 0). A control session without the hook cited no IDs and the check said HOLD (exit 1). One run on one model is a demonstration, not a measurement.

## Limits

- Sample data only: the checkout refactor, its IDs and its commands are invented.
- Citation matching is textual: `D-` plus ASCII digits, not glued to a letter, digit or hyphen before it, or a letter or digit after it. A look-alike dash (`D‑006` with a non-breaking hyphen) isn't a citation, so the check holds, which is the safe side.
- The agent can edit `DECISIONS.md` unless you prevent it (see the questions above).

## Sources

- [Claude Code changelog](https://code.claude.com/docs/en/changelog): 2.1.334 (1 December 2026)
- [Model configuration: context window and auto-compaction](https://code.claude.com/docs/en/model-config)
- [How Claude Code works: when context fills up](https://code.claude.com/docs/en/how-claude-code-works)
- [Explore the context window: what survives compaction](https://code.claude.com/docs/en/context-window)
- [Hooks guide: re-inject context after compaction](https://code.claude.com/docs/en/hooks-guide)

## License

MIT
