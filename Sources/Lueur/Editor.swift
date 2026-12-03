import SwiftUI
import AppKit

/// The paper. In typewriter mode the caret line is pinned to the rail and the text scrolls under the lamp.
final class PaperTextView: NSTextView {
    var typewriter = true
    var onKey: (() -> Void)?
    var onEscape: (() -> Bool)?
    /// Every key press, before it types (the typewriter sounds).
    var onPress: ((NSEvent) -> Void)?
    /// Asks for the formatting bar over the current selection.
    var onSelectionBar: (() -> Void)?
    /// A plain click put the caret here (used to open a spelling suggestion under the word).
    var onCaretClick: ((Int) -> Void)?
    /// Return while a spelling suggestion is open accepts it; returns true when handled.
    var onReturn: (() -> Bool)?

    /// Two-finger click (or ctrl-click) on a selection opens the formatting bar instead of the menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard selectedRange().length > 0, let onSelectionBar else { return super.menu(for: event) }
        onSelectionBar()
        return nil
    }

    /// Double-click selects a word, as usual, and offers the bar for it.
    private var firstClick: Int?
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event) // tracks until mouse up
        // The first click already carried the page, so the second lands elsewhere: select the word clicked first.
        if event.clickCount == 2, let first = firstClick {
            setSelectedRange(selectionRange(forProposedRange: NSRange(location: first, length: 0), granularity: .selectByWord))
        }
        if event.clickCount >= 2, selectedRange().length > 0 { onSelectionBar?() }
        else if event.clickCount == 1, selectedRange().length == 0 { firstClick = selectedRange().location; onCaretClick?(selectedRange().location) }
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        if !typewriter { super.scrollRangeToVisible(range) }
    }

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        onPress?(event)
        if event.keyCode == 36, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty, onReturn?() == true { return }
        onKey?()
        super.keyDown(with: event)
    }

    /// Replaces a range as one undoable edit (used to accept a spelling suggestion).
    func replace(_ range: NSRange, with text: String) {
        guard let ts = textStorage, NSMaxRange(range) <= ts.length, shouldChangeText(in: range, replacementString: text) else { return }
        ts.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    /// A short typewriter caret on the glyph band, not the full 34pt line fragment.
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        // Sit on the actual baseline: line height multiple and paragraph spacing make the fragment taller than the glyphs.
        var r = NSRect(x: rect.minX, y: rect.maxY - 24, width: rect.width, height: 20) // AppKit only erases its own width
        let s = string as NSString, loc = min(selectedRange().location, s.length)
        if let lm = layoutManager, s.length > 0, !(loc == s.length && s.character(at: loc - 1) == 0x0A) {
            let g = lm.glyphIndexForCharacter(at: loc == s.length ? loc - 1 : loc)
            let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            let baseline = line.minY + lm.location(forGlyphAt: g).y + textContainerOrigin.y
            let font = (typingAttributes[.font] as? NSFont) ?? Ink.font()
            r = NSRect(x: rect.minX, y: (baseline - font.ascender).rounded(), width: rect.width, height: (font.ascender - font.descender).rounded())
        }
        super.drawInsertionPoint(in: r, color: color, turnedOn: flag)
    }

    /// Esc closes whatever is open instead of popping the completion list.
    override func cancelOperation(_ sender: Any?) { _ = onEscape?() }

    // MARK: Clipboard: plain text in and out (no white-on-black rich text leaking into other apps)

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    override func copy(_ sender: Any?) {
        let r = selectedRange()
        guard r.length > 0 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((string as NSString).substring(with: r), forType: .string)
    }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copy(sender)
        delete(sender)
    }

    // MARK: Formatting (attributes, undoable; nothing is ever shown as markup)

    /// Bold or italic: on a selection, toggles it; at the caret, toggles it for what you type next.
    func toggle(_ key: NSAttributedString.Key) {
        let r = selectedRange()
        guard r.length > 0 else { return retype { $0[key] = $0[key] == nil ? true : nil } }
        let on = covers(key, r) { _ in true }
        change(r) { on ? $0.removeAttribute(key, range: r) : $0.addAttribute(key, value: true, range: r) }
    }

    /// Highlights the selection in a neon. The same neon again (or nil) removes it, another recolours it.
    /// At the caret, it acts on the highlight under the caret, or on what you type next.
    func highlight(_ neon: Neon?) {
        var r = selectedRange()
        if r.length == 0, let ts = textStorage, ts.length > 0 {
            // The caret touches a highlight from either side.
            for at in [r.location, r.location - 1] where at >= 0 && at < ts.length {
                var run = NSRange()
                if Neon.from(ts.attribute(.lueurNeon, at: at, longestEffectiveRange: &run, in: NSRange(location: 0, length: ts.length))) != nil {
                    r = run
                    break
                }
            }
        }
        guard r.length > 0 else {
            return retype { $0[.lueurNeon] = neon.map { String($0.rawValue) } }
        }
        let same = neon.map { n in covers(.lueurNeon, r) { Neon.from($0) == n } } ?? true
        change(r) { ts in
            if same { ts.removeAttribute(.lueurNeon, range: r) } else { ts.addAttribute(.lueurNeon, value: String(neon!.rawValue), range: r) }
        }
    }

    /// Toggles a heading on the paragraph(s) of the selection.
    func heading(_ level: Int) {
        let s = string as NSString
        var p = s.paragraphRange(for: selectedRange())
        if p.length > 0, s.character(at: NSMaxRange(p) - 1) == 0x0A { p.length -= 1 }
        guard p.length > 0, let ts = textStorage else {
            return retype { $0[.lueurHeading] = ($0[.lueurHeading] as? Int) == level ? nil : level }
        }
        let current = ts.attribute(.lueurHeading, at: p.location, effectiveRange: nil) as? Int
        change(p) { current == level ? $0.removeAttribute(.lueurHeading, range: p) : $0.addAttribute(.lueurHeading, value: level, range: p) }
    }

    /// Typing `#` or `##` then a space at the start of a line makes a heading (and the signs vanish), like Notion.
    func headingShortcut(typing text: String, at range: NSRange) -> Bool {
        guard text == " ", range.length == 0 else { return false }
        let s = string as NSString
        let start = s.paragraphRange(for: NSRange(location: range.location, length: 0)).location
        let prefix = s.substring(with: NSRange(location: start, length: range.location - start))
        guard prefix == "#" || prefix == "##" else { return false }
        Task { @MainActor in
            let marks = NSRange(location: start, length: prefix.count)
            guard self.shouldChangeText(in: marks, replacementString: "") else { return }
            self.textStorage?.replaceCharacters(in: marks, with: "")
            self.didChangeText()
            self.setSelectedRange(NSRange(location: start, length: 0))
            self.heading(prefix.count)
        }
        return true
    }

    /// Clears formatting from what is typed after a new line (a new paragraph starts plain).
    func plainTyping() { typingAttributes = Ink.base }

    private func retype(_ edit: (inout [NSAttributedString.Key: Any]) -> Void) {
        var semantic = typingAttributes.filter { NSAttributedString.Key.semantic.contains($0.key) }
        edit(&semantic)
        typingAttributes = Markup.display(for: semantic)
    }

    private func covers(_ key: NSAttributedString.Key, _ r: NSRange, where test: (Any) -> Bool) -> Bool {
        var all = true
        textStorage?.enumerateAttribute(key, in: r) { v, _, stop in
            if v == nil || !test(v!) { all = false; stop.pointee = true }
        }
        return all
    }

    private func change(_ r: NSRange, _ body: (NSTextStorage) -> Void) {
        guard let ts = textStorage, shouldChangeText(in: r, replacementString: nil) else { return }
        ts.beginEditing()
        body(ts)
        Markup.style(ts, range: r)
        ts.endEditing()
        didChangeText()
    }

    /// Selects a range and glides it to the upper third of the window (used by the outline).
    func reveal(_ r: NSRange) {
        setSelectedRange(r)
        window?.makeFirstResponder(self)
        guard let lm = layoutManager, let tc = textContainer, let sv = enclosingScrollView else { return }
        let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: tc)
        let clip = sv.contentView
        let y = max(0, rect.midY + textContainerOrigin.y - clip.bounds.height * 0.35)
        Glide.run(clip, to: y, duration: 0.35)
        sv.reflectScrolledClipView(clip)
    }

    /// The insertion point's line fragment, in view coordinates.
    func caretRect() -> NSRect {
        guard let lm = layoutManager, let tc = textContainer else { return .zero }
        let s = string as NSString
        let loc = min(selectedRange().location, s.length)
        var r: NSRect
        if s.length == 0 || (loc == s.length && s.character(at: s.length - 1) == 0x0A) {
            lm.ensureLayout(for: tc)
            let extra = lm.extraLineFragmentRect
            let y = extra.height > 0 ? extra.minY : lm.usedRect(for: tc).maxY
            r = NSRect(x: extra.minX + tc.lineFragmentPadding, y: y, width: 1, height: extra.height > 0 ? extra.height : Ink.line)
        } else if loc == s.length {
            let g = lm.glyphIndexForCharacter(at: loc - 1)
            let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            let glyph = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
            r = NSRect(x: glyph.maxX, y: line.minY, width: 1, height: line.height)
        } else {
            let g = lm.glyphIndexForCharacter(at: loc)
            let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            r = NSRect(x: line.minX + lm.location(forGlyphAt: g).x, y: line.minY, width: 1, height: line.height)
        }
        return r.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}

