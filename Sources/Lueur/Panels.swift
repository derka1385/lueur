import SwiftUI
import AppKit

struct RootView: View {
    @Bindable var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The library pushes the page instead of covering the start of the lines.
            ZStack(alignment: .topLeading) {
                Editor(state: state, docID: state.store.currentID, level: state.level, spellcheck: state.spellcheck)
                LightOverlay(light: state.light, level: state.level, reduceMotion: reduceMotion)
                MusicRail(music: state.music, hidden: state.level == .jour)
                Footer(state: state)
                MathButton(state: state)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 14).padding(.trailing, 18)
                if let p = state.marker {
                    SelectionBar(state: state).position(p)
                }
                if let fix = state.fix {
                    FixCardView(state: state, fix: fix).position(fix.anchor)
                }
            }
            .padding(.leading, state.library ? LibraryPanel.width : 0)
            .padding(.trailing, state.plan ? Outline.width : 0)

            if state.plan {
                Outline(state: state)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
            if state.library {
                LibraryPanel(state: state)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
            // Keyboard-summoned, used constantly: no animation.
            if state.help {
                Scrim { state.help = false }
                HelpCard().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // A short entrance: the pointer stops here, so the change of mode has to be seen.
            if state.math {
                // No click closes it: the trackpad click is part of drawing. Esc or Return.
                Color.black.opacity(0.55).transition(.opacity)
                MathPadView(state: state, reader: state.mathReader)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            }
            if state.home {
                HomeView(state: state).transition(.opacity)
            }
            if state.palette {
                Scrim { state.closePalette() }
                Palette(state: state)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 110)
            }
        }
        .ignoresSafeArea()
        .background(Color.black)
        .background(WindowReader { state.attach($0) })
        .animation(.spring(response: 0.3, dampingFraction: 1), value: state.library)
        .animation(.spring(response: 0.3, dampingFraction: 1), value: state.plan)
        .animation(.spring(response: 0.25, dampingFraction: 1), value: state.math)
        .animation(.easeOut(duration: 0.28), value: state.home)
        .animation(.easeOut(duration: 0.3), value: state.music.track)
        .onAppear { state.installMonitors() }
    }
}

struct Scrim: View {
    let close: () -> Void
    var body: some View {
        Color.black.opacity(0.45).contentShape(Rectangle()).onTapGesture(perform: close)
    }
}

// MARK: Footer

struct Footer: View {
    let state: AppState

    var body: some View {
        let words = state.store.current?.words ?? 0
        ZStack(alignment: .bottom) {
            Text("\(words) \(words > 1 ? "mots" : "mot")" + (state.level.label.map { " · \($0)" } ?? ""))
                .frame(maxWidth: .infinity, alignment: .leading)
            Handle { state.showPalette() }
            HStack(spacing: 14) {
                NowPlaying(music: state.music)
                if state.store.saveFailed {
                    Text("non enregistré").foregroundStyle(Color.ember)
                } else if state.noise.on {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform").font(.system(size: 9))
                        Text(state.noise.kind.label)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.type(11))
        .foregroundStyle(.white.opacity(state.typing ? 0.17 : 0.32))
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.easeOut(duration: 0.6), value: state.typing)
    }
}

/// The small handle at the bottom: the only visible door to the hidden interface.
struct Handle: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Text("⌘K").font(.type(10)).opacity(hover ? 0.9 : 0)
                Capsule()
                    .strokeBorder(.white.opacity(hover ? 0.55 : 0.28), lineWidth: 1)
                    .frame(width: 22, height: 6)
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help("Palette  ⌘K")
        .accessibilityLabel("Ouvrir la palette")
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol; self.help = help; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 26, height: 26)
                .foregroundStyle(.white.opacity(hover ? 0.88 : 0.45))
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hover ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Top right: opens the trackpad formula pad. Fades back while you type, like the window buttons.
struct MathButton: View {
    let state: AppState
    @State private var hover = false

