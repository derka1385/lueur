import AppKit

struct Course: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
}

struct Doc: Codable, Identifiable, Hashable {
    var id = UUID()
    var courseID: UUID?
    var text = ""
    var created = Date()
    var modified = Date()
    var trashed: Date?

    /// Notion-style: the title is the first written line.
    var title: String {
        let line = text.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let plain = Markup.paper(String(line)).string.trimmingCharacters(in: .whitespaces)
        return plain.isEmpty ? "Sans titre" : String(plain.prefix(64))
    }

    var words: Int {
        text.split(whereSeparator: \.isWhitespace).reduce(0) { n, w in
            w.contains(where: { $0.isLetter || $0.isNumber }) ? n + 1 : n
        }
    }
}

private struct LibraryFile: Codable {
    var courses: [Course]
    var docs: [Doc]
    var currentID: UUID?
}

/// The internal library: one JSON file in Application Support, written atomically.
/// An unreadable file is moved aside, never overwritten.
@Observable final class Store {
    var courses: [Course] = []
    var docs: [Doc] = []
    var currentID: UUID? { didSet { if currentID != oldValue { scheduleSave() } } }
    var saveFailed = false

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var backedUp = false
    @ObservationIgnored private var quitToken: NSObjectProtocol?

    /// `bibliotheque` in the defaults (or `--args -bibliotheque <path>`) points to another library file.
    static let file = UserDefaults.standard.string(forKey: "bibliotheque").map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Lueur/bibliotheque.json")
    static let folder = file.deletingLastPathComponent()

    init() {
        load()
        quitToken = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    // MARK: Queries

    var current: Doc? { docs.first { $0.id == currentID } }
    var live: [Doc] { docs.filter { $0.trashed == nil } }
    var trashed: [Doc] { docs.filter { $0.trashed != nil }.sorted { $0.trashed! > $1.trashed! } }

    /// `nil` = Brouillons (no course, or a course that no longer exists).
    func docs(in course: UUID?) -> [Doc] {
        let known = Set(courses.map(\.id))
        return live.filter { d in
            if let course { return d.courseID == course }
            return d.courseID.map { !known.contains($0) } ?? true
        }
        .sorted { $0.created > $1.created }
    }

    func recent(_ n: Int) -> [Doc] { Array(live.sorted { $0.modified > $1.modified }.prefix(n)) }
    func courseName(_ id: UUID?) -> String { courses.first { $0.id == id }?.name ?? "Brouillons" }

    // MARK: Edits

    func setText(_ text: String, for id: UUID) {
        guard let i = docs.firstIndex(where: { $0.id == id }), docs[i].text != text else { return }
        docs[i].text = text
        docs[i].modified = .now
        scheduleSave()
    }

    func newDoc(in course: UUID?) {
        let d = Doc(courseID: course)
        docs.append(d)
        currentID = d.id
    }

    func newCourse() -> Course {
        let c = Course(name: "Nouvelle matière")
        courses.append(c)
        scheduleSave()
        return c
    }

    func rename(_ course: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = courses.firstIndex(where: { $0.id == course }) else { return }
        courses[i].name = name
        scheduleSave()
    }

    /// Docs of a deleted course fall back to Brouillons; nothing is lost.
    func deleteCourse(_ id: UUID) {
        for i in docs.indices where docs[i].courseID == id { docs[i].courseID = nil }
        courses.removeAll { $0.id == id }
        scheduleSave()
    }

    func move(_ doc: UUID, to course: UUID?) {
        guard let i = docs.firstIndex(where: { $0.id == doc }) else { return }
        docs[i].courseID = course
        scheduleSave()
    }

    func trash(_ id: UUID) {
        guard let i = docs.firstIndex(where: { $0.id == id }) else { return }
        docs[i].trashed = .now
        if currentID == id { ensureCurrent() }
        scheduleSave()
    }

    func restore(_ id: UUID) {
        guard let i = docs.firstIndex(where: { $0.id == id }) else { return }
        docs[i].trashed = nil
        scheduleSave()
    }

    func deleteForever(_ id: UUID) {
        docs.removeAll { $0.id == id && $0.trashed != nil }
        scheduleSave()
    }

    func emptyTrash() {
        docs.removeAll { $0.trashed != nil }
        scheduleSave()
    }

    private func ensureCurrent() {
        if let c = current, c.trashed == nil { return }
        if let d = recent(1).first { currentID = d.id } else { newDoc(in: courses.first?.id) }
    }

    // MARK: Disk

    private func load() {
        do {
            let data = try Data(contentsOf: Self.file)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let f = try decoder.decode(LibraryFile.self, from: data)
            courses = f.courses
            docs = f.docs
            currentID = f.currentID
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            seed()
        } catch {
            let aside = Self.folder.appending(path: "bibliotheque-illisible-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.file, to: aside)
            NSLog("Lueur: bibliothèque illisible, mise de côté dans \(aside.path): \(error)")
            seed()
        }
        ensureCurrent()
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            if !backedUp, fm.fileExists(atPath: Self.file.path) {
                let bak = Self.folder.appending(path: "bibliotheque.json.bak")
                try? fm.removeItem(at: bak)
                try fm.copyItem(at: Self.file, to: bak)
                backedUp = true
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(LibraryFile(courses: courses, docs: docs, currentID: currentID)).write(to: Self.file, options: .atomic)
            saveFailed = false
        } catch {
            saveFailed = true
            NSLog("Lueur: échec d'enregistrement: \(error)")
        }
    }

    private func seed() {
        let c = Course(name: "Premiers pas")
        courses = [c]
        docs = [Doc(courseID: c.id, text: Self.welcome)]
        currentID = docs[0].id
        scheduleSave()
    }

    static let welcome = """
    # Bienvenue dans Lueur

    Ici, une seule chose est éclairée : la ligne que tu écris.
    La lampe suit ta main. Le reste attend dans le noir.

    ## Les gestes

    ⌘K   tout chercher, tout faire
    ⌘B   la bibliothèque, rangée par matière
    ⌘L   agrandir la lumière, puis plein jour, puis la lampe
    ⌘⇧L  le plan du devoir : titres et surlignages
    ⌘⇧B  un fond sonore : pluie, blanc doux, brun ou houle
    ⌘E   exporter en PDF, Word ou Markdown
    ⌘/   tous les raccourcis

    ## L'écriture

    Sélectionne un passage, puis clique à deux doigts :
    gras, italique, et six néons pour surligner.
    ==Un passage surligné reste allumé dans le noir.==
    ==bleu==, =={r}rouge==, =={o}orange==, =={j}jaune==, =={v}vert==, =={m}magenta==.

    En début de ligne, tape # puis espace pour un **titre**,
    ## puis espace pour un sous-titre.

    Si Spotify ou Musique joue, le morceau s'écrit en bas à droite
    et avance sur le rail. Survole-le pour changer de piste.
    Le bruit de fond baisse tout seul pendant la musique (⌘, pour régler).

    Efface tout ça quand tu veux. Ou appuie sur ⌘N, et commence.
    """
}