struct Editor: NSViewRepresentable {
    let state: AppState
    let docID: UUID?
    let level: LightLevel
    let spellcheck: Bool

    func makeCoordinator() -> EditorCoordinator { EditorCoordinator(state: state) }

    func makeNSView(context: Context) -> NSScrollView {
        let frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let tv = PaperTextView(usingTextLayoutManager: false) // TextKit 1: glyph geometry drives the lamp.
        tv.frame = frame
        tv.isRichText = true // formatting lives in attributes; paste and copy stay plain text
        tv.usesFontPanel = false
        tv.usesRuler = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.drawsBackground = true
        tv.backgroundColor = .black
        tv.insertionPointColor = Ink.lamp
        tv.selectedTextAttributes = [.backgroundColor: Ink.lamp.withAlphaComponent(0.26), .foregroundColor: Ink.lit]
        tv.typingAttributes = Ink.base
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.setAccessibilityLabel("Devoir")

        let sv = NSScrollView(frame: frame)
        sv.documentView = tv
        sv.drawsBackground = true
        sv.backgroundColor = .black
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.scrollerStyle = .overlay
        sv.scrollerKnobStyle = .light
        sv.automaticallyAdjustsContentInsets = false
        sv.contentInsets = NSEdgeInsetsZero

        let c = context.coordinator
        tv.delegate = c
        tv.textStorage?.delegate = c
        tv.onKey = { [weak state] in if state?.typing == false { state?.typing = true } }
        tv.onEscape = { [weak state] in state?.closeOverlays() ?? false }
        tv.onPress = { [weak state] e in if let s = Typewriter.stroke(for: e) { state?.typewriter.play(s) } }
        tv.onSelectionBar = { [weak c] in c?.showSelectionBar() }
        tv.onCaretClick = { [weak c] at in c?.openSuggestion(at: at); c?.carryClick(at: at) }
        tv.onReturn = { [weak c] in c?.acceptOpenSuggestion() ?? false }
        c.attach(sv, tv)
        state.editor = tv
        state.proofing = c
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        let c = context.coordinator
        c.text?.isContinuousSpellCheckingEnabled = spellcheck
        c.setLevel(level)
        if c.docID != docID { c.load(docID) }
    }
}