    var body: some View {
        Button { state.openMath() } label: {
            HStack(spacing: 8) {
                Text("ƒ(x)").font(.type(14, bold: true)).foregroundStyle(Color.lampHi)
                Text("Maths").font(.type(13)).foregroundStyle(Color.paper.opacity(hover ? 0.95 : 0.7))
                Text("⌥⌘M").font(.type(11)).foregroundStyle(Color.paper.opacity(0.35))
            }
            .padding(.horizontal, 14).frame(height: 32)
            .background(Capsule().fill(Color.white.opacity(hover ? 0.09 : 0.05)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .opacity(state.typing ? 0.15 : 1)
        .animation(.easeOut(duration: 0.2), value: state.typing)
        .help("Écrire une formule au trackpad")
    }
}

// MARK: Library

struct LibraryPanel: View {
    static let width: CGFloat = 292
    @Bindable var state: AppState
    @State private var confirmEmpty = false
    @State private var showTrash = false

    var body: some View {
        let store = state.store
        let loose = store.docs(in: nil)
        let trash = store.trashed
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("Bibliothèque").font(.type(13, bold: true)).foregroundStyle(Color.paper)
                Spacer()
                IconButton("folder.badge.plus", help: "Nouvelle matière  ⌘⇧N") { state.newCourse() }
                IconButton("square.and.pencil", help: "Nouveau devoir  ⌘N") { state.newDoc() }
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.top, 46).padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !loose.isEmpty {
                        SectionLabel("Brouillons")
                        ForEach(loose) { DocRow(state: state, doc: $0) }
                    }
                    ForEach(store.courses) { CourseSection(state: state, course: $0) }
                    if store.courses.isEmpty && loose.isEmpty {
                        Text("Aucune matière.\n⌘⇧N pour en créer une.")
                            .font(.type(12)).foregroundStyle(Color.dim).padding(12)
                    }
                    if !trash.isEmpty {
                        HStack {
                            Button { showTrash.toggle() } label: {
                                HStack(spacing: 8) {
                                    Chevron(open: showTrash)
                                    Text("Corbeille").font(.type(12))
                                    Text("\(trash.count)").font(.type(11)).opacity(0.6)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            if showTrash {
                                Button("Vider") { confirmEmpty = true }
                                    .buttonStyle(.plain).font(.type(11)).foregroundStyle(Color.ember.opacity(0.85))
                            }
                        }
                        .foregroundStyle(Color.dim)
                        .padding(.horizontal, 8).padding(.top, 22).frame(minHeight: 30)
                        if showTrash {
                            ForEach(trash) { d in
                                Text(d.title).font(.type(12)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                                    .padding(.leading, 26).padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                    .contextMenu {
                                        Button("Restaurer") { store.restore(d.id) }
                                        Button("Supprimer définitivement") { store.deleteForever(d.id) }
                                    }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 24)
            }
            .scrollIndicators(.never)

            Text("Esc pour refermer")
                .font(.type(10)).foregroundStyle(.white.opacity(0.24))
                .padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 8)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Color.panel)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.hairline).frame(width: 1) }
        .confirmationDialog("Vider la corbeille ?", isPresented: $confirmEmpty) {
            Button("Supprimer \(trash.count) devoir\(trash.count > 1 ? "s" : "") définitivement", role: .destructive) { store.emptyTrash() }
        } message: {
            Text("Cette action est irréversible.")
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.type(12)).foregroundStyle(Color.dim)
            .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 4)
    }
}

struct Chevron: View {
    let open: Bool
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .rotationEffect(.degrees(open ? 90 : 0))
            .frame(width: 10)
            .foregroundStyle(.white.opacity(0.35))
    }
}

