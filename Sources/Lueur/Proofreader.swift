import AppKit
import NaturalLanguage

/// A spelling fix the model proposes, in editor coordinates. Nothing is changed until you accept it.
struct Suggestion: Equatable, Identifiable {
    let id = UUID()
    var range: NSRange
    var original: String
    var replacement: String
    /// From the macOS dictionary as you type (true), or from the model, once a sentence is finished (false).
    var spelling = false
}

/// Spelling suggestions from a small local model (Ollama, `lueur-orthographe`, trained with the
/// ORVECT compression pipeline). It runs on this Mac; nothing leaves it. The model is asked one
/// finished sentence at a time, and every answer is checked by code before it becomes a suggestion.
@Observable final class Proofreader {
    var enabled: Bool = UserDefaults.standard.object(forKey: "proof.enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "proof.enabled") }
    }
    var model: String = UserDefaults.standard.string(forKey: "proof.model") ?? "lueur-orthographe" {
        didSet { UserDefaults.standard.set(model, forKey: "proof.model"); available = nil }
    }
    /// nil while unknown; false when Ollama or the model is missing.
    private(set) var available: Bool?
    /// Sentence → corrected sentence. Sentences are only ever asked once.
    @ObservationIgnored private var cache: [String: String] = [:]

    static let endpoint = URL(string: "http://127.0.0.1:11434")!
    /// Must match the training prompt exactly (tasks/orthographe/build_data.py).
    static let systemPrompt = "Tu corriges l'orthographe d'un texte écrit en français : fautes de frappe, accents, accords, conjugaison, homophones (a/à, et/est, ces/ses…). Ne reformule jamais : garde les mêmes mots, dans le même ordre, avec la même ponctuation, sauf ce qui est faux. Réponds uniquement par le texte corrigé. S'il n'y a aucune faute, recopie-le tel quel."

    /// Is the model installed in Ollama?
    func refresh() async {
        struct Tags: Decodable { struct M: Decodable { let name: String }; let models: [M] }
        do {
            let (data, _) = try await URLSession.shared.data(from: Self.endpoint.appending(path: "api/tags"))
            let names = try JSONDecoder().decode(Tags.self, from: data).models.map(\.name)
            available = names.contains { $0 == model || $0.hasPrefix(model + ":") }
        } catch {
            available = false
        }
    }