final class EditorCoordinator: NSObject, NSTextViewDelegate {
    let state: AppState
    weak var scroll: NSScrollView?
    weak var text: PaperTextView?
    var docID: UUID?
    private var level = LightLevel.lampe
    private var barRange: NSRange?
    /// A mouse click puts the caret without moving the page (so a double-click lands where it aimed);
    /// the carriage catches up at the next keystroke.
    private var holdPage = false
    private var loading = false
    private var pending = false
    private var pendingAnimated = false
    private var tokens: [NSObjectProtocol] = []

    init(state: AppState) { self.state = state }

    // MARK: Spelling suggestions (a small red neon around the word; nothing changes until you accept)

    private(set) var suggestions: [Suggestion] = [] { didSet { state.faults = suggestions.count } }
    private var ignored: Set<String> = []
    private var proofTask: Task<Void, Never>?

    /// Checks the paragraph's words at once, French or English, like Word: a wrong word lights up as soon as
    /// it's finished. Cheap (the macOS dictionary), so it runs on every edit and caret move.
    func spell(paragraph: NSRange) {
        guard state.proof.enabled, let tv = text else { return }
        let all = tv.string as NSString
        guard NSMaxRange(paragraph) <= all.length else { return }
        let text = all.substring(with: paragraph)
        let lang = Proofreader.language(of: text, document: all as String)
        let found = Proofreader.misspelled(in: text, language: lang, skipEnd: tv.selectedRange().location - paragraph.location)
            .filter { !ignored.contains($0.1 + "→" + $0.2) }
            .map { Suggestion(range: NSRange(location: $0.0.location + paragraph.location, length: $0.0.length), original: $0.1, replacement: $0.2, spelling: true) }
        let kept = suggestions.filter { s in
            if s.spelling { return NSIntersectionRange(s.range, paragraph).length == 0 && !NSLocationInRange(s.range.location, paragraph) }
            return !found.contains { NSIntersectionRange($0.range, s.range).length > 0 }
        }
        let next = kept + found
        if next.map(\.range) != suggestions.map(\.range) || next.map(\.replacement) != suggestions.map(\.replacement) {
            suggestions = next
            mark()
        }
    }