struct CourseSection: View {
    @Bindable var state: AppState
    let course: Course
    @State private var hover = false
    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        let docs = state.store.docs(in: course.id)
        let open = !state.collapsed.contains(course.id)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Chevron(open: open)
                if state.renaming == course.id {
                    TextField("", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.type(13, bold: true))
                        .foregroundStyle(Color.paper)
                        .focused($editing)
                        .onSubmit(commit)
                        .onExitCommand { state.renaming = nil; state.focusEditor() }
                        .onAppear { draft = course.name; editing = true }
                } else {
                    Text(course.name).font(.type(13, bold: true)).foregroundStyle(Color.paper.opacity(0.92)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if hover && state.renaming != course.id {
                    IconButton("plus", help: "Nouveau devoir dans \(course.name)") { state.newDoc(in: course.id) }
                }
                Text("\(docs.count)").font(.type(11)).foregroundStyle(.white.opacity(0.28))
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { state.renaming = course.id }
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.18)) {
                    if open { state.collapsed.insert(course.id) } else { state.collapsed.remove(course.id) }
                }
            }
            .onHover { hover = $0 }
            .contextMenu {
                Button("Nouveau devoir ici") { state.newDoc(in: course.id) }
                Button("Renommer") { state.renaming = course.id }
                Divider()
                Button("Supprimer la matière (les devoirs vont dans Brouillons)") { state.store.deleteCourse(course.id) }
            }

            if open {
                ForEach(docs) { DocRow(state: state, doc: $0) }
                if docs.isEmpty {
                    Button { state.newDoc(in: course.id) } label: {
                        Text("Vide. Commencer un devoir ici")
                            .font(.type(12)).foregroundStyle(.white.opacity(0.3))
                            .padding(.leading, 26).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 8)
    }

    private func commit() {
        state.store.rename(course.id, to: draft)
        state.renaming = nil
        state.focusEditor()
    }
}

struct DocRow: View {
    let state: AppState
    let doc: Doc
    @State private var hover = false

    var body: some View {
        let current = state.store.currentID == doc.id
        Button { state.open(doc.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(doc.title)
                    .font(.type(13))
                    .foregroundStyle(current ? Color.lampHi : Color.paper.opacity(0.82))
                    .lineLimit(1)
                Text("\(doc.words) mots · \(doc.modified.formatted(.relative(presentation: .named)))")
                    .font(.type(10.5))
                    .foregroundStyle(.white.opacity(0.3))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 7).padding(.leading, 26).padding(.trailing, 10)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(current ? 0.06 : hover ? 0.035 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .contextMenu {
            Menu("Déplacer vers") {
                Button("Brouillons") { state.store.move(doc.id, to: nil) }
                ForEach(state.store.courses) { c in Button(c.name) { state.store.move(doc.id, to: c.id) } }
            }
            Divider()
            Button("Mettre à la corbeille") { state.store.trash(doc.id) }
        }
    }
}

// MARK: Palette

struct Palette: View {
    @Bindable var state: AppState
    @State private var selection = 0
    @FocusState private var focused: Bool

    var body: some View {
        let items = state.paletteItems(state.paletteQuery)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
                TextField("", text: $state.paletteQuery, prompt: Text("Chercher un devoir, une commande…").foregroundStyle(.white.opacity(0.28)))
                    .textFieldStyle(.plain)
                    .font(.type(16))
                    .foregroundStyle(Color.paper)
                    .focused($focused)
                    .onSubmit { run(items) }
                    .onKeyPress(.downArrow) { selection = min(selection + 1, max(items.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { selection = max(selection - 1, 0); return .handled }
                    .onExitCommand { state.closePalette() }
            }
            .padding(.horizontal, 18)
            .frame(height: 56)

            if items.isEmpty {
                Rectangle().fill(Color.hairline).frame(height: 1)
                Text("Rien ne correspond à « \(state.paletteQuery) ».")
                    .font(.type(13)).foregroundStyle(Color.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            } else {
                Rectangle().fill(Color.hairline).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                PaletteRow(item: item, selected: i == selection)
                                    .id(i)
                                    .onTapGesture { selection = i; run(items) }
                                    .onHover { if $0 { selection = i } }
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: min(CGFloat(items.count) * 39 + 11, 372))
                    .scrollIndicators(.never)
                    .onChange(of: selection) { proxy.scrollTo(selection) }
                }
            }
        }
        .frame(width: 580)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 0.05, green: 0.055, blue: 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.09)))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.65), radius: 40, y: 22)
        .onAppear { focused = true; selection = 0 }
        .onChange(of: state.paletteQuery) { selection = 0 }
    }

    private func run(_ items: [PaletteItem]) {
        guard items.indices.contains(selection) else { return }
        let item = items[selection]
        state.closePalette()
        item.run()
    }
}

struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.icon)
                .font(.system(size: 13))
                .frame(width: 20)
                .foregroundStyle(selected ? Color.lampHi : .white.opacity(0.4))
            Text(item.title).font(.type(14)).foregroundStyle(selected ? Color.white : Color.paper.opacity(0.85)).lineLimit(1)
            if let d = item.detail {
                Text(d).font(.type(11.5)).foregroundStyle(.white.opacity(0.3)).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let k = item.keys {
                Text(k).font(.type(11.5)).foregroundStyle(.white.opacity(selected ? 0.55 : 0.28))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.lamp.opacity(0.13) : .clear))
        .contentShape(Rectangle())
    }
}

// MARK: Outline (review mode)

struct Outline: View {
    static let width: CGFloat = 280
    let state: AppState

    var body: some View {
        let text = state.store.current?.text ?? ""
        let s = text as NSString
        let spans = Markup.spans(in: s, range: NSRange(location: 0, length: s.length)).sorted { $0.content.location < $1.content.location }
        let heads = spans.filter { $0.kind == .h1 || $0.kind == .h2 }
        let marks = spans.filter { $0.kind == .highlight }

        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("Plan")
                    if heads.isEmpty {
                        Hint("Aucun titre. Une ligne qui commence par # devient un titre.")
                    }
                    ForEach(heads, id: \.content.location) { sp in
                        OutlineRow(text: s.substring(with: sp.content), indent: sp.kind == .h2 ? 14 : 0, bold: sp.kind == .h1) {
                            state.editor?.reveal(sp.content)
                        }
                    }

                    SectionLabel("Surlignages").padding(.top, 20)
                    if marks.isEmpty {
                        Hint("Rien de surligné. Sélectionne un passage, puis ⌘⇧H.")
                    }
                    ForEach(marks, id: \.content.location) { sp in
                        OutlineRow(text: s.substring(with: sp.content), indent: 0, bold: false, neon: Color(nsColor: sp.neon.glow)) {
                            state.editor?.reveal(sp.content)
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.top, 46).padding(.bottom, 20)
            }
            .scrollIndicators(.never)
            Text("⌘⇧L pour refermer")
                .font(.type(10)).foregroundStyle(.white.opacity(0.24))
                .padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 8)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Color.panel)
        .overlay(alignment: .leading) { Rectangle().fill(Color.hairline).frame(width: 1) }
    }
}

struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.type(11.5)).foregroundStyle(.white.opacity(0.3))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8).padding(.vertical, 4)
    }
}

struct OutlineRow: View {
    let text: String
    let indent: CGFloat
    let bold: Bool
    /// A highlight row shows in its own neon.
    var neon: Color? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.type(12.5, bold: bold))
                .foregroundStyle((neon ?? Color.paper).opacity(hover ? 1 : neon == nil ? 0.75 : 0.85))
                .lineLimit(neon == nil ? 1 : 3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8 + indent).padding(.trailing, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hover ? 0.045 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
    }
}

// MARK: Help

