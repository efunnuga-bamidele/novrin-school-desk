import AppKit
import Foundation
import PDFKit
@testable import SchoolCore
import Testing

@Suite struct ReportCards {
    static let d = Sample.document(plan: false)
    var d: Document { Self.d }
    func page(_ b: Book, _ n: Int, _ c: Card? = nil) -> CardPage { CardMaker.page(b, d.pupils[n].id, c ?? d.cards[0], today: Sample.today, zone: utc)! }
    func all(_ p: CardPage) -> String { String(describing: p.elements) }
    func rows(_ p: CardPage) -> [[String]] { for case .table(let r, _) in p.elements { return r }; return [] }

    @Test func saysWhatItKnows() throws {
        let closed = Book(d, term: d.years[0].terms[0].id)!, open = Book(d, term: d.years[0].terms[1].id)!
        #expect(all(page(closed, 5)).contains("First Term was closed on 14 December 2026. Printed on 10 February 2027.") && all(page(open, 5)).contains("before Second Term was closed: this can still change"))
        // Every result on the card is the one of the book, and has its star
        for n in d.pupils.indices { for b in [closed, open] where b.home(d.pupils[n].id) != nil {
            let r = rows(page(b, n)), res = b.results(d.pupils[n].id)
            #expect(r.count == res.count + 1)
            for (x, y) in zip(r.dropFirst(), res) { let q = r[0].firstIndex(of: "Result")!; #expect(x[q] == (y.rounded.map { Numbers.text($0) + (y.isFull ? "" : "*") } ?? "–")); #expect(x[q + 1] == (y.step?.grade ?? "")) }
        } }
        // No examination yet: the overall result and the position say it
        #expect(all(page(open, 5)).contains("none, because the results are not complete") && all(page(open, 5)).contains("Exam has no marks that count yet"))
    }
    @Test func ownMarksOnly() {
        // The name of nobody else is on a card
        let b = Book(d, term: d.years[0].terms[0].id)!, me = d.pupils[3], text = all(page(b, 3))
        for q in d.pupils where q.id != me.id { #expect(!text.contains(q.name(lastFirst: false))) }
        #expect(text.contains(me.name(lastFirst: false)))
    }
    @Test func correctionIsPrinted() throws {
        var e = try Editor(d)
        let t = d.years[0].terms[0].id, c = d.courses[0], w = c.works.first { $0.term == t }!, p = d.pupils[3].id, q = d.pupils[5].id
        try e.correct(t, reason: "Ada’s paper was found", at: 1_800_000_000) { try $0.set(.points(w.highest), pupil: p, work: w.id, course: c.id) }
        let b = Book(e.document, term: t)!
        func text(_ i: ID) -> String { String(describing: CardMaker.page(b, i, d.cards[0], today: Sample.today, zone: utc)!.elements) }
        #expect(text(p).contains("Reason: Ada’s paper was found") && text(p).contains("Corrected on"))
        #expect(!text(q).contains("Ada’s") && !text(q).contains("average of the class"))
    }
    func pdf(_ p: [CardPage], letter: Bool = false) throws -> PDFDocument { try #require(PDFDocument(data: Painter.pdf(p, letter: letter, title: "Cards"))) }
    func text(_ p: PDFDocument) -> String { (0..<p.pageCount).compactMap { p.page(at: $0)?.string }.joined(separator: "\n") }
    func squeezed(_ s: String) -> String { Words.fold(s).filter { !$0.isWhitespace } }

    @Test func onPaper() throws {
        let b = Book(d, term: d.years[0].terms[0].id)!, k = b.frame.classes[0].id
        let pages = b.roll(k).map { CardMaker.page(b, $0.id, d.cards[0], today: Sample.today, zone: utc)! }, f = try pdf(pages), s = squeezed(text(f))
        for p in b.roll(k) { #expect(s.contains(squeezed(p.name(lastFirst: false))), "\(p.first)") }
        #expect(f.pageCount >= pages.count)
        for p in pages.prefix(4) { let one = squeezed(text(try pdf([p]))); for r in rows(p) { for c in r where !c.isEmpty { #expect(one.contains(squeezed(c)), "\(c)") } } }
    }
    /// Much text goes on over the page; nothing is cut.
    @Test func longOnes() throws {
        let words = (0..<700).map { "word\($0)" }
        var many = d.cards[0]
        many.blocks.append(Block(id: 9_000_001, .text, text: words.joined(separator: " ")))
        many.blocks += (0..<20).map { Block(id: 9_000_100 + $0, .signatures, text: "One\nTwo\nThree\nFour") }
        let b = Book(d, term: d.years[0].terms[0].id)!, f = try pdf([page(b, 4, many)], letter: true), s = squeezed(text(f))
        #expect(f.pageCount > 2 && words.allSatisfy { s.contains($0.uppercased()) } && s.contains("PAGE2OF\(f.pageCount)"))
        // A table with very many and very long columns
        let wide = (0..<120).map { r in (0..<14).map { "R\(r)C\($0)" } }, g = try #require(PDFDocument(data: Painter.table("T", "", wide, letter: false, isWide: true)))
        let t = squeezed(text(g))
        #expect(wide.joined().allSatisfy { t.contains($0) } && g.pageCount > 1)
        let huge = page(b, 4).elements.map { e -> CardPage.Element in if case .table(let r, let l) = e { return .table(r.map { $0.map { $0 + String(repeating: "W", count: 180) } }, left: l) }; return e }
        #expect(try pdf([CardPage(pupil: 1, name: "x", elements: huge)]).pageCount >= 1)
    }
    @Test func logos() throws {
        #expect(refusal { _ = try Logo.read(Data("no picture".utf8)) }.contains("not a picture"))
        let l = try Logo.read(d.school.logo!)
        #expect(l.count <= Limits.logo && NSBitmapImageRep(data: l)?.pixelsWide == 300)
        let big = CGContext(data: nil, width: 4000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        #expect(NSBitmapImageRep(data: try Logo.read(Logo.png(big)))?.pixelsWide == 900)
    }
    /// Pictures of cards to look at, only when asked for.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_PICTURES"] != nil)) func pictures() throws {
        let place = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NOVRIN_PICTURES"]!)
        var e = try Editor(d)
        let t = d.years[0].terms
        try e.correct(t[0].id, reason: "The paper was counted wrongly", at: 1_801_000_000) { try $0.set(.points(1000), pupil: d.pupils[4].id, work: d.courses[0].works[0].id, course: d.courses[0].id) }
        var rich = d.cards[0]
        rich.blocks[3].extras = Block.Extra.allCases
        for (n, i, term, card) in [("long", 4, 0, d.cards[0]), ("open", 1, 1, d.cards[0]), ("moved", 7, 1, rich), ("rich", 0, 0, rich)] {
            let p = CardMaker.page(Book(e.document, term: t[term].id)!, d.pupils[i].id, card, today: Sample.today, zone: utc)!
            let f = try pdf([p])
            for q in 0..<f.pageCount {
                let page = f.page(at: q)!, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1190, pixelsHigh: 1684, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!, c = NSGraphicsContext(bitmapImageRep: r)!.cgContext
                c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: 1190, height: 1684)); c.scaleBy(x: 2, y: 2); page.draw(with: .mediaBox, to: c)
                try r.representation(using: .png, properties: [:])!.write(to: place.appendingPathComponent("card-\(n)-\(q + 1).png"))
            }
        }
    }
}

/// How long it takes with a large school. Nothing here fails because the Mac is busy.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["NOVRIN_MEASURE"] != nil)) struct Large {
    func time<T>(_ what: String, _ body: () throws -> T) rethrows -> T { let s = ContinuousClock.now, r = try body(); print("MEASURE \(what): \(s.duration(to: .now))"); return r }
    @Test func measure() throws {
        let d = time("make it, with timetable") { Sample.document(big: true) }
        print("MEASURE \(d.pupils.count) pupils, \(d.classes.count) classes, \(d.courses.reduce(0) { $0 + $1.works.reduce(0) { $0 + $1.marks.count } }) marks, \(d.classes.reduce(0) { $0 + $1.registers.reduce(0) { $0 + $1.entries.count } }) entries, \(d.plans[0].lessons.count) of \(d.plans[0].wants.reduce(0) { $0 + $1.count }) lessons")
        #expect(d.pupils.count == 2000 && d.classes.count == 60)
        let data = try time("encode") { try FileFormat.encode(d) }
        print("MEASURE bytes \(data.count)")
        let back = try time("decode and check") { try FileFormat.decode(data) }
        #expect(back == d)
        let folder = Folder(), k = Keeper(folder: folder.url)
        _ = k.load()
        _ = try time("save") { try k.save(d, revision: 1) }
        _ = try time("set password") { try k.protect("a long secret 12", d, revision: 2) }
        _ = try time("save encrypted") { try k.save(d, revision: 3) }
        var e = try time("check") { try Editor(d) }
        let term = d.years[0].terms[1], c = d.courses[300], w = c.works.first { $0.term == term.id }!, p = ID(w.marks.all[0].pupil)
        try time("one mark") { try e.change("Mark") { try $0.set(.points(700), pupil: p, work: w.id, course: c.id) } }
        try time("one more mark") { try e.change("Mark") { try $0.set(.points(750), pupil: p, work: w.id, course: c.id) } }
        let b = time("book") { Book(e.document, term: term.id)! }
        time("a class, all results") { for q in b.roll(c.klass) { _ = b.results(q.id); _ = b.position(q.id); _ = b.attendance(q.id) } }
        let first = d.years[0].terms[0].id
        try time("correction in a closed term") { try e.correct(first, reason: "r", at: 1) { try $0.set(.points(100), pupil: p, work: c.works[0].id, course: c.id) } }
        try time("close a term") { try e.close(term.id, at: 1) }
        try time("open it again") { try e.reopen(term.id, reason: "r", at: 1) }
        let cards = time("cards of a class") { b.roll(c.klass).map { CardMaker.page(b, $0.id, d.cards[0], today: Sample.today, zone: utc)! } }
        _ = try time("PDF of \(cards.count)") { try Painter.pdf(cards, letter: false, title: "x") }
        _ = time("export all") { Export.all(d, term: term.id, today: Sample.today) }
        _ = time("clashes") { Timetable.clashes(d.plans[0], d, today: Sample.today) }
    }
}
