import Foundation

// Turns pasted or scanned text (a contents page, a list of recipe titles) into dish names.

private let courseHeadings: [(String, [String])] = [
    ("Cocktail / appetizer", ["appetizer", "appetiser", "canape", "hors d oeuvre", "nibble", "small bite", "cocktail", "starter appetizer", "starter and appetizer"]),
    ("Starter", ["starter", "first course"]),
    ("Soup", ["soup"]),
    ("Salad", ["salad"]),
    ("Main", ["main", "main course", "entree", "main and entree", "meat", "fish", "poultry", "seafood"]),
    ("Side", ["side", "side dish", "vegetable", "accompaniment", "side and vegetable", "side vegetable"]),
    ("Cheese", ["cheese", "cheese course"]),
    ("Dessert", ["dessert", "pudding", "sweet", "afters"]),
    ("Sauces & Dressings", ["sauce", "dressing", "sauce and dressing", "condiment", "dip", "rub", "marinade"]),
]

/// A line is a course heading only if it is exactly a heading word or its plural ("Desserts", "Side dishes").
public func courseForHeading(_ line: String) -> String {
    let words = norm(line).split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    let same = { (a: String, b: String) in a == b || a == b + "s" || a == b + "es" }
    for (course, headings) in courseHeadings {
        for h in headings {
            let hw = h.split(separator: " ").map(String.init)
            if hw.count == words.count && zip(words, hw).allSatisfy(same) { return course }
        }
    }
    return ""
}

public struct ParsedDish: Equatable, Sendable {
    public var name: String
    public var course: String
    public init(name: String, course: String) {
        self.name = name
        self.course = course
    }
}

private func regex(_ pattern: String) -> NSRegularExpression {
    // swiftlint:disable:next force_try
    try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
}

private let bulletRe = regex(#"^\s*(?:[-•*·–—▪◦]|\d+[.)]|[a-z][.)])\s+"#)
private let trailingPageRe = regex(#"[\s.·…_-]*\b(?:p\.?\s*)?\d{1,4}\s*$"#)
private let leadingPageRe = regex(#"^\d{1,4}\s+(?=\D)"#)
private let spacesRe = regex(#"\s{2,}"#)
private let trailingPunctRe = regex(#"[\s,;:–—-]+$"#)
private let contentsRe = regex(#"^(contents|index|table of contents|recipes?)$"#)
private let capsRe = try! NSRegularExpression(pattern: "[A-Z]{3}")
private let letterRe = regex("[a-z]")

extension NSRegularExpression {
    func replace(in s: String, with template: String) -> String {
        stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
    func matches(_ s: String) -> Bool {
        firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
}

/// "BEEF WELLINGTON (CLASSIC)" → "Beef Wellington (Classic)".
func titleCaseShouting(_ line: String) -> String {
    var out = ""
    var capitalizeNext = true
    for ch in line.lowercased() {
        if capitalizeNext, ch.isLetter {
            out.append(contentsOf: ch.uppercased())
            capitalizeNext = false
        } else {
            out.append(ch)
            capitalizeNext = ch.isWhitespace || "(&/-".contains(ch)
        }
    }
    return out
}

/// Drops page numbers, dot leaders and bullets; course headings set the course of the lines after them.
public func parseDishList(_ text: String, defaultCourse: String = "") -> [ParsedDish] {
    var out: [ParsedDish] = []
    var seen = Set<String>()
    var course = defaultCourse
    for raw in text.components(separatedBy: .newlines) {
        var line = bulletRe.replace(in: raw, with: "")
        line = trailingPageRe.replace(in: line, with: "")
        line = leadingPageRe.replace(in: line, with: "")
        line = spacesRe.replace(in: line, with: " ")
        line = trailingPunctRe.replace(in: line, with: "")
        line = line.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || !letterRe.matches(line) { continue }
        if contentsRe.matches(line) { continue }
        let heading = courseForHeading(line)
        if !heading.isEmpty {
            course = heading
            continue
        }
        if line == line.uppercased() && capsRe.matches(line) { line = titleCaseShouting(line) }
        let key = norm(line)
        if !seen.insert(key).inserted { continue }
        out.append(ParsedDish(name: line, course: course))
    }
    return out
}
