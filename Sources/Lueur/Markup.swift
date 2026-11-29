import AppKit

/// The ink: one typewriter face, one paper tone, one lamp colour.
enum Ink {
    static let size: CGFloat = 17
    static let line: CGFloat = 34
    static let paper = NSColor(srgbRed: 0.90, green: 0.91, blue: 0.93, alpha: 1)
    static let lit = NSColor(srgbRed: 0.98, green: 0.985, blue: 1, alpha: 1)
    static let lamp = NSColor(srgbRed: 0.69, green: 0.78, blue: 0.96, alpha: 1)
    /// The only warning colour: spelling suggestions, unsaved work.
    static let ember = NSColor(srgbRed: 0.93, green: 0.58, blue: 0.50, alpha: 1)

    static func font(size: CGFloat = size, bold: Bool = false, italic: Bool = false) -> NSFont {
        let name = switch (bold, italic) {
        case (true, true): "Courier-BoldOblique"
        case (true, false): "Courier-Bold"
        case (false, true): "Courier-Oblique"
        case (false, false): "Courier"
        }
        return NSFont(name: name, size: size) ?? .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    static let paragraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = line
        p.maximumLineHeight = line
        return p
    }()

    /// Screen text is slightly "inked" (a thin stroke) so Courier reads like a struck key, not a hairline.
    static var base: [NSAttributedString.Key: Any] { Markup.display(for: [:]) }
}

/// Highlighter inks. In the file, `==texte==` is the lamp's blue and `=={r}texte==` another neon.
enum Neon: Character, CaseIterable, Identifiable {
    case bleu = "b", rouge = "r", orange = "o", jaune = "j", vert = "v", magenta = "m"

    var id: Character { rawValue }
    var name: String {
        switch self {
        case .bleu: "bleu"
        case .rouge: "rouge"
        case .orange: "orange"
        case .jaune: "jaune"
        case .vert: "vert"
        case .magenta: "magenta"
        }
    }
    /// The marker tag after `==`; blue needs none.
    var tag: String { self == .bleu ? "" : "{\(rawValue)}" }
    /// The neon tube: glow and band colour on screen.
    var glow: NSColor {
        switch self {
        case .bleu: NSColor(srgbRed: 0.60, green: 0.73, blue: 1.00, alpha: 1)
        case .rouge: NSColor(srgbRed: 1.00, green: 0.23, blue: 0.33, alpha: 1)
        case .orange: NSColor(srgbRed: 1.00, green: 0.54, blue: 0.17, alpha: 1)
        case .jaune: NSColor(srgbRed: 1.00, green: 0.89, blue: 0.20, alpha: 1)
        case .vert: NSColor(srgbRed: 0.22, green: 1.00, blue: 0.56, alpha: 1)
        case .magenta: NSColor(srgbRed: 1.00, green: 0.25, blue: 0.85, alpha: 1)
        }
    }
    /// The text inside the tube: near white, tinted by the neon.
    var ink: NSColor { NSColor.white.blended(withFraction: 0.18, of: glow) ?? Ink.lit }
    /// The printed highlighter, pale enough for black ink.
    var paper: NSColor { NSColor.white.blended(withFraction: 0.22, of: glow) ?? .white }

    static func from(_ value: Any?) -> Neon? { (value as? String).flatMap(\.first).flatMap(Neon.init(rawValue:)) }
}

/// What the formatting means. The editor holds clean text carrying these; the file holds markup.
extension NSAttributedString.Key {
    static let lueurBold = NSAttributedString.Key("lueur.bold")
    static let lueurItalic = NSAttributedString.Key("lueur.italic")
    static let lueurNeon = NSAttributedString.Key("lueur.neon") // String: the Neon raw value
    static let lueurHeading = NSAttributedString.Key("lueur.heading") // Int: 1 or 2
    static let semantic: [NSAttributedString.Key] = [.lueurBold, .lueurItalic, .lueurNeon, .lueurHeading]
}

