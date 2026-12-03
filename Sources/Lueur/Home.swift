import SwiftUI

/// What opens first (and ⌘O): the library as a shelf in the dark. Each matière is a tab stop on the rail;
/// the lamp slides under the one you pick and lights its stack of devoirs, newest nearest the rail.
/// Everything else waits in the night. ← → matière, ↑ ↓ devoir, Return opens, N starts one, Esc resumes.
struct HomeView: View {
    @Bindable var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var column = 0
    @State private var row = 0
    @State private var typed = 0
    @FocusState private var focused: Bool
    // The opening: the rail draws itself, the lamp flickers on, the beam opens, the shelf appears.
    @State private var railP: CGFloat = 0
    @State private var lampOn: Double = 0
    @State private var beamP: CGFloat = 0
    @State private var shown: Double = 0
    @State private var intro: Task<Void, Never>?

    /// Brouillons first (nil), then the matières in their order.
    private var shelves: [UUID?] { [nil] + state.store.courses.map { Optional($0.id) } }
    private func docs(_ i: Int) -> [Doc] {
        guard shelves.indices.contains(i) else { return [] }
        return state.store.docs(in: shelves[i]).sorted { $0.modified > $1.modified }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        let hello = h < 5 ? "Bonne nuit" : h < 18 ? "Bonjour" : "Bonsoir"
        // French accounts often read "NOM Prénom": the first name is the word that isn't all capitals.
        let words = NSFullUserName().split(separator: " ").map(String.init)
        let first = (words.first { $0 != $0.uppercased() } ?? words.first?.capitalized) ?? ""
        return first.isEmpty ? "\(hello)." : "\(hello), \(first)."
    }

    private var subtitle: String {
        let date = Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
        let n = state.store.live.count
        return "\(date) · \(n) \(n > 1 ? "devoirs" : "devoir")"
    }

