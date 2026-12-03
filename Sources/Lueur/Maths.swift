import SwiftUI
import AppKit

// MARK: Reader

/// Reads a hand-drawn formula with a small local vision model (qwen3-vl:2b, the copy Ollama already
/// downloaded). Ollama itself takes ~3 s per image (it forces 1024 image tokens), so Lueur starts the
/// llama-server that ships inside Ollama.app with ~290 tokens per image: about 0.2 s per reading.
/// Nothing leaves the Mac.
@Observable final class MathReader {
    enum Status: Equatable { case idle, starting, reading, missing(String) }
    private(set) var status = Status.idle

    @ObservationIgnored private var server: Process?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    static let port = 8091
    static let server = URL(fileURLWithPath: "/Applications/Ollama.app/Contents/Resources/llama-server")
    /// Asking for LaTeX makes this model think aloud (21/36 right). Naming the usual variables keeps a finger-drawn
    /// x from being read as f or √ (36/36 on fonts, and the real finger drawing x/y = √x). It answers in LaTeX
    /// or plain text; the preview and `linear` read either.
    static let prompt = "Recopie cette formule mathématique écrite au doigt en une ligne. Les lettres sont des variables (x, y, z, a, b, n…), un x est souvent écrit comme deux arcs dos à dos. Réponds uniquement par la formule."

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.server?.terminate() }
        }
    }

    /// The model file Ollama stored for qwen3-vl:2b (weights and vision projector in one blob).
    static func modelBlob() -> URL? {
        let models = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ollama/models")
        struct Manifest: Decodable { struct Layer: Decodable { let mediaType: String; let digest: String }; let layers: [Layer] }
        guard let data = try? Data(contentsOf: models.appending(path: "manifests/registry.ollama.ai/library/qwen3-vl/2b")),
              let m = try? JSONDecoder().decode(Manifest.self, from: data),
              let digest = m.layers.first(where: { $0.mediaType == "application/vnd.ollama.image.model" })?.digest
        else { return nil }
        let blob = models.appending(path: "blobs/" + digest.replacingOccurrences(of: ":", with: "-"))
        return FileManager.default.fileExists(atPath: blob.path) ? blob : nil
    }

    private func healthy() async -> Bool {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(Self.port)/health")!)
        r.timeoutInterval = 0.5
        guard let (data, _) = try? await URLSession.shared.data(for: r) else { return false }
        return String(decoding: data, as: UTF8.self).contains("ok")
    }

    /// Starts the server if it isn't running. Called when the pad opens, so it's warm by the first stroke.
    func warmUp() {
        guard server?.isRunning != true, status != .starting else { return }
        guard FileManager.default.isExecutableFile(atPath: Self.server.path) else { status = .missing("Ollama n'est pas installé"); return }
        guard let blob = Self.modelBlob() else { status = .missing("modèle absent : ollama pull qwen3-vl:2b"); return }
        status = .starting
        Task {
            if await healthy() { status = .idle; return }
            let p = Process()
            p.executableURL = Self.server
            p.arguments = ["--model", blob.path, "--mmproj", blob.path, "--port", "\(Self.port)", "--host", "127.0.0.1",
                           "-c", "4096", "-np", "1", "-ngl", "99", "--jinja",
                           "--image-min-tokens", "64", "--image-max-tokens", "256"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { status = .missing("le moteur ne démarre pas"); return }
            server = p
            for _ in 0..<120 {
                if await healthy() { status = .idle; return }
                guard p.isRunning else { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            status = .missing("le moteur ne répond pas")
        }
    }

    /// Reads the drawing; a newer call cancels the one still waiting. `done` gets the model's answer as is (often LaTeX).
    func read(_ png: Data, done: @escaping (String) -> Void) {
        inFlight?.cancel()
        guard status == .idle || status == .reading else { return }
        status = .reading
        inFlight = Task {
            defer { if !Task.isCancelled { status = .idle } }
            struct Body: Encodable {
                struct Part: Encodable {
                    let type: String; var text: String?; var image_url: [String: String]?
                }
                struct Message: Encodable { let role: String; let content: [Part] }
                let temperature = 0, max_tokens = 48
                let messages: [Message]
            }
            let body = Body(messages: [
                .init(role: "user", content: [.init(type: "image_url", image_url: ["url": "data:image/png;base64," + png.base64EncodedString()]),
                                              .init(type: "text", text: Self.prompt)]),
                // An empty reasoning block: the model writes the formula at once instead of thinking ~6 s first.
                .init(role: "assistant", content: [.init(type: "text", text: "<think>\n\n</think>\n\n")]),
            ])
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(Self.port)/v1/chat/completions")!)
            r.httpMethod = "POST"
            r.timeoutInterval = 10
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONEncoder().encode(body)
            struct Reply: Decodable { struct C: Decodable { struct M: Decodable { let content: String }; let message: M }; let choices: [C] }
            guard let (data, _) = try? await URLSession.shared.data(for: r), !Task.isCancelled,
                  let reply = try? JSONDecoder().decode(Reply.self, from: data), let raw = reply.choices.first?.message.content
            else { return }
            done(raw)
        }
    }

    /// The model answers in LaTeX or in text: always hand back one plain line (x/2, (x+1)/2 = y², √(x+4)).
    nonisolated static func linear(_ raw: String) -> String {
        var s = raw.components(separatedBy: "</think>").last ?? raw
        s = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "$`"))
        for (a, b) in [("\\left", ""), ("\\right", ""), ("\\cdot", "·"), ("\\times", "×"), ("\\div", "÷"), ("\\pm", "±"),
                       ("\\leq", "≤"), ("\\geq", "≥"), ("\\neq", "≠"), ("\\pi", "π"), ("\\infty", "∞"), ("\\,", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        // A side that is more than one symbol keeps its parentheses: \frac{x+1}{2} → (x+1)/2.
        func wrap(_ t: String) -> String { t.count == 1 || t.allSatisfy(\.isNumber) ? t : "(\(t))" }
        let frac = try! NSRegularExpression(pattern: #"\\frac\{([^{}]*)\}\{([^{}]*)\}"#)
        let sqrt = try! NSRegularExpression(pattern: #"\\sqrt\{([^{}]*)\}"#)
        for _ in 0..<4 {
            let ns = s as NSString
            if let m = frac.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
                s = ns.replacingCharacters(in: m.range, with: wrap(ns.substring(with: m.range(at: 1))) + "/" + wrap(ns.substring(with: m.range(at: 2))))
            } else if let m = sqrt.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1))
                s = ns.replacingCharacters(in: m.range, with: "√" + (inner.hasPrefix("(") ? inner : "(\(inner))"))
            } else { break }
        }
        let sup: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "n": "ⁿ"]
        let pow = try! NSRegularExpression(pattern: #"\^\{?([0-9n]+)\}?"#)
        while let m = pow.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
            let ns = s as NSString
            s = ns.replacingCharacters(in: m.range, with: String(ns.substring(with: m.range(at: 1)).compactMap { sup[$0] }))
        }
        s = s.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: " - ", with: " − ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func selfTest() {
        precondition(linear("<think>\n\n</think>\n\n$\\frac{x+1}{2}=y^{2}$") == "(x+1)/2=y²", linear("$\\frac{x+1}{2}=y^{2}$"))
        precondition(linear("$\\frac{x}{2}$") == "x/2")
        precondition(linear("$\\sqrt{x + 4}$") == "√(x + 4)")
        precondition(linear("y = 2x - 1") == "y = 2x − 1")
        precondition(linear("\\frac{1}{x} + \\frac{1}{y}") == "1/x + 1/y")
        precondition(linear("a^2 + b^2 = c^2") == "a² + b² = c²")
    }
}

