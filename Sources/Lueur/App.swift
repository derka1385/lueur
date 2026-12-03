import SwiftUI
import AppKit

@main
struct LueurApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState()

    init() {
        let args = CommandLine.arguments
        if args.contains("--selftest") { Markup.selfTest(); MathReader.selfTest(); exit(0) }
        if let i = args.firstIndex(of: "--icon"), i + 1 < args.count { IconArt.render(to: args[i + 1]); exit(0) }
    }

    var body: some Scene {
        Window("Lueur", id: "main") {
            RootView(state: state)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands { LueurCommands(state: state) }

        Settings {
            SettingsView(noise: state.noise, music: state.music, proof: state.proof, typewriter: state.typewriter)
                .preferredColorScheme(.dark)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Everything the hidden interface needs. Overlays are booleans; the editor and window are reached weakly.
@Observable final class AppState {
    let store = Store()
    let light = Light()
    let noise = Noise()
    let music = Music()
    let proof = Proofreader()
    let mathReader = MathReader()
    let typewriter = Typewriter()

    init() {
        // The noise steps back while your music plays (Réglages › Fond sonore).
        music.onPlayingChange = { [noise] playing in noise.musicPlaying = playing }
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Pointer.release() }
        }
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.math == true { Pointer.hold(over: self?.window) } }
        }
    }

    var library = false
    var palette = false
    var paletteQuery = ""
    var level = LightLevel.lampe
    var plan = false
    /// Where the formatting bar floats (editor coordinates), nil when closed.
    var marker: CGPoint?
    /// The open spelling suggestion card, and how many suggestions wait in the document.
    var fix: FixCard?
    var faults = 0
    var help = false
    /// The shelf in the dark: shown at launch and with ⌘O.
    var home = true
    /// The trackpad formula pad (⌥⌘M).
    var math = false
    var spellcheck = false
    var renaming: UUID?
    var collapsed: Set<UUID> = []
    var typing = false { didSet { if typing != oldValue { fadeWindowButtons() } } }

    /// Caret position per document, so reloading a document never throws you to its end.
    @ObservationIgnored var carets: [UUID: Int] = [:]
    @ObservationIgnored weak var editor: PaperTextView?
    @ObservationIgnored weak var proofing: EditorCoordinator?
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private var monitor: Any?

    // MARK: Documents

    func newDoc() { newDoc(in: store.current?.courseID) }

    func newDoc(in course: UUID?) {
        store.newDoc(in: course)
        if let course { collapsed.remove(course) }
        focusEditor()
    }

    func newCourse() {
        let c = store.newCourse()
        library = true
        renaming = c.id
    }

    func open(_ id: UUID) {
        store.currentID = id
        focusEditor()
    }

    func export(_ format: ExportFormat) {
        guard let doc = store.current else { return }
        Export.run(doc, as: format, window: window)
    }

    // MARK: Overlays

    func toggleLibrary() {
        library.toggle()
        if !library { renaming = nil; focusEditor() }
    }

    func cycleLight() { level = level.next }
    func togglePlan() { plan.toggle() }

    /// Applies a formatting action from the bar, then closes it.
    func format(_ action: (PaperTextView) -> Void) {
        marker = nil
        if let editor { action(editor) }
        focusEditor()
    }

    func showPalette(_ query: String = "") {
        paletteQuery = query
        help = false
        palette = true
    }

    func showHome() {
        palette = false
        help = false
        library = false
        fix = nil
        home = true
    }

    func leaveHome() {
        home = false
        focusEditor()
    }

    func openMath() {
        palette = false
        help = false
        math = true
        Pointer.hold(over: window)
    }

    /// Closes the pad; with a formula, writes it at the caret as one undoable edit.
    func closeMath(insert formula: String?) {
        math = false
        Pointer.release()
        if let editor, let formula, !formula.isEmpty {
            editor.replace(editor.selectedRange(), with: formula)
        }
        focusEditor()
    }

    func closePalette() {
        palette = false
        focusEditor()
    }

    /// Esc: close the top-most thing. Returns false when nothing was open.
    @discardableResult func closeOverlays() -> Bool {
        if math { closeMath(insert: nil) }
        else if fix != nil { fix = nil }
        else if marker != nil { marker = nil }
        else if palette { closePalette() }
        else if help { help = false }
        else if renaming != nil { renaming = nil; focusEditor() }
        else if library { library = false; focusEditor() }
        else { return false }
        return true
    }

    func focusEditor() {
        Task { @MainActor [weak self] in
            if let e = self?.editor { self?.window?.makeFirstResponder(e) }
        }
    }

    // MARK: Window chrome

    func attach(_ window: NSWindow) {
        guard self.window !== window else { return }
        self.window = window
        window.backgroundColor = .black
        window.acceptsMouseMovedEvents = true
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
    }

    /// Typing hides the traffic lights and dims the footer; any mouse movement brings them back.
    func installMonitors() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .scrollWheel]) { [weak self] event in
            if self?.typing == true { self?.typing = false }
            return event
        }
    }

    private func fadeWindowButtons() {
        guard let window else { return }
        let hide = typing
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = hide ? 0.6 : 0.2
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(b)?.animator().alphaValue = hide ? 0 : 1
            }
        }
    }

    // MARK: Palette

    func paletteItems(_ raw: String) -> [PaletteItem] {
        let q = raw.trimmingCharacters(in: .whitespaces)
        var commands: [PaletteItem] = [
            PaletteItem(id: "new", icon: "square.and.pencil", title: "Nouveau devoir", keys: "⌘N") { [unowned self] in newDoc() },
            PaletteItem(id: "course", icon: "folder.badge.plus", title: "Nouvelle matière", keys: "⌘⇧N") { [unowned self] in newCourse() },
            PaletteItem(id: "home", icon: "books.vertical", title: "Accueil, toutes les matières", keys: "⌘O") { [unowned self] in showHome() },
            PaletteItem(id: "library", icon: "sidebar.left", title: "Bibliothèque", keys: "⌘B") { [unowned self] in library = true },
            PaletteItem(id: "light", icon: level == .jour ? "lightbulb.slash" : "lightbulb",
                        title: lightTitle, detail: lightDetail, keys: "⌘L") { [unowned self] in cycleLight() },
            PaletteItem(id: "plan", icon: "list.bullet.indent", title: plan ? "Fermer le plan" : "Plan du devoir",
                        detail: plan ? nil : "titres et surlignages", keys: "⌘⇧L") { [unowned self] in togglePlan() },
        ]
        commands += Neon.allCases.map { n in
            PaletteItem(id: "neon-\(n.name)", icon: "highlighter", title: "Surligner en \(n.name)",
                        keys: n == .bleu ? "⌘⇧H" : nil) { [unowned self] in editor?.highlight(n) }
        }
        commands += [
            PaletteItem(id: "noise", icon: noise.on ? "speaker.slash" : "waveform",
                        title: noise.on ? "Couper le bruit" : "Bruit de fond", detail: noise.kind.label, keys: "⌘⇧B") { [unowned self] in noise.toggle() },
        ]
        commands += NoiseKind.allCases.map { k in
            PaletteItem(id: "noise-\(k.label)", icon: noise.kind == k && noise.on ? "checkmark" : "waveform",
                        title: "Ambiance \(k.label)", detail: k.detail) { [unowned self] in
                noise.kind = k
                if !noise.on { noise.start() }
            }
        }
        commands += ExportFormat.allCases.map { f in
            PaletteItem(id: "export-\(f.rawValue)", icon: "square.and.arrow.up", title: "Exporter en \(f.label)", detail: f.detail,
                        keys: f == .pdf ? "⌘E" : nil) { [unowned self] in export(f) }
        }
        if let t = music.track {
            commands += [
                PaletteItem(id: "music-play", icon: music.playing ? "pause" : "play", title: music.playing ? "Mettre la musique en pause" : "Reprendre la musique",
                            detail: t.title) { [unowned self] in music.send("playpause") },
                PaletteItem(id: "music-next", icon: "forward", title: "Morceau suivant", detail: t.app == "Spotify" ? "Spotify" : "Musique") { [unowned self] in music.send("next track") },
                PaletteItem(id: "music-prev", icon: "backward", title: "Morceau précédent") { [unowned self] in music.send("previous track") },
            ]
        }
        commands.append(PaletteItem(id: "proof-all", icon: "text.magnifyingglass", title: "Relire tout le devoir",
                                    detail: proof.available == false ? "modèle lueur-orthographe introuvable" : "orthographe, sur ton Mac",
                                    keys: "⌥⌘R") { [unowned self] in proofing?.proofreadAll() })
        if faults > 0 {
            commands.append(PaletteItem(id: "proof-next", icon: "arrow.down.to.line", title: "Faute suivante",
                                        detail: "\(faults) à corriger") { [unowned self] in proofing?.openNextSuggestion() })
            commands.append(PaletteItem(id: "proof-fix-all", icon: "checkmark", title: "Corriger toutes les fautes",
                                        detail: "\(faults)") { [unowned self] in proofing?.acceptAll() })
        }
        commands += [
            PaletteItem(id: "spell", icon: "text.badge.checkmark", title: spellcheck ? "Masquer le correcteur" : "Correcteur orthographique",
                        detail: spellcheck ? nil : "souligne les fautes") { [unowned self] in spellcheck.toggle() },
            PaletteItem(id: "typewriter", icon: typewriter.enabled ? "speaker.slash" : "keyboard", title: typewriter.enabled ? "Couper le son des touches" : "Son de machine à écrire") { [unowned self] in typewriter.enabled.toggle() },
            PaletteItem(id: "math", icon: "function", title: "Écrire une formule au trackpad", keys: "⌥⌘M") { [unowned self] in openMath() },
            PaletteItem(id: "help", icon: "keyboard", title: "Tous les raccourcis", keys: "⌘/") { [unowned self] in help = true },
            PaletteItem(id: "settings", icon: "slider.horizontal.3", title: "Réglages", detail: "fond sonore, musique", keys: "⌘,") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            },
            PaletteItem(id: "fullscreen", icon: "arrow.up.left.and.arrow.down.right", title: "Plein écran", keys: "⌃⌘F") { [unowned self] in window?.toggleFullScreen(nil) },
        ]

        func item(_ d: Doc) -> PaletteItem {
            PaletteItem(id: d.id.uuidString, icon: "doc.text", title: d.title,
                        detail: "\(store.courseName(d.courseID)) · \(d.words) mots") { [unowned self] in open(d.id) }
        }

        if q.isEmpty { return store.recent(4).map(item) + commands }

        let docs = store.live.filter { $0.title.localizedStandardContains(q) || $0.text.localizedStandardContains(q) }.prefix(8).map(item)
        let matching = commands.filter { $0.title.localizedStandardContains(q) || ($0.detail ?? "").localizedStandardContains(q) }
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let commandFirst = matching.contains { fold($0.title).hasPrefix(fold(q)) }
        return commandFirst ? matching + docs : docs + matching
    }
}

