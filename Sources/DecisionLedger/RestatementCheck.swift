/// Why a restatement was held.
public enum HoldReason: Sendable, Equatable {
    /// A required in-force entry wasn't cited.
    case missing(DecisionID)
    /// A superseded entry was cited, and the entry now in force for it wasn't.
    case citedSuperseded(DecisionID, currentlyInForce: DecisionID)
    /// An ID that isn't in the ledger at all was cited.
    case unknown(DecisionID)
}

/// The result of checking an agent's restatement against the ledger.
public struct RestatementVerdict: Sendable, Equatable {
    public enum Outcome: String, Sendable { case proceed, hold }

    /// Every reason to hold, in this order: missing (ledger order), superseded and
    /// unknown (in the order they were cited).
    public let reasons: [HoldReason]
    /// The IDs found in the restatement, in order of first appearance.
    public let cited: [DecisionID]

    public init(reasons: [HoldReason], cited: [DecisionID]) {
        self.reasons = reasons
        self.cited = cited
    }

    /// `.hold` when there is at least one reason, otherwise `.proceed`.
    public var outcome: Outcome { reasons.isEmpty ? .proceed : .hold }
}

/// Checks the restatement an agent writes before a risky edit ("list the constraints
/// you're working under, with their IDs") against the ledger.
///
/// It only looks at which IDs were cited, so an agent can cite `D-004` and still misread
/// it. Treat a `.proceed` as "nothing was visibly dropped", and keep each entry's `Check:`
/// command as the real proof.
public enum RestatementCheck {
    /// Holds when any of these is true:
    /// - an in-force entry whose kind is in `required` isn't cited;
    /// - a superseded entry is cited without the entry now in force for it;
    /// - an ID that isn't in the ledger is cited.
    ///
    /// `required` defaults to constraints only. Pass `[.constraint, .ruledOut]` to also
    /// require the approaches that were ruled out.
    public static func evaluate(_ restatement: String, against ledger: DecisionLedger,
                                required: Set<DecisionKind> = [.constraint]) -> RestatementVerdict {
        let cited = DecisionID.citations(in: restatement)
        let citedSet = Set(cited)
        var reasons: [HoldReason] = []

        for entry in ledger.active where required.contains(entry.kind) && !citedSet.contains(entry.id) {
            reasons.append(.missing(entry.id))
        }
        for id in cited {
            guard let entry = ledger.decision(id) else {
                reasons.append(.unknown(id))
                continue
            }
            guard !entry.isActive, let current = ledger.currentReplacement(for: id) else { continue }
            if !citedSet.contains(current.id) {
                reasons.append(.citedSuperseded(id, currentlyInForce: current.id))
            }
        }
        return RestatementVerdict(reasons: reasons, cited: cited)
    }
}