struct HelpCard: View {
    private let rows: [(String, String)] = [
        ("⌘K", "tout chercher, tout faire"),
        ("⌘B", "bibliothèque"),
        ("⌘L", "agrandir la lumière, plein jour, lampe"),
        ("⌘⇧L", "plan du devoir"),
        ("⌘O", "accueil, toutes les matières"),
        ("⌘N", "nouveau devoir"),
        ("⌘⇧N", "nouvelle matière"),
        ("clic à 2 doigts", "gras, italique, néons"),
        ("⌘⇧H", "surligner en bleu"),
        ("⌥⌘B  ⌘I", "gras, italique"),
        ("⌥⌘1  ⌥⌘2", "titre, sous-titre"),
        ("⌘F", "chercher dans le devoir"),
        ("⌥⌘M", "écrire une formule au trackpad"),
        ("⌥⌘R", "relire l'orthographe du devoir"),
        ("⌘⇧B", "bruit de fond"),
        ("⌥⌘=  ⌥⌘−", "plus fort, moins fort"),
        ("⌘E", "exporter"),
        ("⌃⌘F", "plein écran"),
        ("Esc", "refermer"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Raccourcis").font(.type(14, bold: true)).foregroundStyle(Color.paper)
            Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 11) {
                ForEach(rows, id: \.0) { k, v in
                    GridRow {
                        Text(k).font(.type(13)).foregroundStyle(Color.lampHi).gridColumnAlignment(.trailing)
                        Text(v).font(.type(13)).foregroundStyle(Color.paper.opacity(0.8))
                    }
                }
            }
        }
        .padding(.horizontal, 34).padding(.vertical, 30)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 0.05, green: 0.055, blue: 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.09)))
        .shadow(color: .black.opacity(0.65), radius: 40, y: 22)
    }
}

// MARK: Selection bar

/// Floats over a selection (two-finger click or double-click): bold, italic, six neons, eraser.
struct SelectionBar: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 2) {
            BarButton(help: "Gras  ⌥⌘B") { state.format { $0.toggle(.lueurBold) } } label: {
                Text("G").font(.type(15, bold: true))
            }
            BarButton(help: "Italique  ⌘I") { state.format { $0.toggle(.lueurItalic) } } label: {
                Text("I").font(.custom("Courier-Oblique", size: 15))
            }
            Rectangle().fill(Color.hairline).frame(width: 1, height: 18).padding(.horizontal, 4)
            ForEach(Neon.allCases) { n in
                BarButton(help: "Néon \(n.name)") { state.format { $0.highlight(n) } } label: {
                    let c = Color(nsColor: n.glow)
                    Circle()
                        .fill(c)
                        .frame(width: 11, height: 11)
                        .shadow(color: c.opacity(0.9), radius: 5)
                }
            }
            Rectangle().fill(Color.hairline).frame(width: 1, height: 18).padding(.horizontal, 4)
            BarButton(help: "Retirer le surlignage") { state.format { $0.highlight(nil) } } label: {
                Image(systemName: "eraser").font(.system(size: 12))
            }
        }
        .foregroundStyle(Color.paper)
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(red: 0.05, green: 0.055, blue: 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.7), radius: 18, y: 8)
        .fixedSize()
    }
}

struct BarButton<Label: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Spelling suggestion card

/// Under a word with a dotted ember underline: what the model proposes, accept (Return) or ignore (Esc).
struct FixCardView: View {
    let state: AppState
    let fix: FixCard

    var body: some View {
        HStack(spacing: 12) {
            Text(fix.suggestion.original)
                .strikethrough(true, color: Color.ember.opacity(0.7))
                .foregroundStyle(.white.opacity(0.45))
            Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
            Text(fix.suggestion.replacement).foregroundStyle(Color.paper)
            Rectangle().fill(Color.hairline).frame(width: 1, height: 18)
            Button("Corriger") { state.proofing?.accept(fix.suggestion) }
                .buttonStyle(.plain).foregroundStyle(Color.lampHi)
                .help("Entrée")
            Button("Ignorer") { state.proofing?.ignore(fix.suggestion) }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.45))
                .help("Esc")
        }
        .font(.type(13.5))
        .lineLimit(1)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(red: 0.05, green: 0.055, blue: 0.065)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.7), radius: 18, y: 8)
        .fixedSize()
    }
}

// MARK: Window access

struct WindowReader: NSViewRepresentable {
    let configure: (NSWindow) -> Void
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.configure = configure; return p }
    func updateNSView(_ nsView: Probe, context: Context) {}

    final class Probe: NSView {
        var configure: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { configure?(window) }
        }
    }
}