extension AppState {
    /// What ⌘L will do next.
    var lightTitle: String {
        switch level {
        case .lampe: "Agrandir la lumière"
        case .grande: "Plein jour"
        case .jour: "Revenir à la lampe"
        }
    }
    var lightDetail: String? {
        switch level {
        case .lampe: "voir plus haut sans quitter la nuit"
        case .grande: "tout le devoir éclairé"
        case .jour: nil
        }
    }
}

struct FixCard: Equatable {
    var anchor: CGPoint
    var suggestion: Suggestion
}

struct PaletteItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    var detail: String? = nil
    var keys: String? = nil
    let run: () -> Void
}

struct LueurCommands: Commands {
    let state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Bibliothèque…") { state.showHome() }.keyboardShortcut("o")
            Button("Nouveau devoir") { state.newDoc() }.keyboardShortcut("n")
            Button("Nouvelle matière") { state.newCourse() }.keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Exporter…") { state.showPalette("Exporter") }.keyboardShortcut("e")
        }
        CommandMenu("Texte") {
            Button("Surligner") { state.editor?.highlight(.bleu) }.keyboardShortcut("h", modifiers: [.command, .shift])
            Menu("Néon") {
                ForEach(Neon.allCases) { n in Button(n.name.capitalized) { state.editor?.highlight(n) } }
                Divider()
                Button("Retirer le surlignage") { state.editor?.highlight(nil) }
            }
            Button("Gras") { state.editor?.toggle(.lueurBold) }.keyboardShortcut("b", modifiers: [.command, .option])
            Button("Italique") { state.editor?.toggle(.lueurItalic) }.keyboardShortcut("i")
            Divider()
            Button("Relire le devoir") { state.proofing?.proofreadAll() }.keyboardShortcut("r", modifiers: [.command, .option])
            Button("Faute suivante") { state.proofing?.openNextSuggestion() }.disabled(state.faults == 0)
            Divider()
            Button("Formule au trackpad") { state.openMath() }.keyboardShortcut("m", modifiers: [.command, .option])
            Button("Titre") { state.editor?.heading(1) }.keyboardShortcut("1", modifiers: [.command, .option])
            Button("Sous-titre") { state.editor?.heading(2) }.keyboardShortcut("2", modifiers: [.command, .option])
        }
        CommandMenu("Atmosphère") {
            Button("Palette") { state.showPalette() }.keyboardShortcut("k")
            Button("Bibliothèque") { state.toggleLibrary() }.keyboardShortcut("b")
            Button(state.lightTitle) { state.cycleLight() }.keyboardShortcut("l")
            Button(state.plan ? "Fermer le plan" : "Plan du devoir") { state.togglePlan() }.keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            Button(state.noise.on ? "Couper le bruit" : "Bruit de fond") { state.noise.toggle() }.keyboardShortcut("b", modifiers: [.command, .shift])
            Menu("Ambiance") {
                ForEach(NoiseKind.allCases) { k in
                    Toggle(k.label.capitalized, isOn: Binding(get: { state.noise.kind == k }, set: { _ in state.noise.kind = k }))
                }
            }
            Button("Plus fort") { state.noise.nudge(0.1) }.keyboardShortcut("=", modifiers: [.command, .option])
            Button("Moins fort") { state.noise.nudge(-0.1) }.keyboardShortcut("-", modifiers: [.command, .option])
            Divider()
            Button("Raccourcis") { state.help.toggle() }.keyboardShortcut("/")
        }
    }
}
