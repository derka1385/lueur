import SwiftUI
import AppKit

/// The paper. In typewriter mode the caret line is pinned to the rail and the text scrolls under the lamp.
final class PaperTextView: NSTextView {
    var typewriter = true
    var onKey: (() -> Void)?
    var onEscape: (() -> Bool)?
    /// Asks for the formatting bar over the current selection.
    var onSelectionBar: (() -> Void)?

    /// Two-finger click (or ctrl-click) on a selection opens the formatting bar instead of the menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard selectedRange().length > 0, let onSelectionBar else { return super.menu(for: event) }
        onSelectionBar()
        return nil
    }

    /// Double-click selects a word, as usual, and offers the bar for it.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event) // tracks until mouse up
        if event.clickCount >= 2, selectedRange().length > 0 { onSelectionBar?() }
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        if !typewriter { super.scrollRangeToVisible(range) }
    }

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        onKey?()
        super.keyDown(with: event)
    }

    /// A short typewriter caret on the glyph band, not the full 34pt line fragment.
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        let r = NSRect(x: rect.minX, y: rect.maxY - 24, width: rect.width, height: 20) // AppKit only erases its own width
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
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            clip.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
        }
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
        tv.onSelectionBar = { [weak c] in c?.showSelectionBar() }
        c.attach(sv, tv)
        state.editor = tv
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
        tv.setSelectedRange(NSRange(location: content.length, length: 0))
        tv.plainTyping()
        holdPage = false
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
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Carriage.duration
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                clip.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
            }
        } else {
            clip.setBoundsOrigin(NSPoint(x: 0, y: y))
        }
        sv.reflectScrolledClipView(clip)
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
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !loading else { return }
        if state.marker != nil, text?.selectedRange() != barRange { state.marker = nil; barRange = nil }
        let mouse: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseDown]
        holdPage = NSApp.currentEvent.map { mouse.contains($0.type) } ?? false
        scheduleRecenter(animated: true)
    }
}

extension EditorCoordinator: @preconcurrency NSTextStorageDelegate {
    // Before processing, so AppKit's font fallback (⌘, emoji, accents Courier lacks) still runs after us.
    func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        Markup.style(textStorage, range: editedRange)
    }
}