/// The file format: `# titre`, `## sous-titre`, `==surligné==`, `=={r}néon==`, `**gras**`, `_italique_`.
/// It is Markdown-compatible and never shown: `parse` turns it into clean text with attributes, `serialize` back.
enum Markup {
    enum Kind { case h1, h2, bold, italic, highlight }
    struct Span { let kind: Kind; let content: NSRange; let markers: [NSRange]; var neon: Neon = .bleu }

    private static let heading = try! NSRegularExpression(pattern: "^(#{1,2})[ \\t]+(\\S.*)$", options: .anchorsMatchLines)
    private static let highlight = try! NSRegularExpression(pattern: "==(?:\\{([a-z])\\})?(?=\\S)(.+?)(?<=\\S)==")
    private static let inline: [(Kind, NSRegularExpression, Int)] = [
        (.bold, try! NSRegularExpression(pattern: "\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*"), 2),
        (.italic, try! NSRegularExpression(pattern: "(?<![\\w_])_(?=\\S)(.+?)(?<=\\S)_(?![\\w_])"), 1),
    ]

    static func spans(in s: NSString, range: NSRange) -> [Span] {
        let str = s as String
        var out: [Span] = []
        for m in heading.matches(in: str, range: range) {
            let content = m.range(at: 2)
            out.append(Span(kind: m.range(at: 1).length == 1 ? .h1 : .h2, content: content,
                            markers: [NSRange(location: m.range.location, length: content.location - m.range.location)]))
        }
        for m in highlight.matches(in: str, range: range) {
            let content = m.range(at: 2)
            let tag = m.range(at: 1)
            let neon = tag.location == NSNotFound ? .bleu : Neon(rawValue: Character(s.substring(with: tag))) ?? .bleu
            out.append(Span(kind: .highlight, content: content,
                            markers: [NSRange(location: m.range.location, length: content.location - m.range.location),
                                      NSRange(location: NSMaxRange(m.range) - 2, length: 2)],
                            neon: neon))
        }
        for (kind, re, n) in inline {
            for m in re.matches(in: str, range: range) {
                out.append(Span(kind: kind, content: m.range(at: 1),
                                markers: [NSRange(location: m.range.location, length: n),
                                          NSRange(location: NSMaxRange(m.range) - n, length: n)]))
            }
        }
        return out
    }

    /// Markup → clean text carrying semantic attributes (no display attributes).
    static func parse(_ markup: String) -> NSMutableAttributedString {
        let out = NSMutableAttributedString(string: markup)
        let s = markup as NSString
        let all = spans(in: s, range: NSRange(location: 0, length: s.length))
        for sp in all {
            switch sp.kind {
            case .h1, .h2: out.addAttribute(.lueurHeading, value: sp.kind == .h1 ? 1 : 2, range: sp.content)
            case .bold: out.addAttribute(.lueurBold, value: true, range: sp.content)
            case .italic: out.addAttribute(.lueurItalic, value: true, range: sp.content)
            case .highlight: out.addAttribute(.lueurNeon, value: String(sp.neon.rawValue), range: sp.content)
            }
        }
        removeMarkers(all, from: out)
        return out
    }

