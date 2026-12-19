import Foundation

// Turns the text recognised on a photographed cookbook page into a recipe draft for the cook to check.
// Recognition runs on the device (Vision); this is the part that decides what is the title, what is an
// ingredient, what is a step, and what is a time. It is heuristic by nature, so the app always shows
// the draft for review before anything is saved.

/// One line of recognised text and where it sat on the page (0–1, origin top-left).
public struct TextBox: Equatable, Sendable {
    public var text: String
    public var minX: Double, minY: Double, maxX: Double, maxY: Double
    public init(text: String, minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }
    var midY: Double { (minY + maxY) / 2 }
    var height: Double { maxY - minY }
}

/// Puts recognised lines in reading order. A page with two clear columns (ingredients on the left,
/// method on the right is common) is read column by column; anything spanning both (the title) comes first.
public func readingOrder(_ boxes: [TextBox]) -> [String] {
    let sorted = boxes.stableSorted { $0.midY != $1.midY ? $0.midY < $1.midY : $0.minX < $1.minX }
    let left = sorted.filter { $0.maxX <= 0.55 }
    let right = sorted.filter { $0.minX >= 0.45 }
    let twoColumns = left.count >= 3 && right.count >= 3
    guard twoColumns else { return mergeSameLine(sorted).map(\.text) }
    let spanning = sorted.filter { $0.maxX > 0.55 && $0.minX < 0.45 }
    // Spanning lines above the columns (title, intro) first; spanning lines below (notes) last.
    let columnTop = min(left.first?.minY ?? 1, right.first?.minY ?? 1)
    let above = spanning.filter { $0.midY < columnTop }
    let below = spanning.filter { $0.midY >= columnTop }
    let leftOnly = sorted.filter { $0.maxX <= 0.55 && !($0.minX >= 0.45) }
    let rightOnly = sorted.filter { $0.minX >= 0.45 && !($0.maxX <= 0.55) }
    return (above + mergeSameLine(leftOnly) + mergeSameLine(rightOnly) + below).map(\.text)
}

/// Vision sometimes splits one printed line into pieces ("2 cups" … "flour"); rejoin pieces on the same line.
private func mergeSameLine(_ boxes: [TextBox]) -> [TextBox] {
    var out: [TextBox] = []
    for b in boxes {
        if var last = out.last, abs(last.midY - b.midY) < max(last.height, b.height) * 0.5, b.minX > last.minX {
            last.text += " " + b.text
            last.maxX = max(last.maxX, b.maxX)
            out[out.count - 1] = last
        } else {
            out.append(b)
        }
    }
    return out
}

public struct RecipeDraft: Equatable, Sendable {
    public var recipe: Recipe
    /// Lines that didn't fit anywhere, shown so nothing silently disappears.
    public var leftovers: [String]
}

private let quantityStart = try! NSRegularExpression(
    pattern: #"^(?:\d|[½¼¾⅓⅔⅛⅜⅝⅞]|a\s|an\s|one\s|two\s|three\s|four\s|half\s|pinch|dash|handful|few\s|several\s|salt\b|pepper\b|juice\b|zest\b)"#,
    options: [.caseInsensitive])
private let unitWord = try! NSRegularExpression(
    pattern: #"\b(?:cups?|c\.|tbsp|tbs|tbl|tablespoons?|tsp|teaspoons?|oz|ounces?|lbs?|pounds?|g|grams?|kg|ml|l|litres?|liters?|cloves?|cans?|tins?|packages?|pkgs?|sticks?|slices?|bunch(?:es)?|sprigs?|stalks?|heads?|quarts?|pints?|qt|pt|inch|cm)\b"#,
    options: [.caseInsensitive])