    var body: some View {
        GeometryReader { geo in
            let rail = railY(geo.size.height)
            let colWidth = min(380, max(280, (geo.size.width - 120) / CGFloat(max(1, shelves.count))))
            let total = colWidth * CGFloat(shelves.count)
            // The shelf stays put when it fits (the lamp travels); otherwise it slides to keep the lamp's matière in view.
            let start = total <= geo.size.width - 120
                ? (geo.size.width - total) / 2
                : min(60, max(geo.size.width - 60 - total, geo.size.width / 2 - colWidth * (CGFloat(column) + 0.5)))
            let x = { (i: Int) in start + colWidth * (CGFloat(i) + 0.5) }
            let rows = max(3, min(8, Int((rail - 200) / 38)))
            let glide: Animation? = reduceMotion ? nil : Carriage.animation

            ZStack(alignment: .topLeading) {
                Color.black

                VStack(alignment: .leading, spacing: 10) {
                    Text(String(greeting.prefix(typed)))
                        .font(.type(26, bold: true))
                        .foregroundStyle(Color.paper)
                        .frame(height: 30, alignment: .leading)
                    Text(subtitle)
                        .font(.type(13))
                        .foregroundStyle(Color.paper.opacity(0.5))
                        .opacity(shown)
                }
                .padding(.leading, 64).padding(.top, 72)

                // The beam, then the stacks: what's under it is lit, the rest stays in the dark.
                Beam(color: .glow, intensity: 0.3, size: CGSize(width: colWidth * 1.15, height: rail - 150), blur: 24)
                    .scaleEffect(x: 0.55 + 0.45 * beamP, y: max(0.001, beamP), anchor: .bottom)
                    .opacity(Double(beamP))
                    .position(x: x(column), y: rail - apexLift - (rail - 150) / 2 + 4)
                    .animation(glide, value: column)

                ForEach(shelves.indices, id: \.self) { i in
                    stack(i, rows: rows, width: colWidth - 36)
                        .position(x: x(i), y: rail - 18 - CGFloat(rows) * 38 / 2)
                        .animation(glide, value: start)
                        .opacity(shown)
                        .offset(y: (1 - shown) * 8)
                    label(i)
                        .position(x: x(i), y: rail + 26)
                        .animation(glide, value: start)
                        .opacity(shown)
                }

                Rail().frame(width: geo.size.width, height: 1)
                    .scaleEffect(x: max(0.001, railP), anchor: .center)
                    .position(x: geo.size.width / 2, y: rail)
                LampHead()
                    .opacity(lampOn)
                    .position(x: x(column), y: rail - LampHead.railOffset)
                    .animation(glide, value: column)
                    .animation(glide, value: start)

                hints
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 22)
                    .opacity(shown)
            }
        }
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .escape]) { press in
            finishOpening()
            switch press.key {
            case .leftArrow: move(-1)
            case .rightArrow: move(1)
            case .upArrow: row = min(row + 1, max(0, docs(column).count - 1))
            case .downArrow: row = max(row - 1, 0)
            case .return: open()
            default: state.leaveHome()
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "nN")) { _ in
            state.newDoc(in: shelves[column]); state.leaveHome(); return .handled
        }
        .onAppear {
            focused = true
            // Start on the matière you were last writing in, on that devoir.
            if let cur = state.store.current {
                column = shelves.firstIndex(of: shelves.contains(cur.courseID) ? cur.courseID : nil) ?? 0
                row = docs(column).firstIndex { $0.id == cur.id } ?? 0
            }
            playOpening()
        }
        .onDisappear { intro?.cancel() }
    }

    /// Once per launch.
    private static var played = false

    /// About 1.3 s when the app starts: like switching on a desk lamp in a dark room. ⌘O later shows the
    /// shelf at once. Any key skips to the end; with Reduce Motion everything is simply there.
    private func playOpening() {
        guard !reduceMotion, !Self.played else { finishOpening(); return }
        Self.played = true
        intro = Task {
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.55)) { railP = 1 }
            try? await Task.sleep(for: .milliseconds(380))
            // The tube catches, hesitates, then holds.
            state.typewriter.play(.erase)
            for (level, ms) in [(0.75, 50), (0.1, 70), (0.9, 40), (0.3, 60), (1.0, 0)] {
                guard !Task.isCancelled else { return }
                lampOn = level
                try? await Task.sleep(for: .milliseconds(ms))
            }
            withAnimation(.spring(response: 0.6, dampingFraction: 1)) { beamP = 1 }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeOut(duration: 0.4)) { shown = 1 }
            typeGreeting()
        }
    }

    private func finishOpening() {
        guard shown < 1 || lampOn < 1 else { return }
        intro?.cancel()
        railP = 1; lampOn = 1; beamP = 1; shown = 1
        typed = greeting.count
    }

    private func move(_ d: Int) {
        let next = max(0, min(shelves.count - 1, column + d))
        guard next != column else { return }
        column = next
        row = 0
        state.typewriter.play(.space)
    }

    private func open() {
        let list = docs(column)
        if list.indices.contains(row) { state.open(list[row].id); state.leaveHome() }
        else { state.newDoc(in: shelves[column]); state.leaveHome() }
    }

    /// The greeting types itself once, like everything else in Lueur.
    private func typeGreeting() {
        guard typed == 0 else { return }
        if reduceMotion { typed = greeting.count; return }
        Task {
            for i in 1...greeting.count {
                guard typed < greeting.count else { return }
                typed = i
                try? await Task.sleep(for: .milliseconds(42))
            }
        }
    }

    // MARK: Pieces

    /// A matière's devoirs, stacked upward from the rail. Lit when the lamp is under it, a shape in the dark otherwise.
    @ViewBuilder private func stack(_ i: Int, rows: Int, width: CGFloat) -> some View {
        let list = Array(docs(i).prefix(rows))
        let lit = i == column
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            if list.isEmpty {
                Text(lit ? "Vide. N pour commencer un devoir ici" : "Vide")
                    .font(.type(13))
                    .foregroundStyle(Color.paper.opacity(lit ? 0.6 : 0.08))
                    .frame(height: 38, alignment: .leading)
            }
            // Newest at the bottom, nearest the lamp: the light fades as the pile rises.
            ForEach(Array(list.enumerated()).reversed(), id: \.element.id) { k, d in
                let selected = lit && k == row
                Button {
                    column = i; row = k; open()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(d.title)
                            .font(.type(15, bold: selected))
                            .lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(meta(d))
                            .font(.type(11))
                            .foregroundStyle(Color.paper.opacity(lit ? 0.45 : 0))
                            .fixedSize()
                    }
                    .foregroundStyle(selected ? Color.lampHi : Color.paper)
                    .opacity(lit ? 1 - Double(k) * 0.09 : 0.075)
                    .frame(width: width, height: 38, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .onHover { if $0 { column = i; row = k } }
            }
        }
        .frame(width: width, height: CGFloat(rows) * 38, alignment: .bottom)
        .animation(.easeOut(duration: 0.18), value: lit)
    }

    private func label(_ i: Int) -> some View {
        let lit = i == column
        return Button { column = i; row = 0 } label: {
            VStack(spacing: 4) {
                Text(state.store.courseName(shelves[i]))
                    .font(.type(13, bold: lit))
                    .foregroundStyle(Color.paper.opacity(lit ? 0.95 : 0.35))
                Text("\(docs(i).count)")
                    .font(.type(11))
                    .foregroundStyle(Color.paper.opacity(lit ? 0.45 : 0.2))
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func meta(_ d: Doc) -> String {
        // Short, so the title keeps the room: "45 min", "2 h", "3 j", then the date.
        let s = Date.now.timeIntervalSince(d.modified)
        switch s {
        case ..<60: return "à l'instant"
        case ..<3600: return "\(Int(s / 60)) min"
        case ..<86_400: return "\(Int(s / 3600)) h"
        case ..<(86_400 * 7): return "\(Int(s / 86_400)) j"
        default: return d.modified.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
        }
    }

    private var hints: some View {
        let resume = state.store.current.map { d in
            "Esc reprendre « \(d.title.count > 26 ? d.title.prefix(25) + "…" : d.title) »"
        } ?? "Esc fermer"
        return Text("← → matière    ↑ ↓ devoir    ↩ ouvrir    N nouveau devoir    \(resume)")
            .font(.type(12))
            .foregroundStyle(Color.paper.opacity(0.42))
            .lineLimit(1).truncationMode(.middle)
            .padding(.horizontal, 40)
    }
}