    func spellAll() {
        guard let tv = text else { return }
        let s = tv.string as NSString
        var location = 0
        while location < s.length {
            let para = s.paragraphRange(for: NSRange(location: location, length: 0))
            spell(paragraph: para)
            location = NSMaxRange(para)
        }
    }

    private func spellCaretParagraph() {
        guard let tv = text else { return }
        let s = tv.string as NSString
        spell(paragraph: s.paragraphRange(for: NSRange(location: min(tv.selectedRange().location, s.length), length: 0)))
    }

    /// After a pause in typing, reads the finished sentences of the paragraph under the caret.
    func scheduleProof() {
        proofTask?.cancel()
        guard state.proof.enabled, let tv = text else { return }
        let caret = tv.selectedRange().location
        proofTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self, let tv = self.text else { return }
            let s = tv.string as NSString
            await self.proofread(paragraph: s.paragraphRange(for: NSRange(location: min(caret, s.length), length: 0)))
        }
    }

    /// The whole document, paragraph by paragraph (palette: « Relire tout le devoir »).
    func proofreadAll() {
        proofTask?.cancel()
        proofTask = Task { [weak self] in
            guard let self, let tv = self.text else { return }
            var location = 0
            while !Task.isCancelled {
                let s = tv.string as NSString
                guard location < s.length else { break }
                let para = s.paragraphRange(for: NSRange(location: location, length: 0))
                await self.proofread(paragraph: para)
                location = NSMaxRange(para)
            }
        }
    }

    private func proofread(paragraph: NSRange) async {
        guard let tv = text, NSMaxRange(paragraph) <= (tv.string as NSString).length else { return }
        let text = (tv.string as NSString).substring(with: paragraph)
        // The model was trained on French only.
        guard Proofreader.language(of: text, document: tv.string) == "fr" else { return }
        var found: [Suggestion] = []
        for (sentence, r) in Proofreader.sentences(in: text) {
            guard let fixed = await state.proof.correct(sentence), fixed != sentence,
                  let list = Proofreader.suggestions(original: sentence, corrected: fixed, base: paragraph.location + r.location)
            else { continue }
            found += list.filter { Proofreader.known($0.replacement) && !ignored.contains($0.original + "→" + $0.replacement) }
        }
        // The text may have moved on while the model was answering: keep only what still matches.
        let now = tv.string as NSString
        let spelled = suggestions.filter(\.spelling)
        found = found.filter { f in NSMaxRange(f.range) <= now.length && now.substring(with: f.range) == f.original
            && !spelled.contains { NSIntersectionRange($0.range, f.range).length > 0 } }
        suggestions = suggestions.filter { $0.spelling || NSIntersectionRange($0.range, paragraph).length == 0 } + found
        mark()
    }

    /// Suggestions are drawn by the light overlay (a red neon per word), placed in updateHighlights.
    private func mark() { updateHighlights() }

    /// Edits move suggestions after them and drop the ones they touch.
    private func shiftSuggestions(edited: NSRange, delta: Int) {
        guard !suggestions.isEmpty else { return }
        let oldEnd = NSMaxRange(edited) - delta
        suggestions = suggestions.compactMap { s in
            if NSMaxRange(s.range) <= edited.location { return s }
            if s.range.location >= oldEnd { var t = s; t.range.location += delta; return t }
            return nil
        }
        Task { @MainActor [weak self] in self?.mark() }
    }

    func openSuggestion(at location: Int) {
        guard let s = suggestions.first(where: { NSLocationInRange(location, $0.range) || NSMaxRange($0.range) == location })
        else { state.fix = nil; return }
        showFix(s)
    }

    /// The next suggestion after the caret (footer, palette), scrolled into view and opened.
    func openNextSuggestion() {
        guard let tv = text, !suggestions.isEmpty else { return }
        let caret = tv.selectedRange().location
        let s = suggestions.sorted { $0.range.location < $1.range.location }.first { $0.range.location >= caret }
            ?? suggestions.min { $0.range.location < $1.range.location }!
        tv.setSelectedRange(NSRange(location: s.range.location, length: 0))
        tv.window?.makeFirstResponder(tv)
        holdPage = false
        recenter(animated: true)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            self?.showFix(s)
        }
    }

    private func showFix(_ s: Suggestion) {
        guard let tv = text, let sv = scroll, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let glyphs = lm.glyphRange(forCharacterRange: s.range, actualCharacterRange: nil)
        let r = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        let line = lm.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let o = tv.textContainerOrigin, clip = sv.contentView.bounds
        state.fix = FixCard(anchor: CGPoint(x: min(max(r.midX + o.x, 170), clip.width - 170),
                                            y: line.maxY + o.y - clip.minY + 26),
                            suggestion: s)
    }

    func accept(_ s: Suggestion) {
        state.fix = nil
        guard let tv = text, NSMaxRange(s.range) <= (tv.string as NSString).length,
              (tv.string as NSString).substring(with: s.range) == s.original else { return }
        suggestions.removeAll { $0.id == s.id }
        tv.replace(s.range, with: s.replacement)
        tv.window?.makeFirstResponder(tv)
    }

    func acceptOpenSuggestion() -> Bool {
        guard let s = state.fix?.suggestion else { return false }
        accept(s)
        return true
    }

    func ignore(_ s: Suggestion) {
        state.fix = nil
        ignored.insert(s.original + "→" + s.replacement)
        suggestions.removeAll { $0.id == s.id }
        mark()
        if let t = text { t.window?.makeFirstResponder(t) }
    }

    /// Accepts every suggestion, back to front so ranges stay valid (one undo step each).
    func acceptAll() {
        for s in suggestions.sorted(by: { $0.range.location > $1.range.location }) { accept(s) }
    }

    func attach(_ sv: NSScrollView, _ tv: PaperTextView) {
        scroll = sv
        text = tv
        let clip = sv.contentView
        clip.postsFrameChangedNotifications = true
        clip.postsBoundsChangedNotifications = true
        let nc = NotificationCenter.default
        tokens.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutChanged() }
        })
        tokens.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateHighlights()
                if self?.state.marker != nil { self?.state.marker = nil } // scrolling closes the bar
            }
        })
    }

    func load(_ id: UUID?) {
        docID = id
        guard let tv = text else { return }
        let content = Markup.parse(id.flatMap { id in state.store.docs.first { $0.id == id }?.text } ?? "")
        loading = true
        tv.textStorage?.setAttributedString(content)
        loading = false
        // Back where you left it: the view can be rebuilt while you type, and that must not move you.
        let at = id.flatMap { state.carets[$0] } ?? content.length
        tv.setSelectedRange(NSRange(location: min(at, content.length), length: 0))
        tv.plainTyping()
        proofTask?.cancel()
        suggestions = []
        state.fix = nil
        holdPage = false
        spellAll()
        tv.undoManager?.removeAllActions()
        layoutChanged()
        Task { @MainActor in tv.window?.makeFirstResponder(tv) }
    }

    func setLevel(_ new: LightLevel) {
        guard new != level else { return }
        let wasDay = level == .jour
        level = new
        text?.typewriter = new != .jour
        if wasDay { holdPage = false; recenter(animated: true) }
    }

    /// Places the formatting bar above the selection's first line (below it near the top of the window).
    func showSelectionBar() {
        guard let tv = text, let sv = scroll, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let sel = tv.selectedRange()
        guard sel.length > 0 else { return }
        let glyphs = lm.glyphRange(forCharacterRange: sel, actualCharacterRange: nil)
        var first: NSRect?
        lm.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, lineGlyphs, stop in
            first = lm.boundingRect(forGlyphRange: NSIntersectionRange(lineGlyphs, glyphs), in: tc)
            first?.origin.y = line.minY
            first?.size.height = line.height
            stop.pointee = true
        }
        guard let r = first else { return }
        let o = tv.textContainerOrigin
        let clip = sv.contentView.bounds
        let top = r.minY + o.y - clip.minY + 6
        let y = top > 70 ? top - 22 : top + r.height + 22
        let x = min(max(r.midX + o.x, 190), clip.width - 190)
        barRange = sel
        state.marker = CGPoint(x: x, y: y)
    }

    /// Keeps the text column centred and gives the first and last lines room to reach the rail.
    func layoutChanged() {
        guard let tv = text, let sv = scroll else { return }
        let size = sv.contentView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let column = min(660, size.width - 96)
        let inset = NSSize(width: max(48, ((size.width - column) / 2).rounded()), height: railY(size.height))
        if tv.textContainerInset != inset { tv.textContainerInset = inset }
        recenter(animated: false)
    }

    func scheduleRecenter(animated: Bool) {
        pendingAnimated = pendingAnimated || animated
        guard !pending else { return }
        pending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pending = false
            let animated = self.pendingAnimated
            self.pendingAnimated = false
            self.recenter(animated: animated)
        }
    }

    /// The carriage: slide the caret line onto the rail, move the lamp under the caret.
    func recenter(animated: Bool) {
        guard let tv = text, let sv = scroll else { return }
        // Selecting or clicking never moves the page (or the lamp): only a typed caret is carried to the rail.
        guard !holdPage || !tv.typewriter else { return updateHighlights() }
        let caret = tv.caretRect()
        let clip = sv.contentView
        let y = max(0, (caret.maxY - (railY(clip.bounds.height) - caretGap)).rounded())
        let scrolls = tv.typewriter && tv.selectedRange().length == 0 && abs(clip.bounds.origin.y - y) > 0.5
        // While typing on a line the lamp is glued to the caret (no animation, no lag).
        // A new line or a jump glides it, on the very curve and duration the page scrolls with.
        let glide = animated && (scrolls || abs(caret.minX - state.light.x) > 48)
        if state.light.glide != glide { state.light.glide = glide }
        if state.light.x != caret.minX { state.light.x = caret.minX }
        guard scrolls else { return updateHighlights() }
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            Glide.run(clip, to: y, duration: Carriage.duration)
        } else {
            Glide.stop()
            clip.setBoundsOrigin(NSPoint(x: 0, y: y))
            sv.reflectScrolledClipView(clip)
        }
    }

    /// Highlighted passages keep their own light: their on-screen glyph bands, in overlay coordinates.
    func updateHighlights() {
        guard let tv = text, let sv = scroll, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let clip = sv.contentView.bounds
        let origin = tv.textContainerOrigin
        guard let ts = tv.textStorage else { return }
        let s = ts.string as NSString
        let glyphs = lm.glyphRange(forBoundingRect: NSRect(x: 0, y: clip.minY - origin.y, width: clip.width, height: clip.height), in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var glows: [Glow] = []
        ts.enumerateAttribute(.lueurNeon, in: chars) { value, run, _ in
            guard let neon = Neon.from(value) else { return }
            let color = Color(nsColor: neon.glow)
            let g = lm.glyphRange(forCharacterRange: run, actualCharacterRange: nil)
            lm.enumerateLineFragments(forGlyphRange: g) { line, _, _, lineGlyphs, _ in
                // No glow on the spaces and line break at the ends of a line.
                let c = lm.characterRange(forGlyphRange: NSIntersectionRange(lineGlyphs, g), actualGlyphRange: nil)
                var a = c.location, b = NSMaxRange(c)
                let ws = CharacterSet.whitespacesAndNewlines
                while a < b, let u = UnicodeScalar(s.character(at: a)), ws.contains(u) { a += 1 }
                while b > a, let u = UnicodeScalar(s.character(at: b - 1)), ws.contains(u) { b -= 1 }
                guard a < b else { return }
                let part = lm.glyphRange(forCharacterRange: NSRange(location: a, length: b - a), actualCharacterRange: nil)
                let r = lm.boundingRect(forGlyphRange: part, in: tc)
                // Line fragments are 34pt tall with glyphs at the bottom: keep only the inked band.
                glows.append(Glow(rect: CGRect(x: r.minX + origin.x - 3, y: line.maxY + origin.y - clip.minY - 25, width: r.width + 6, height: 23), color: color))
            }
        }
        if glows != state.light.highlights { state.light.highlights = glows }
        var faults: [CGRect] = []
        for f in suggestions where NSMaxRange(f.range) <= s.length && NSIntersectionRange(f.range, chars).length > 0 {
            let g = lm.glyphRange(forCharacterRange: f.range, actualCharacterRange: nil)
            let r = lm.boundingRect(forGlyphRange: g, in: tc)
            let line = lm.lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil)
            faults.append(CGRect(x: r.minX + origin.x - 3, y: line.maxY + origin.y - clip.minY - 22, width: r.width + 6, height: 21))
        }
        if faults != state.light.faults { state.light.faults = faults }
    }

    // MARK: NSTextViewDelegate

    private var newParagraph = false

    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text, let tv = self.text else { return true }
        if tv.headingShortcut(typing: text, at: range) { return false }
        newParagraph = text.contains("\n")
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard let tv = text, let ts = tv.textStorage, let id = docID, !loading else { return }
        state.store.setText(Markup.serialize(ts), for: id)
        if newParagraph { newParagraph = false; tv.plainTyping() }
        holdPage = false
        scheduleRecenter(animated: true)
        spellCaretParagraph()
        scheduleProof()
    }

    /// A click carries the clicked line to the rail and the lamp under the caret, like typing does.
    func carryClick(at: Int) {
        holdPage = false
        recenter(animated: true)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !loading else { return }
        if let id = docID, let at = text?.selectedRange().location { state.carets[id] = at }
        if state.marker != nil, text?.selectedRange() != barRange { state.marker = nil; barRange = nil }
        if let fix = state.fix, let at = text?.selectedRange().location,
           !(NSLocationInRange(at, fix.suggestion.range) || NSMaxRange(fix.suggestion.range) == at) { state.fix = nil }
        let mouse: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseDown]
        holdPage = NSApp.currentEvent.map { mouse.contains($0.type) } ?? false
        scheduleRecenter(animated: true)
        // Leaving a word finishes it: check it now rather than at the next keystroke.
        spellCaretParagraph()
    }
}