private let stepNumber = try! NSRegularExpression(pattern: #"^\s*(?:step\s*)?\d{1,2}\s*[.)]\s*"#, options: [.caseInsensitive])
private let ingredientsHeader = try! NSRegularExpression(pattern: #"^\s*(?:ingredients?|you(?:'|’)?ll need|you will need|what you need)\s*:?\s*$"#, options: [.caseInsensitive])
private let methodHeader = try! NSRegularExpression(pattern: #"^\s*(?:method|directions?|instructions?|preparation|steps|how to make it|to make)\s*:?\s*$"#, options: [.caseInsensitive])
private let notesHeader = try! NSRegularExpression(pattern: #"^\s*(?:notes?|tips?|cook(?:'|’)s notes?|chef(?:'|’)s notes?|variations?)\s*:?\s*"#, options: [.caseInsensitive])
// "Prep time: 20 min", "Cook: 1 hr 10 min", "Total time 45 minutes", "Ready in 30 mins". A keyword needs "time" or a colon
// after it, so "Bake for 45 minutes" inside a step is left alone.
private let durationValue = #"(\d{1,2}:\d{2}|\d+(?:[.,]\d+)?(?:\s+\d/\d|\s*[½¼¾]|/\d)?\s*(?:hours?|hrs?|h|minutes?|mins?|m)\b(?:\s*(?:and\s*)?\d+\s*(?:minutes?|mins?|m)\b)?)"#
private let timeLine = try! NSRegularExpression(
    pattern: #"\b(prep(?:aration)?|cook(?:ing)?|bake|baking|total|ready in|start to finish)(?:\s*time\s*:?|\s*:|(?<=ready in)|(?<=start to finish))\s*"# + durationValue,
    options: [.caseInsensitive])
private let servesLine = try! NSRegularExpression(pattern: #"^\s*(?:serves|makes|yield|yields|servings)\b"#, options: [.caseInsensitive])
private let pageNumberOnly = try! NSRegularExpression(pattern: #"^\s*(?:page\s*)?\d{1,4}\s*$"#, options: [.caseInsensitive])

/// "1 hr 10 min", "1 1/2 hours", "15 minutes", "1:15", "45 mins" → minutes.
public func parseDuration(_ text: String) -> Int? {
    let t = text.lowercased().replacingOccurrences(of: "½", with: " 1/2").replacingOccurrences(of: "¼", with: " 1/4")
        .replacingOccurrences(of: "¾", with: " 3/4")
    if let m = try? NSRegularExpression(pattern: #"(\d+):(\d{2})"#).firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
       let h = Int(t[Range(m.range(at: 1), in: t)!]), let mm = Int(t[Range(m.range(at: 2), in: t)!]) {
        return h * 60 + mm
    }
    func number(before unitPattern: String) -> Double? {
        let re = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)?(?:\s*(\d+)/(\d+))?\s*(?:"# + unitPattern + ")")
        guard let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        var value = 0.0
        if let r = Range(m.range(at: 1), in: t) { value += Double(t[r]) ?? 0 }
        if let n = Range(m.range(at: 2), in: t), let d = Range(m.range(at: 3), in: t), let nv = Double(t[n]), let dv = Double(t[d]), dv > 0 {
            value += nv / dv
        }
        return value > 0 ? value : nil
    }
    let hours = number(before: #"h\b|hrs?\b|hours?\b"#)
    let mins = number(before: #"m\b|mins?\b|minutes?\b"#)
    if hours == nil && mins == nil { return nil }
    return Int(((hours ?? 0) * 60 + (mins ?? 0)).rounded())
}

/// Minutes as the card writes them: 75 → "1:15".
public func cardTime(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

private func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
    re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
}

func looksLikeIngredient(_ line: String) -> Bool {
    let s = line.trimmingCharacters(in: .whitespaces)
    if s.count > 90 { return false }
    if matches(quantityStart, s) && !matches(stepNumber, s) { return true }
    let words = s.split(separator: " ")
    if words.count <= 8, let m = unitWord.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.range.location < 18 { return true }
    return false
}

/// Builds a recipe draft from lines in reading order.
public func parseRecipeText(_ lines: [String]) -> RecipeDraft {
    enum Section { case unknown, ingredients, method, notes }
    var recipe = Recipe()
    var leftovers: [String] = []
    var ingredients: [String] = []
    var steps: [String] = []
    var notes: [String] = []
    var section = Section.unknown
    var titleTaken = false

    let clean = lines.map { $0.replacingOccurrences(of: "\u{00AD}", with: "").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

    for line in clean {
        if matches(pageNumberOnly, line) { continue }

        // Times can be anywhere ("Prep 15 min | Cook 1 hr").
        var consumedByTime = false
        let ns = line as NSString
        for m in timeLine.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let kind = ns.substring(with: m.range(at: 1)).lowercased()
            guard let minutes = parseDuration(ns.substring(with: m.range(at: 2))) else { continue }
            let value = cardTime(minutes)
            if kind.hasPrefix("prep") { recipe.prep = value } else if kind.hasPrefix("total") || kind.hasPrefix("ready") || kind.hasPrefix("start") {
                recipe.total = value
            } else { recipe.cook = value }
            consumedByTime = true
        }
        if consumedByTime && line.count < 60 { continue }
        if matches(servesLine, line) {
            notes.append(line)
            continue
        }

        if matches(ingredientsHeader, line) { section = .ingredients; continue }
        if matches(methodHeader, line) { section = .method; continue }
        if matches(notesHeader, line) {
            section = .notes
            let rest = notesHeader.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
            if !rest.isEmpty { notes.append(rest) }
            continue
        }

        if !titleTaken && section == .unknown && !looksLikeIngredient(line) {
            recipe.name = line == line.uppercased() ? titleCaseShouting(line) : line
            titleTaken = true
            continue
        }

        switch section {
        case .notes:
            notes.append(line)
        case .ingredients where !looksLikeIngredient(line) && !ingredients.isEmpty && line.first?.isLowercase == true:
            ingredients[ingredients.count - 1] += " " + line // wrapped ingredient line
        case .ingredients:
            if !looksLikeIngredient(line) && line.count > 70 { steps.append(line) } else { ingredients.append(line) }
        case .method:
            steps.append(line)
        case .unknown:
            if looksLikeIngredient(line) { ingredients.append(line) }
            else if !ingredients.isEmpty || line.count > 40 || matches(stepNumber, line) { steps.append(line) }
            else { leftovers.append(line) }
        }
    }

    recipe.ingredients = ingredients
    recipe.instructions = paragraphs(steps)
    recipe.notes = notes.joined(separator: "\n")
    if recipe.total.isEmpty, let p = minutes(fromCardTime: recipe.prep), let c = minutes(fromCardTime: recipe.cook) {
        recipe.total = cardTime(p + c)
    }
    return RecipeDraft(recipe: recipe.normalized(), leftovers: leftovers)
}

/// Rejoins wrapped lines into steps: a numbered line or a line after one ending in a full stop starts a new step.
private func paragraphs(_ lines: [String]) -> String {
    var out: [String] = []
    for line in lines {
        let numbered = matches(stepNumber, line)
        let text = numbered ? stepNumber.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "") : line
        if let last = out.last, !numbered, !(last.hasSuffix(".") || last.hasSuffix("!") || last.hasSuffix(":")) {
            out[out.count - 1] = last.hasSuffix("-") ? String(last.dropLast()) + text : last + " " + text
        } else {
            out.append(text)
        }
    }
    return out.joined(separator: "\n\n")
}