// MARK: Pad

/// Where the finger draws. While it's open the pointer is frozen over it and every one-finger touch on
/// the trackpad is a stroke, mapped absolutely (trackpad corner = pad corner).
final class TrackpadPad: NSView {
    var strokes: [[CGPoint]] = [] { didSet { needsDisplay = true } }
    var onStroke: (() -> Void)?
    var onKey: ((NSEvent) -> Bool)?
    private var current: [CGPoint]?
    private var finger: NSObject?

    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        guard let window else { return }
        window.makeFirstResponder(self)
        // SwiftUI's hosting view takes the touches before this view sees them, so read them straight
        // from the window's event stream instead of waiting for touchesBegan.
        window.contentView?.allowedTouchTypes = [.indirect]
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.gesture, .beginGesture, .endGesture, .pressure, .magnify, .rotate]) { [weak self] e in
            self?.track(e)
            return e
        }
    }

    private func point(_ t: NSTouch) -> CGPoint {
        CGPoint(x: t.normalizedPosition.x * bounds.width, y: t.normalizedPosition.y * bounds.height)
    }

    /// One finger down: a stroke grows with it. It ends when the finger lifts; a second finger cancels it.
    private func track(_ e: NSEvent) {
        let touching = e.touches(matching: .touching, in: nil)
        if touching.count > 1 {
            if current != nil { current = nil; finger = nil; needsDisplay = true }
            return
        }
        guard let t = touching.first else { if current != nil { finish() }; return }
        let id = t.identity as? NSObject
        if let finger, id?.isEqual(finger) == true {
            let p = point(t)
            if p != current?.last { current?.append(p); needsDisplay = true }
        } else {
            if current != nil { finish() }
            finger = id
            current = [point(t)]
            needsDisplay = true
        }
    }

    private func finish() {
        defer { current = nil; finger = nil }
        // A tap is not a stroke, unless it's a dot (the point of an i, a decimal point): keep short ones too.
        guard let s = current, !s.isEmpty else { return }
        strokes.append(s.count == 1 ? [s[0], CGPoint(x: s[0].x + 0.5, y: s[0].y + 0.5)] : s)
        onStroke?()
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
    // The physical click is part of drawing, not a command.
    override func mouseDown(with event: NSEvent) {}

    private static func path(_ s: [CGPoint]) -> NSBezierPath {
        let p = NSBezierPath()
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        guard let first = s.first else { return p }
        p.move(to: first)
        // Midpoint smoothing: quadratic through each sample, so 60 Hz samples read as a pen line.
        for i in 1..<max(1, s.count) {
            let mid = CGPoint(x: (s[i - 1].x + s[i].x) / 2, y: (s[i - 1].y + s[i].y) / 2)
            p.curve(to: mid, controlPoint1: s[i - 1], controlPoint2: s[i - 1])
        }
        if let last = s.last { p.line(to: last) }
        return p
    }

    override func draw(_ dirtyRect: NSRect) {
        Ink.lit.setStroke()
        for s in strokes + (current.map { [$0] } ?? []) {
            let p = Self.path(s)
            p.lineWidth = 3.2
            p.stroke()
        }
    }

    /// Black on white, cropped to the ink with a margin, the way the model was tested.
    func png() -> Data? {
        let pts = strokes.flatMap { $0 }
        guard !pts.isEmpty else { return nil }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        var box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        box = box.insetBy(dx: -max(24, box.height * 0.25), dy: -max(24, box.height * 0.25))
        let scale = min(2, 560 / max(box.width, box.height))
        let size = NSSize(width: (box.width * scale).rounded(), height: (box.height * scale).rounded())
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.white.setFill()
            NSRect(origin: .zero, size: size).fill()
            NSColor.black.setStroke()
            let t = AffineTransform(translationByX: -box.minX, byY: -box.minY)
            for s in self.strokes {
                let p = Self.path(s)
                p.transform(using: t)
                p.transform(using: AffineTransform(scale: scale))
                p.lineWidth = 5
                p.stroke()
            }
            return true
        }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

struct PadHost: NSViewRepresentable {
    let pad: TrackpadPad
    func makeNSView(context: Context) -> TrackpadPad { pad }
    func updateNSView(_ nsView: TrackpadPad, context: Context) {}
}

/// While the pad is open the pointer doesn't move: it's parked on the pad (touches go to the view under
/// it) and the trackpad only draws. Let go whenever Lueur isn't the active app, so other apps keep a mouse.
enum Pointer {
    private static var held = false

    static func hold(over window: NSWindow?) {
        guard !held, let window else { return }
        held = true
        let mid = NSPoint(x: window.frame.midX, y: window.frame.midY)
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: mid.x, y: top - mid.y))
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
    }

    static func release() {
        guard held else { return }
        held = false
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
    }
}