    /// The corrected sentence, or nil when the model is unavailable or answered nonsense.
    func correct(_ sentence: String) async -> String? {
        if let hit = cache[sentence] { return hit }
        if available == nil { await refresh() }
        guard enabled, available == true else { return nil }
        struct Message: Codable { let role: String; let content: String }
        struct Request: Encodable {
            let model: String; let stream = false; let messages: [Message]; let options: [String: Double]
        }
        struct Response: Decodable { let message: Message }
        var request = URLRequest(url: Self.endpoint.appending(path: "api/chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.httpBody = try? JSONEncoder().encode(Request(
            model: model,
            messages: [Message(role: "system", content: Self.systemPrompt), Message(role: "user", content: sentence)],
            options: ["temperature": 0, "num_predict": Double(sentence.count * 2 / 3 + 40)]))
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            var answer = try JSONDecoder().decode(Response.self, from: data).message.content
            if let end = answer.range(of: "</think>") { answer = String(answer[end.upperBound...]) }
            answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else { return nil }
            cache[sentence] = answer
            return answer
        } catch {
            available = false
            return nil
        }
    }

    /// Finished sentences of a paragraph (the one being typed is left alone), in paragraph coordinates.
    nonisolated static func sentences(in paragraph: String) -> [(String, NSRange)] {
        let ns = paragraph as NSString
        var out: [(String, NSRange)] = []
        let re = try! NSRegularExpression(pattern: "[^.!?…\\n]+(?:[.!?…]+[»\"]?)", options: [])
        for m in re.matches(in: paragraph, range: NSRange(location: 0, length: ns.length)) {
            var r = m.range
            // trim leading spaces
            while r.length > 0, let c = Unicode.Scalar(ns.character(at: r.location)), CharacterSet.whitespaces.contains(c) {
                r.location += 1; r.length -= 1
            }
            let s = ns.substring(with: r)
            if s.split(separator: " ").count >= 3 { out.append((s, r)) }
        }
        return out
    }

    /// Word-level differences between a sentence and its correction, as replacements in the original
    /// (offset by `base`). Nil when the model changed too much: it rewrote instead of correcting.
    nonisolated static func suggestions(original: String, corrected: String, base: Int) -> [Suggestion]? {
        let a = tokens(original), b = tokens(corrected)
        let n = a.count, m = b.count
        guard n > 0, m > 0, n < 200, m < 200 else { return nil }
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = a[i].0 == b[j].0 ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        let ns = original as NSString
        var out: [Suggestion] = []
        var removed: [Int] = [], inserted: [String] = []
        var changedTokens = 0
        func flush(next: Int) {
            defer { removed = []; inserted = [] }
            guard !removed.isEmpty || !inserted.isEmpty else { return }
            changedTokens += max(removed.count, inserted.count)
            var range: NSRange, replacement = inserted.joined(separator: " ")
            if let first = removed.first, let last = removed.last {
                range = NSUnionRange(a[first].1, a[last].1)
            } else if next > 0 {          // a pure insertion: attach it to the word before
                range = a[next - 1].1
                replacement = a[next - 1].0 + " " + replacement
            } else {                      // at the very start: attach it to the first word
                range = a[0].1
                replacement = replacement + " " + a[0].0
            }
            out.append(Suggestion(range: NSRange(location: range.location + base, length: range.length),
                                  original: ns.substring(with: range), replacement: replacement))
        }
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, a[i].0 == b[j].0 { flush(next: i); i += 1; j += 1 }
            else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] { inserted.append(b[j].0); j += 1 }
            else { removed.append(i); i += 1 }
        }
        flush(next: i)
        // A corrector changes a few words; more than a third means the model rewrote the sentence.
        guard changedTokens <= max(3, n / 3) else { return nil }
        return out.filter { $0.original != $0.replacement }
    }

    /// "fr" or "en", from the paragraph, or from the whole document when the paragraph is too short to tell.
    static func language(of paragraph: String, document: String) -> String {
        let r = NLLanguageRecognizer()
        r.languageConstraints = [.french, .english]
        r.processString(paragraph.split(separator: " ").count >= 4 ? paragraph : String(document.prefix(3000)))
        return r.dominantLanguage == .english ? "en" : "fr"
    }

    /// Words the dictionary of that language doesn't know, each with its first guess (paragraph coordinates).
    /// The word ending at `skipEnd` is the one being typed: it waits until it's finished.
    static func misspelled(in paragraph: String, language: String, skipEnd: Int) -> [(NSRange, String, String)] {
        let sc = NSSpellChecker.shared, ns = paragraph as NSString
        var out: [(NSRange, String, String)] = [], at = 0
        while at < ns.length {
            let r = sc.checkSpelling(of: paragraph, startingAt: at, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
            guard r.location != NSNotFound, r.length > 0 else { break }
            at = NSMaxRange(r)
            if NSMaxRange(r) == skipEnd { continue }
            if let guess = sc.guesses(forWordRange: r, in: paragraph, language: language, inSpellDocumentWithTag: 0)?.first {
                out.append((r, ns.substring(with: r), guess))
            }
        }
        return out
    }

    /// The model sometimes invents a word (« quarés », « l'artimite »). A fix whose words the macOS
    /// dictionary doesn't know is dropped: better to miss a mistake than to underline a right word.
    static func known(_ words: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: words, startingAt: 0, language: "fr", wrap: false,
                                            inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }

    private nonisolated static func tokens(_ s: String) -> [(String, NSRange)] {
        let ns = s as NSString
        return try! NSRegularExpression(pattern: "\\S+").matches(in: s, range: NSRange(location: 0, length: ns.length))
            .map { (ns.substring(with: $0.range), $0.range) }
    }
}
