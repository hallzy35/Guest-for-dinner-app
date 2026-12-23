import Foundation

/// Folds text for matching: lower case, accents removed, anything that isn't a letter or digit becomes a single space.
/// Same as the web app's norm(): "Crème Brûlée!" → "creme brulee".
public func norm(_ s: String) -> String {
    let folded = s.lowercased().decomposedStringWithCompatibilityMapping
    var out = ""
    out.reserveCapacity(folded.unicodeScalars.count)
    var pendingSpace = false
    for scalar in folded.unicodeScalars {
        let v = scalar.value
        if (0x300...0x36F).contains(v) { continue } // combining accents
        let isAlnum = (0x61...0x7A).contains(v) || (0x30...0x39).contains(v)
        if isAlnum {
            if pendingSpace && !out.isEmpty { out.append(" ") }
            pendingSpace = false
            out.unicodeScalars.append(scalar)
        } else {
            pendingSpace = true
        }
    }
    return out
}

/// Splits "a, b; c" or one-per-line text into trimmed items.
public func splitList(_ s: String) -> [String] {
    s.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" || $0 == "\r\n" })
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
}

/// Ordering for names: case and accent insensitive, like JavaScript's localeCompare in the web app.
public func nameOrder(_ a: String, _ b: String) -> ComparisonResult {
    let r = a.compare(b, options: [.caseInsensitive, .diacriticInsensitive])
    return r == .orderedSame ? a.compare(b) : r
}

public func nameLess(_ a: String, _ b: String) -> Bool { nameOrder(a, b) == .orderedAscending }

/// "1 visit", "2 visits", "3 dishes".
public func plural(_ n: Int, _ word: String) -> String {
    if n == 1 { return "\(n) \(word)" }
    let esWord = word.hasSuffix("s") || word.hasSuffix("sh") || word.hasSuffix("ch") || word.hasSuffix("x")
    return "\(n) \(word)\(esWord ? "es" : "s")"
}

/// Joins names as "Jane", "Jane and Tom", "Jane, Tom and Priya".
public func joinNames(_ names: [String]) -> String {
    switch names.count {
    case 0: return ""
    case 1: return names[0]
    default: return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}

extension Array {
    /// A sort that keeps equal elements in their original order, as JavaScript's Array.sort does.
    func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated()
            .sorted { a, b in
                if areInIncreasingOrder(a.element, b.element) { return true }
                if areInIncreasingOrder(b.element, a.element) { return false }
                return a.offset < b.offset
            }
            .map(\.element)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

// MARK: - allergy / dislike word matching

/// Word-level match tolerant of simple plurals ("mushroom" ~ "mushrooms", "nut" ~ "nuts").
/// Deliberately errs toward false positives, since it is used for allergy warnings.
func wordsMatch(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let (short, long) = a.count <= b.count ? (a, b) : (b, a)
    return short.count >= 3 && long.hasPrefix(short) && long.count - short.count <= 2
}

/// True when every word of `term` appears (allowing plurals) in `text`.
public func termMatches(_ term: String, _ text: String) -> Bool {
    let termWords = norm(term).split(separator: " ").map(String.init)
    let textWords = norm(text).split(separator: " ").map(String.init)
    if termWords.isEmpty { return false }
    return termWords.allSatisfy { tw in textWords.contains { wordsMatch(tw, $0) } }
}