/// ⌥⌘M: draw a formula with a finger on the trackpad; it's read after every stroke.
/// Return writes it at the caret, ⌫ takes back the last stroke, Esc closes.
struct MathPadView: View {
    @Bindable var state: AppState
    let reader: MathReader
    @State private var pad = TrackpadPad(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
    @State private var raw = ""
    private var formula: String { raw.isEmpty ? "" : MathReader.linear(raw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 20) {
                PadHost(pad: pad)
                    .frame(width: 480, height: 300)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.025)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hairline))
                reading
                    .frame(width: 300, height: 300)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.25)))
            }
            Text("↩ écrire dans le devoir   ⌫ effacer le dernier trait   Esc annuler")
                .font(.type(12)).foregroundStyle(Color.paper.opacity(0.5))
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 0.05, green: 0.055, blue: 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.09)))
        .shadow(color: .black.opacity(0.65), radius: 40, y: 22)
        .onAppear {
            reader.warmUp()
            pad.onStroke = { read() }
            pad.onKey = { key($0) }
        }
    }

    /// Right of the pad: the formula typeset, and below it the line Return will write.
    private var reading: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if formula.isEmpty {
                Text(placeholder).font(.type(13)).foregroundStyle(Color.paper.opacity(0.45))
                    .multilineTextAlignment(.center).padding(.horizontal, 24)
            } else {
                MathFormula(nodes: TeX.parse(raw), size: raw.count > 40 ? 22 : 32)
                    .foregroundStyle(Color.lampHi)
                    .frame(maxWidth: 270)
                    .scaledToFit()
                Text(formula).font(.type(12)).foregroundStyle(Color.paper.opacity(0.5))
                    .lineLimit(1).truncationMode(.middle).padding(.horizontal, 16)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Circle().fill(Color.lampHi).frame(width: 6, height: 6).padding(12)
                .opacity(reader.status == .reading || reader.status == .starting ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: reader.status)
        }
    }

    private var placeholder: String {
        switch reader.status {
        case .missing(let why): why
        case .starting: "réveil du modèle…"
        default: "dessine la formule sur le trackpad"
        }
    }

    private func read() {
        guard let png = pad.png() else { raw = ""; return }
        reader.read(png) { raw = $0 }
    }

    private func key(_ e: NSEvent) -> Bool {
        let cmd = e.modifierFlags.contains(.command)
        switch e.keyCode {
        case 36, 76:  // Return, Enter
            state.closeMath(insert: formula)
        case 53:      // Esc
            state.closeMath(insert: nil)
        case 51 where !pad.strokes.isEmpty, 6 where cmd && !pad.strokes.isEmpty:  // ⌫, ⌘Z
            pad.strokes.removeLast()
            read()
        default:
            return false
        }
        return true
    }
}

