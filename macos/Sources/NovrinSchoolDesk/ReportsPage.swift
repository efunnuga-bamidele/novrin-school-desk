import AppKit
import NovrinUI
import SchoolCore
import SwiftUI

struct ReportsPage: View {
    @Bindable var model: DeskModel
    let files: Files
    @State private var paper: PaperFile?
    @State private var problem: String?
    @Environment(\.skin) private var skin
    private struct Asked: Equatable { var revision: Int, term: ID, pupil: ID, card: ID }
    var body: some View {
        let d = model.document
        VStack(spacing: 12) {
            Bar(model: model, title: "Report Cards", hasKlass: true) {
                if let c = model.card, d.cards.count > 1 { Choice("Kind of card", d.cards.map { ($0.id, $0.name) }, c.id) { model.cardID = $0 }.frame(maxWidth: 200) }
                if let c = model.card { Button("Change the Card…") { model.sheet = .card(c) }.buttonStyle(.chip) }
            }
            if let k = model.klass, let t = model.term, let b = model.book {
                let roll = b.roll(k.id), who = pupil(roll)
                HStack(alignment: .top, spacing: 14) {
                    Side {
                        Pane(title: t.name) { TermState(model: model, t: t) }
                        Pane(title: "\(k.name), \(Numbers.count(roll.count, "pupil"))") {
                            if roll.isEmpty { Note("Nobody is in this class in \(t.name).") }
                            ForEach(roll) { p in
                                let isOn = p.id == who, m = b.overall(p.id), name = p.name(lastFirst: b.frame.lastFirst)
                                Button { model.pupilID = p.id } label: {
                                    HStack { Text(verbatim: name).font(.system(size: 13, weight: isOn ? .semibold : .regular)).lineLimit(1); Spacer(); Text(Say.mean(m, comma: d.settings.comma)).font(.system(size: 12)).monospacedDigit().foregroundStyle(skin.soft) }
                                        .padding(.horizontal, 8).frame(height: 26).background(isOn ? skin.ink.opacity(0.12) : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect)
                                }
                                .buttonStyle(.plain).accessibilityLabel("\(name), \(Say.mean(m, comma: d.settings.comma))").accessibilityAddTraits(isOn ? .isSelected : [])
                            }
                        }
                    }
                    .frame(minWidth: 300, idealWidth: 330, maxWidth: 350)
                    Pane {
                        Flow {
                            Button("Remarks…") { if let who { model.sheet = .remarks(who) } }
                            Button("Save This One…") { files.saveCards(whole: false) }
                            Button("Print This One…") { files.printCards(whole: false) }
                            Button("Save the Class…") { files.saveCards(whole: true) }
                            Button("Print the Class…") { files.printCards(whole: true) }
                        }
                        .modifier(PaneButton()).disabled(who == nil || model.isBusy)
                        if let problem { Hint(text: problem) }
                        if let paper { PaperView(file: paper) } else { Spacer() }
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
                .onChange(of: Asked(revision: model.editor.revision, term: t.id, pupil: who ?? 0, card: model.card?.id ?? 0), initial: true) { make(b, who) }
            } else { Nothing(text: "Report cards belong to a class in a term. Make both first.", button: "Go to Classes") { model.section = .classes } }
        }
    }
    private func pupil(_ roll: [Pupil]) -> ID? { roll.contains { $0.id == model.pupilID } ? model.pupilID : roll.first?.id }
    private func make(_ b: Book, _ who: ID?) {
        (paper, problem) = (nil, nil)
        guard let who, let c = model.card, let p = CardMaker.page(b, who, c, today: model.today, zone: model.world.zone()) else { return }
        do { paper = PaperFile(try Painter.pdf([p], letter: model.document.settings.letterPaper, title: p.name), name: p.name) } catch { problem = error.localizedDescription }
    }
}
/// Open or closed, and what can be done about it.
struct TermState: View {
    let model: DeskModel, t: Term
    var body: some View {
        if let c = t.closing {
            Note("Closed on \(model.day(at: c.at).long). The cards stay as they are; a correction is noted on them.")
            Flow {
                Button("Open Again…") { model.sheet = .reopen(t.id) }
                if !t.log.isEmpty { Button("Corrections…") { model.sheet = .corrections(t.id) } }
            }
            .modifier(PaneButton())
        } else {
            Note(t.before == nil ? "Open. Close it when the cards are given out: then nothing in it changes by accident." : "Open again since \(model.day(at: t.before!.at).long). What changes until it is closed is noted on the cards.")
            Flow {
                Button("Close \(t.name)…") { close() }
                if !t.log.isEmpty { Button("Corrections…") { model.sheet = .corrections(t.id) } }
            }
            .modifier(PaneButton())
        }
    }
    private func close() {
        // What is not complete is said before
        guard let b = model.book(of: t.id) else { return }
        let all = b.pupils, open = all.count { p in b.results(p).contains { !$0.isFull } }
        let gaps = open == 0 ? "Every result is complete." : "\(Numbers.count(open, "pupil")) of \(all.count) still \(open == 1 ? "has" : "have") a result that is not complete; it stays marked with *."
        model.ask("Close \(t.name)?", gaps + " Afterwards marks, registers and remarks of this term change only with a reason, which is printed on the card. Names, scales and ways of counting are kept as they are now.", "Close Term", isGrave: false) {
            try model.edit { try $0.close(t.id, at: model.moment) }
            return "\(t.name) is closed"
        }
    }
}

/// A PDF that can be drawn.
final class PaperFile: Equatable {
    let name: String, pages: [CGPDFPage]
    init?(_ d: Data, name: String) {
        guard let p = CGDataProvider(data: d as CFData), let f = CGPDFDocument(p) else { return nil }
        self.name = name
        pages = (0..<f.numberOfPages).compactMap { f.page(at: $0 + 1) }
    }
    static func == (a: PaperFile, b: PaperFile) -> Bool { a === b }
}
/// The pages as they will be printed, below each other.
struct PaperView: View {
    let file: PaperFile
    var body: some View {
        GeometryReader { g in
            // The width does not depend on the scroll bar
            let w = max(100, min(760, g.size.width - 24))
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(Array(file.pages.enumerated()), id: \.offset) { n, p in
                        let box = p.getBoxRect(.mediaBox)
                        Canvas { c, size in
                            c.withCGContext { x in
                                x.setFillColor(gray: 1, alpha: 1); x.fill(CGRect(origin: .zero, size: size))
                                x.translateBy(x: 0, y: size.height); x.scaleBy(x: size.width / box.width, y: -size.height / box.height)
                                x.drawPDFPage(p)
                            }
                        }
                        .frame(width: w, height: w * box.height / box.width).background { Rectangle().fill(.white).shadow(color: .black.opacity(0.25), radius: 5, y: 2) }
                        .accessibilityElement().accessibilityLabel("Report card of \(file.name), page \(n + 1) of \(file.pages.count)")
                    }
                }
                .padding(.vertical, 10).padding(.leading, (g.size.width - w) / 2).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
/// The same pages for the printer.
final class PaperPages: NSView {
    let pages: [CGPDFPage], size: CGSize, name: String
    init(_ f: PaperFile) {
        (pages, name) = (f.pages, f.name)
        size = f.pages.first?.getBoxRect(.mediaBox).size ?? CGSize(width: 595, height: 842)
        super.init(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height * CGFloat(max(1, f.pages.count))))
    }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override var isFlipped: Bool { true }
    override func knowsPageRange(_ r: NSRangePointer) -> Bool { r.pointee = NSRange(location: 1, length: max(1, pages.count)); return true }
    override func rectForPage(_ n: Int) -> NSRect { NSRect(x: 0, y: size.height * CGFloat(n - 1), width: size.width, height: size.height) }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        for (n, p) in pages.enumerated() where r.intersects(rectForPage(n + 1)) {
            c.saveGState()
            c.translateBy(x: 0, y: size.height * CGFloat(n + 1)); c.scaleBy(x: 1, y: -1)
            c.drawPDFPage(p)
            c.restoreGState()
        }
    }
    func operation() -> NSPrintOperation {
        let i = NSPrintInfo()
        i.paperSize = size
        i.orientation = size.width > size.height ? .landscape : .portrait
        (i.leftMargin, i.rightMargin, i.topMargin, i.bottomMargin) = (0, 0, 0, 0)
        (i.isHorizontallyCentered, i.isVerticallyCentered) = (false, false)
        (i.horizontalPagination, i.verticalPagination, i.scalingFactor) = (.clip, .clip, 1)
        let o = NSPrintOperation(view: self, printInfo: i)
        o.jobTitle = name
        return o
    }
}