extension EditorCoordinator: @preconcurrency NSTextStorageDelegate {
    // Before processing, so AppKit's font fallback (⌘, emoji, accents Courier lacks) still runs after us.
    func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        Markup.style(textStorage, range: editedRange)
        if !loading { shiftSuggestions(edited: editedRange, delta: delta) }
    }
}

/// Page scrolling driven by the screen's own display link, so it runs at 120 Hz on ProMotion
/// (NSAnimationContext's animator steps a clip view on a main-thread timer, often at 60).
final class Glide: NSObject {
    private static var current: Glide?
    private weak var clip: NSClipView?
    private var link: CADisplayLink?
    private let from: CGFloat, to: CGFloat, duration: CFTimeInterval
    private var start: CFTimeInterval = 0

    private init(_ clip: NSClipView, to: CGFloat, duration: CFTimeInterval) {
        self.clip = clip; from = clip.bounds.origin.y; self.to = to; self.duration = duration
    }

    static func run(_ clip: NSClipView, to y: CGFloat, duration: CFTimeInterval) {
        stop()
        let g = Glide(clip, to: y, duration: duration)
        g.link = clip.displayLink(target: g, selector: #selector(step))
        g.link?.add(to: .main, forMode: .common)
        current = g
    }

    static func stop() { current?.link?.invalidate(); current = nil }

    @objc private func step(_ link: CADisplayLink) {
        if start == 0 { start = link.timestamp }
        let t = min(1, (link.targetTimestamp - start) / duration)
        let e = 1 - pow(1 - t, 5) // ease-out quint ≈ cubic-bezier(0.23, 1, 0.32, 1), the lamp's curve
        guard let clip else { return Self.stop() }
        clip.setBoundsOrigin(NSPoint(x: 0, y: (from + (to - from) * e).rounded(.toNearestOrEven)))
        (clip.superview as? NSScrollView)?.reflectScrolledClipView(clip)
        if t >= 1 { Self.stop() }
    }
}