// MARK: Typeset preview

/// The small piece of LaTeX the model writes, as a tree: \\frac, \\sqrt, ^, _, symbols, plain text.
indirect enum TeX {
    case text(String), group([TeX]), frac([TeX], [TeX]), sqrt([TeX]), sup([TeX]), sub([TeX])

    static let symbols = ["cdot": "·", "times": "×", "div": "÷", "pm": "±", "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥",
                          "neq": "≠", "approx": "≈", "infty": "∞", "pi": "π", "alpha": "α", "beta": "β", "theta": "θ",
                          "lambda": "λ", "Delta": "Δ", "delta": "δ", "sum": "∑", "int": "∫", "to": "→"]

    static func parse(_ raw: String) -> [TeX] {
        var s = raw.components(separatedBy: "</think>").last ?? raw
        s = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "$`"))
        var i = s.startIndex
        return sequence(s, &i)
    }

    private static func sequence(_ s: String, _ i: inout String.Index) -> [TeX] {
        var out: [TeX] = []
        while i < s.endIndex, s[i] != "}" {
            if let a = atom(s, &i) { out.append(a) }
        }
        return plain(out)
    }

    /// Plain-text answers typeset too: (x+1)/2 becomes a stacked fraction, √(x+4) a radical with its roof.
    private static func plain(_ n: [TeX]) -> [TeX] {
        func isText(_ t: TeX, _ c: String) -> Bool { if case .text(c) = t { return true }; return false }
        func operand(_ t: TeX) -> Bool {
            guard case .text(let c) = t else { return true }
            return c.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || "⁰¹²³⁴⁵⁶⁷⁸⁹ⁿ".contains($0) }
        }
        /// Index range of the operand ending at `end` (inclusive): a (…) run, or letters and digits.
        func back(_ a: [TeX], _ end: Int) -> (Range<Int>, [TeX]) {
            if isText(a[end], ")") {
                var depth = 0, j = end
                while j >= 0 { if isText(a[j], ")") { depth += 1 } else if isText(a[j], "(") { depth -= 1; if depth == 0 { break } }; j -= 1 }
                if j >= 0 { return (j..<end + 1, Array(a[j + 1..<end])) }
            }
            var j = end
            while j > 0, operand(a[j - 1]) { j -= 1 }
            return (j..<end + 1, Array(a[j...end]))
        }
        func forward(_ a: [TeX], _ start: Int) -> (Int, [TeX]) {
            if isText(a[start], "(") {
                var depth = 0, j = start
                while j < a.count { if isText(a[j], "(") { depth += 1 } else if isText(a[j], ")") { depth -= 1; if depth == 0 { break } }; j += 1 }
                if j < a.count { return (j + 1, Array(a[start + 1..<j])) }
            }
            var j = start
            while j < a.count, operand(a[j]) { j += 1 }
            return (max(j, start + 1), Array(a[start..<max(j, start + 1)]))
        }
        var out: [TeX] = [], i = 0
        while i < n.count {
            if isText(n[i], "√"), i + 1 < n.count {
                let (next, inner) = forward(n, i + 1)
                out.append(.sqrt(plain(inner))); i = next; continue
            }
            if isText(n[i], "/"), let last = out.indices.last, i + 1 < n.count, !isText(n[i + 1], " ") {
                let (range, num) = back(out, last)
                let (next, den) = forward(n, i + 1)
                out.removeSubrange(range)
                out.append(.frac(plain(num), plain(den))); i = next; continue
            }
            out.append(n[i]); i += 1
        }
        return out
    }

    private static func group(_ s: String, _ i: inout String.Index) -> [TeX] {
        while i < s.endIndex, s[i] == " " { i = s.index(after: i) }
        guard i < s.endIndex else { return [] }
        if s[i] == "{" {
            i = s.index(after: i)
            let g = sequence(s, &i)
            if i < s.endIndex { i = s.index(after: i) }  // }
            return g
        }
        return atom(s, &i).map { [$0] } ?? []
    }

    private static func atom(_ s: String, _ i: inout String.Index) -> TeX? {
        let c = s[i]
        i = s.index(after: i)
        switch c {
        case "{": let g = sequence(s, &i); if i < s.endIndex { i = s.index(after: i) }; return .group(g)
        case "^": return .sup(group(s, &i))
        case "_": return .sub(group(s, &i))
        case "\\":
            var name = ""
            while i < s.endIndex, s[i].isLetter { name.append(s[i]); i = s.index(after: i) }
            switch name {
            case "frac", "dfrac", "tfrac": return .frac(group(s, &i), group(s, &i))
            case "sqrt": return .sqrt(group(s, &i))
            case "left", "right", "": return nil
            default: return .text(symbols[name] ?? name)
            }
        case "-": return .text("−")
        case "*": return .text("·")
        default: return .text(String(c))
        }
    }
}