    /// Clean text with semantic attributes → markup. Runs are trimmed of edge spaces so the markup always parses back.
    static func serialize(_ text: NSAttributedString) -> String {
        let s = text.string as NSString
        var out: [String] = []
        s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byParagraphs, .substringNotRequired]) { _, p, _, _ in
            var line = s.substring(with: p)
            guard p.length > 0 else { out.append(line); return }
            // (position in the line, sort order, marker): closings before openings, inner before outer.
            var marks: [(Int, Int, String)] = []
            func runs(_ key: NSAttributedString.Key, open: (Any) -> String, close: String, order: Int) {
                text.enumerateAttribute(key, in: p) { value, r, _ in
                    guard let value else { return }
                    var a = r.location, b = NSMaxRange(r)
                    while a < b, isSpace(s.character(at: a)) { a += 1 }
                    while b > a, isSpace(s.character(at: b - 1)) { b -= 1 }
                    guard a < b else { return }
                    marks.append((a - p.location, 10 + order, open(value)))
                    marks.append((b - p.location, 3 - order, close))
                }
            }
            runs(.lueurNeon, open: { "==" + (Neon.from($0)?.tag ?? "") }, close: "==", order: 0)
            runs(.lueurBold, open: { _ in "**" }, close: "**", order: 1)
            runs(.lueurItalic, open: { _ in "_" }, close: "_", order: 2)
            let ns = NSMutableString(string: line)
            for (pos, _, m) in marks.sorted(by: { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 > $1.1 }) {
                ns.insert(m, at: pos)
            }
            line = ns as String
            if let h = text.attribute(.lueurHeading, at: p.location, effectiveRange: nil) as? Int {
                line = String(repeating: "#", count: h) + " " + line
            }
            out.append(line)
        }
        // enumerateSubstrings skips a final empty paragraph after a trailing newline.
        if s.hasSuffix("\n") { out.append("") }
        return out.joined(separator: "\n")
    }

    /// How semantic attributes look on screen.
    static func display(for semantic: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        let heading = semantic[.lueurHeading] as? Int
        let color = Neon.from(semantic[.lueurNeon])?.ink ?? Ink.paper
        var a = semantic
        a[.font] = Ink.font(size: heading == 1 ? 21 : Ink.size, bold: semantic[.lueurBold] != nil || heading != nil,
                            italic: semantic[.lueurItalic] != nil)
        a[.foregroundColor] = color
        // No stroke to thicken Courier: stroked glyphs are drawn as paths, uncached, and made scrolling stutter.
        a[.strokeColor] = nil
        a[.strokeWidth] = nil
        a[.paragraphStyle] = Ink.paragraph
        return a
    }

    /// Restyles the paragraphs touched by `range` from their semantic attributes. Called on every edit, so it stays local.
    static func style(_ ts: NSTextStorage, range: NSRange) {
        let s = ts.string as NSString
        let loc = min(range.location, s.length)
        let para = s.paragraphRange(for: NSRange(location: loc, length: min(range.length, s.length - loc)))
        guard para.length > 0 else { return }
        // A heading is a whole paragraph: if any of it is a heading, all of it is.
        s.enumerateSubstrings(in: para, options: [.byParagraphs, .substringNotRequired]) { _, p, _, _ in
            guard p.length > 0 else { return }
            var level: Int?
            ts.enumerateAttribute(.lueurHeading, in: p) { v, _, stop in
                if let v = v as? Int { level = v; stop.pointee = true }
            }
            // Touch only what differs: every attribute change widens the edited range, and AppKit then
            // drops the caret at its end — typing mid-paragraph would jump to the next one.
            ts.enumerateAttribute(.lueurHeading, in: p) { v, r, _ in
                if let level, v as? Int != level { ts.addAttribute(.lueurHeading, value: level, range: r) }
                if level == nil, v != nil { ts.removeAttribute(.lueurHeading, range: r) }
            }
        }
        ts.enumerateAttributes(in: para) { attrs, r, _ in
            let semantic = attrs.filter { NSAttributedString.Key.semantic.contains($0.key) }
            let wanted = display(for: semantic)
            if wanted.contains(where: { k, v in !((attrs[k] as AnyObject?)?.isEqual(v) ?? false) }) {
                ts.addAttributes(wanted, range: r)
            }
        }
    }

    /// The printable version: markers removed, black ink, manuscript spacing.
    static func paper(_ text: String, size: CGFloat = 12) -> NSAttributedString {
        let body = NSMutableParagraphStyle()
        body.lineHeightMultiple = 1.35
        body.paragraphSpacing = 4
        let out = NSMutableAttributedString(string: text, attributes: [
            .font: Ink.font(size: size), .foregroundColor: NSColor.black, .paragraphStyle: body])
        let s = text as NSString
        let all = spans(in: s, range: NSRange(location: 0, length: s.length))
        for sp in all {
            switch sp.kind {
            case .h1, .h2:
                let p = NSMutableParagraphStyle()
                p.lineHeightMultiple = 1.2
                p.paragraphSpacingBefore = sp.kind == .h1 ? 6 : 14
                p.paragraphSpacing = 8
                out.addAttribute(.paragraphStyle, value: p, range: s.paragraphRange(for: sp.content))
                out.addAttribute(.font, value: Ink.font(size: sp.kind == .h1 ? size * 1.4 : size * 1.08, bold: true), range: sp.content)
            case .bold, .italic: addTrait(sp.kind, to: out, in: sp.content)
            case .highlight:
                out.addAttribute(.backgroundColor, value: sp.neon.paper, range: sp.content)
            }
        }
        removeMarkers(all, from: out)
        return out
    }

    /// Markdown export: standard `==highlight==` (Obsidian), neon tags dropped.
    static func markdown(_ text: String) -> String { text.replacing(/==\{[a-z]\}/, with: "==") }

    /// Headings and highlights of a document, in editor (clean text) coordinates.
    static func outline(_ markup: String) -> (heads: [(text: String, range: NSRange, level: Int)], marks: [(text: String, range: NSRange, neon: Neon)]) {
        let a = parse(markup)
        let s = a.string as NSString
        var heads: [(String, NSRange, Int)] = []
        var marks: [(String, NSRange, Neon)] = []
        let all = NSRange(location: 0, length: a.length)
        a.enumerateAttribute(.lueurHeading, in: all) { v, r, _ in
            if let v = v as? Int { heads.append((s.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines), r, v)) }
        }
        a.enumerateAttribute(.lueurNeon, in: all) { v, r, _ in
            if let n = Neon.from(v) { marks.append((s.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines), r, n)) }
        }
        return (heads.filter { !$0.0.isEmpty }, marks.filter { !$0.0.isEmpty })
    }

    private nonisolated static func isSpace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0xA0 || c == 0x202F }

    /// Deletes markers back to front, skipping any that would overlap one already removed.
    private static func removeMarkers(_ all: [Span], from out: NSMutableAttributedString) {
        var floor = Int.max
        for m in all.flatMap(\.markers).sorted(by: { $0.location > $1.location }) where NSMaxRange(m) <= floor {
            out.deleteCharacters(in: m)
            floor = m.location
        }
    }

    private static func addTrait(_ kind: Kind, to s: NSMutableAttributedString, in range: NSRange) {
        s.enumerateAttribute(.font, in: range) { value, sub, _ in
            let f = (value as? NSFont) ?? Ink.font()
            s.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: kind == .bold ? .boldFontMask : .italicFontMask), range: sub)
        }
    }

    /// `Lueur --selftest`: the one check that fails if the markup logic breaks.
    static func selfTest() {
        let p = paper("# Titre\nUn ==mot== et **gras** et _ital_.\n## Sous ==a **b== c**").string
        precondition(p == "Titre\nUn mot et gras et ital.\nSous a b c", "paper: \(p)")
        let sp = spans(in: "a ==b== c" as NSString, range: NSRange(location: 0, length: 9))
        precondition(sp.count == 1 && sp[0].kind == .highlight && sp[0].content == NSRange(location: 4, length: 1), "spans")
        precondition(spans(in: "mon_fichier_x" as NSString, range: NSRange(location: 0, length: 13)).isEmpty, "snake_case is not italic")
        let neon = spans(in: "a =={r}rouge== b" as NSString, range: NSRange(location: 0, length: 16))
        precondition(neon.count == 1 && neon[0].neon == .rouge && neon[0].content == NSRange(location: 7, length: 5), "neon span")
        precondition(paper("a =={r}rouge== et ==bleu== b").string == "a rouge et bleu b", "neon paper")
        precondition(markdown("=={m}x== ==y==") == "==x== ==y==", "neon markdown")
        precondition(Doc(text: "\n## Hello ==x==\nsuite").title == "Hello x", "title")
        precondition(Doc(text: "# Un — deux trois\n**quatre**").words == 4, "words")

        // The editor's round trip: markup → clean text → markup.
        for m in ["# Titre\n\nUn =={r}**mot** fort== et _ital_.\n## Sous\nfin\n", "a ==b== c", "", "\n\nx", "=={m}_x_==, **y**"] {
            let a = parse(m)
            precondition(serialize(a) == m, "round trip: \(m.debugDescription) → \(serialize(a).debugDescription)")
        }
        precondition(parse("# Titre\nUn ==mot== ici").string == "Titre\nUn mot ici", "clean text")
        // A selection with spaces at its edges, or across lines, still makes valid markup.
        let edges = NSMutableAttributedString(string: "un mot  ici\nsuite")
        edges.addAttribute(.lueurNeon, value: "r", range: NSRange(location: 2, length: 6))
        edges.addAttribute(.lueurBold, value: true, range: NSRange(location: 7, length: 8))
        let out = serialize(edges)
        precondition(out == "un =={r}mot==  **ici**\n**sui**te", "edges: \(out)")
        precondition(parse(out).string == edges.string, "edges parse back")

        // Spelling: the model's answer becomes word-level suggestions; a rewrite is refused.
        let one = Proofreader.suggestions(original: "Les élèves on rendu leur devoir.", corrected: "Les élèves ont rendu leur devoir.", base: 10)!
        precondition(one.count == 1 && one[0].original == "on" && one[0].replacement == "ont" && one[0].range == NSRange(location: 21, length: 2), "suggestion")
        let split = Proofreader.suggestions(original: "Il ya une raison et le progrès technique a t-il un sens ?", corrected: "Il y a une raison et le progrès technique a-t-il un sens ?", base: 0)!
        precondition(split.map(\.replacement) == ["y a", "a-t-il"], "split \(split.map(\.replacement))")
        precondition(Proofreader.suggestions(original: "Le chat dort sur le canapé du salon.", corrected: "Un félin sommeille sur un sofa dans la pièce.", base: 0) == nil, "rewrite refused")
        precondition(Proofreader.known("quatre") && Proofreader.known("C'est") && !Proofreader.known("quarés"), "invented words dropped")
        precondition(Proofreader.sentences(in: "Une phrase finie. Et une autre ici ! Puis celle qu'on écrit").map(\.0) == ["Une phrase finie.", "Et une autre ici !"], "sentences")
        // Every background noise stays in range (no clipping) and audible.
        for kind in NoiseKind.allCases {
            var c = Channel(seed: 0x9E37_79B9)
            var peak: Float = 0, sum: Float = 0
            let n = 96_000
            for i in 0..<n {
                let v = c.next(kind.rawValue, swell: Float(i) / Float(n))
                peak = max(peak, abs(v)); sum += v * v
            }
            let rms = (sum / Float(n)).squareRoot()
            precondition(peak < 1 && rms > 0.03 && rms < 0.35, "noise \(kind.label): peak \(peak) rms \(rms)")
        }
        // Export path: every format writes a non-empty file.
        let dir = FileManager.default.temporaryDirectory.appending(path: "lueur-selftest")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in ExportFormat.allCases {
            let url = dir.appending(path: "essai.\(f.rawValue)")
            do { try Export.write("# Essai\nUn ==passage== à rendre.\n\n## Partie\nSuite.", as: f, to: url) }
            catch { preconditionFailure("export \(f.rawValue): \(error)") }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            precondition(size > 0, "export \(f.rawValue) is empty")
        }
        print("Lueur selftest ok")
    }
}
