/// A decision identifier such as `D-007`.
///
/// IDs are compared by number, so `D-7`, `D-007` and `D-0007` are the same ID.
/// The number is kept as a string of digits, so a very long ID can't overflow an `Int`.
public struct DecisionID: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// The digits with leading zeros removed ("0" for zero).
    public let digits: String

    /// Parses `D-` followed by one or more ASCII digits and nothing else.
    public init?(_ text: String) {
        guard text.hasPrefix("D-") else { return nil }
        let number = text.dropFirst(2)
        guard !number.isEmpty, number.allSatisfy(\.isASCIIDigit) else { return nil }
        self.init(digits: String(number))
    }

    init(digits raw: String) {
        let trimmed = raw.drop(while: { $0 == "0" })
        digits = trimmed.isEmpty ? "0" : String(trimmed)
    }

    /// `D-` and the number, padded to at least three digits: `D-007`, `D-1234`.
    public var description: String {
        let padding = String(repeating: "0", count: max(0, 3 - digits.count))
        return "D-" + padding + digits
    }

    public static func < (lhs: DecisionID, rhs: DecisionID) -> Bool {
        if lhs.digits.count != rhs.digits.count { return lhs.digits.count < rhs.digits.count }
        return lhs.digits < rhs.digits
    }

    /// Every decision ID cited in free text, in order of first appearance, without repeats.
    ///
    /// An ID counts only when `D-` is not glued to a letter, digit or hyphen before it,
    /// and the digits are not followed by another letter or digit: `AD-001`, `D-001a`
    /// and `xD-001` are not citations. At least one digit is required.
    public static func citations(in text: String) -> [DecisionID] {
        let chars = Array(text)
        var found: [DecisionID] = []
        var seen = Set<DecisionID>()
        var i = 0
        while i + 2 < chars.count {
            let startsID = chars[i] == "D" && chars[i + 1] == "-"
            let gluedBefore = i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "-")
            guard startsID, !gluedBefore else { i += 1; continue }
            var j = i + 2
            while j < chars.count, chars[j].isASCIIDigit { j += 1 }
            let gluedAfter = j < chars.count && (chars[j].isLetter || chars[j].isNumber)
            if j > i + 2, !gluedAfter {
                let id = DecisionID(digits: String(chars[(i + 2)..<j]))
                if seen.insert(id).inserted { found.append(id) }
            }
            i = j // j >= i + 2 here, so the scan always moves forward
        }
        return found
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