/// Draws the tree: stacked fractions with a bar, a radical with its roof, raised exponents.
struct MathFormula: View {
    let nodes: [TeX]
    let size: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: size * 0.04) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { _, n in node(n) }
        }
        .fixedSize()
    }

    @ViewBuilder private func node(_ n: TeX) -> some View {
        switch n {
        case .text(let t) where t == " ":
            EmptyView()  // spacing comes from the operators, whatever the model typed
        case .text(let t):
            Text(t).font(.custom(t.first?.isLetter == true ? "STIXTwoText-Italic" : "STIXTwoText", size: size))
                .padding(.horizontal, "=+−×÷·<>≤≥≠≈±→".contains(t) ? size * 0.16 : 0)
        case .group(let a):
            MathFormula(nodes: a, size: size)
        case .frac(let a, let b):
            VStack(spacing: size * 0.08) {
                MathFormula(nodes: a, size: size * 0.82)
                Rectangle().frame(height: max(1, size * 0.045))
                MathFormula(nodes: b, size: size * 0.82)
            }
            .fixedSize()
            .padding(.horizontal, size * 0.08)
        case .sqrt(let a):
            HStack(alignment: .bottom, spacing: 0) {
                Text("√").font(.custom("STIXTwoText", size: size * 1.15))
                MathFormula(nodes: a, size: size)
                    .padding(.top, size * 0.12)
                    .overlay(alignment: .top) { Rectangle().frame(height: max(1, size * 0.045)) }
            }
        case .sup(let a):
            MathFormula(nodes: a, size: size * 0.6).padding(.bottom, size * 0.75)
        case .sub(let a):
            MathFormula(nodes: a, size: size * 0.6).padding(.top, size * 0.55)
        }
    }
}
