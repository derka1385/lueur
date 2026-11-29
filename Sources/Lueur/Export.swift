import AppKit
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case pdf, docx, md, txt
    var id: String { rawValue }
    var label: String {
        switch self {
        case .pdf: "PDF"
        case .docx: "Word"
        case .md: "Markdown"
        case .txt: "texte brut"
        }
    }
    var detail: String {
        switch self {
        case .pdf: "A4, prêt à rendre"
        case .docx: ".docx, modifiable"
        case .md: "garde le balisage, pour Notion ou Obsidian"
        case .txt: "sans mise en forme"
        }
    }
    var type: UTType {
        switch self {
        case .pdf: .pdf
        case .docx: UTType("org.openxmlformats.wordprocessingml.document") ?? .data
        case .md: UTType(filenameExtension: "md") ?? .plainText
        case .txt: .plainText
        }
    }
}

enum Export {
    static func run(_ doc: Doc, as format: ExportFormat, window: NSWindow?) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = doc.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + "." + format.rawValue
        panel.allowedContentTypes = [format.type]
        panel.canCreateDirectories = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try write(doc.text, as: format, to: url)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "L'export n'a pas pu être enregistré."
                alert.runModal()
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    static func write(_ text: String, as format: ExportFormat, to url: URL) throws {
        switch format {
        case .md:
            try Markup.markdown(text).write(to: url, atomically: true, encoding: .utf8)
        case .txt:
            try Markup.paper(text).string.write(to: url, atomically: true, encoding: .utf8)
        case .docx:
            let a = Markup.paper(text)
            let data = try a.data(from: NSRange(location: 0, length: a.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
            try data.write(to: url, options: .atomic)
        case .pdf:
            try pdf(Markup.paper(text), to: url)
        }
    }

    /// Paginated A4 with 2.5 cm margins, through the print system.
    private static func pdf(_ text: NSAttributedString, to url: URL) throws {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        info.topMargin = 72; info.bottomMargin = 72; info.leftMargin = 72; info.rightMargin = 72
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let tv = NSTextView(usingTextLayoutManager: false)
        tv.frame = NSRect(x: 0, y: 0, width: width, height: 100)
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textStorage?.setAttributedString(text)
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            lm.ensureLayout(for: tc)
            tv.setFrameSize(NSSize(width: width, height: ceil(lm.usedRect(for: tc).height) + 4))
        }
        let op = NSPrintOperation(view: tv, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        guard op.run() else { throw CocoaError(.fileWriteUnknown) }
    }
}
