import Foundation
@testable import SchoolCore
import Testing

@Suite struct ClosingTerms {
    struct School { var s: Small, e: Editor, k = 0, other = 0, m = 0, c = 0, w = 0, p: [ID] = [] }
    func school() throws -> School {
        var s = Small(parts: [("All", 100, false)], steps: [Step(7000, "A"), Step(0, "B")])
        s.d.settings.positions = true
        let k = s.klass("1"), o = s.klass("2"), m = s.subject("Maths"), c = s.course(k, m), p = (0..<3).map { s.pupil("P\($0)", k) }
        let w = s.work(c, highest: 10000, title: "Test", [p[0]: .points(9000), p[1]: .points(8000), p[2]: .points(6000)])
        s.work(c, term: 1, highest: 10000, title: "Next", [p[0]: .points(5000), p[1]: .points(5000), p[2]: .points(5000)])
        try s.d.set(p.map { ($0, Presence(.present)) }, klass: k, day: s.day(1))
        s.d.set(remark: "Good", slot: 0, pupil: p[0], term: s.terms[0])
        var e = try Editor(s)
        try e.close(s.terms[0], at: 1_800_000_000)
        return School(s: s, e: e, k: k, other: o, m: m, c: c, w: w, p: p)
    }
    func facts(_ x: School, _ n: Int, _ t: Int = 0) -> Facts { Book(x.e.document, term: x.s.terms[t])!.facts(x.p[n]) }

    @Test func nothingTouchesIt() throws {
        var x = try school()
        let before = (0..<3).map { facts(x, $0) }, r = x.e.revision
        let (p, w, c, k, s) = (x.p, x.w, x.c, x.k, x.s)
        let tries: [(inout Document) throws -> Void] = [
            { try $0.set(.points(100), pupil: p[0], work: w, course: c) }, { try $0.set(nil, pupil: p[0], work: w, course: c) },
            { try $0.set([(p[0], Presence(.absent))], klass: k, day: s.day(1)) }, { try $0.set([(p[0], Presence(.absent))], klass: k, day: s.day(2)) },
            { $0.set(remark: "Bad", slot: 0, pupil: p[0], term: s.terms[0]) }, { $0.set(remark: "New", slot: 1, pupil: p[1], term: s.terms[0]) },
            { d in try d.update(course: c) { $0.works.removeAll { $0.id == w } } }, { d in try d.update(course: c) { $0.works[0].highest = 20000 } },
            { d in try d.update(course: c) { $0.works[0].term = s.terms[1]; $0.works[0].day = s.day(101) } }, { d in try d.update(course: c) { $0.works[1].term = s.terms[0]; $0.works[1].day = s.day(5) } },
            { d in d.courses.remove(c) }, { d in var y = d.years[0]; y.terms[0].to = s.day(80); d.years.put(y) }, { d in var y = d.years[0]; y.terms[0].closing = nil; d.years.put(y) },
            { d in var y = d.years[0]; y.terms.removeFirst(); d.years.put(y) },
        ]
        for (n, t) in tries.enumerated() { #expect(refusal { try x.e.change("Try", t) }.contains("T1 is closed"), "try \(n)") }
        #expect(x.e.revision == r && (0..<3).map { facts(x, $0) } == before)
    }
    /// Whatever changes around it, an old card stays what it was.
    @Test func framed() throws {
        var x = try school()
        let before = (0..<3).map { facts(x, $0) }
        let (p, c, k, m, o, s) = (x.p, x.c, x.k, x.m, x.other, x.s)
        try x.e.change("All kinds") { d in
            var y = d.scales[0]; y.steps = [Step(9500, "Top"), Step(0, "Low")]; d.scales.put(y)
            var n = d.countings[0]; n.missingIsZero = false; d.countings.put(n)
            var j = d.subjects[id: m]!; j.name = "Numbers"; d.subjects.put(j)
            var q = d.classes[id: k]!; q.name = "One"; d.classes.put(q)
            try d.update(course: c) { $0.weight = 300 }
            d.settings.positions = false
            try d.move(p[1], to: o, from: s.day(105))
            var z = d.pupils[id: p[2]]!; z.last = "Married"; d.pupils.put(z)
        }
        #expect((0..<3).map { facts(x, $0) } == before)
        #expect(facts(x, 0, 1).lines[0].text == "50 Low" && Book(x.e.document, term: s.terms[1])!.home(p[1]) == o)
        // A counting of its own for the course: the marks of the closed term stay where they are
        try x.e.change("Counting") { d in let i = d.number(); d.countings.put(Counting(id: i, name: "New", parts: [Part(id: d.number(), name: "all", weight: 100)])); try d.count(course: c, by: i) }
        #expect((0..<3).map { facts(x, $0) } == before)
        #expect(Book(x.e.document, term: s.terms[1])!.result(p[0], subject: m)!.isFull)
    }
    @Test func correction() throws {
        var x = try school()
        let (p, w, c, s) = (x.p, x.w, x.c, x.s)
        #expect(refusal { try x.e.correct(s.terms[0], reason: "  ", at: 5) { try $0.set(.points(9500), pupil: p[2], work: w, course: c) } }.contains("Write why"))
        try x.e.correct(s.terms[0], reason: "Counted wrongly", at: 5) { try $0.set(.points(9500), pupil: p[2], work: w, course: c) }
        let log = x.e.document.years[0].terms[0].log
        // The others lose a place by it, which their cards say too
        #expect(log.map(\.pupil) == p)
        #expect(log.map(\.reason) == [Correction.elsewhere, Correction.elsewhere, "Counted wrongly"] && log.allSatisfy { $0.at == 5 })
        #expect(log[2].text.contains("Maths, Test: 60 → 95") && log[2].text.contains("Maths: 60 B → 95 A") && log[2].text.contains("Position: 3 of 3 → 1 of 3"))
        #expect(log[0].text.contains("Position: 1 of 3 → 2 of 3") && !log[0].text.contains("Test:"))
        #expect(x.e.document.years[0].terms[1].log.isEmpty)
        // A change of something else at the same time is refused
        #expect(refusal { try x.e.correct(s.terms[0], reason: "x", at: 6) { d in try d.update(course: c) { $0.works[0].weight = 5 } } }.contains("closed"))
        // Also later closed terms, through the year so far
        try x.e.close(s.terms[1], at: 7)
        try x.e.correct(s.terms[0], reason: "Again", at: 8) { try $0.set(.missing, pupil: p[0], work: w, course: c) }
        let later = x.e.document.years[0].terms[1].log
        #expect(later.map(\.pupil).contains(p[0]) && later.first { $0.pupil == p[0] }!.text.contains("year so far"))
        // Undo takes the note away with the change
        _ = x.e.undo()
        #expect(x.e.document.years[0].terms[1].log.isEmpty && Book(x.e.document, term: s.terms[0])!.result(p[0], subject: x.m)!.rounded == 9000)
    }
    @Test func inOrderAndOpenAgain() throws {
        var x = try school()
        let (p, w, c, s) = (x.p, x.w, x.c, x.s)
        #expect(refusal { try x.e.close(s.terms[2], at: 1) }.contains("Close T2 first"))
        try x.e.close(s.terms[1], at: 1)
        #expect(refusal { try x.e.reopen(s.terms[0], reason: "r", at: 2) }.contains("Open T2 first"))
        try x.e.reopen(s.terms[1], reason: "r", at: 2)
        try x.e.reopen(s.terms[0], reason: "Wrong list", at: 3)
        try x.e.change("Mark") { try $0.set(.points(1000), pupil: p[1], work: w, course: c) }
        try x.e.close(s.terms[0], at: 4)
        let log = x.e.document.years[0].terms[0].log
        #expect(log.first == Correction(at: 3, pupil: 0, reason: "Wrong list", lines: [Correction.Line(.term, "Opened again")]))
        #expect(log.first { $0.pupil == p[1] }!.text.contains("Maths: 80 A → 10 B") && log.first { $0.pupil == p[0] }!.text == "Maths, average of the class: 77 → 53")
        #expect(log.first { $0.pupil == p[1] }!.reason == "Wrong list" && log.first { $0.pupil == p[0] }!.reason == Correction.elsewhere)
        #expect(x.e.document.years[0].terms[0].before == nil)
    }
    @Test func erase() throws {
        var x = try school()
        let p = x.p
        #expect(try x.e.erase(p[1]))
        let d = x.e.document, b = Book(d, term: x.s.terms[0])!
        // The others keep their places; nothing with the name is left
        #expect(b.position(p[2]).place == 3 && b.position(p[0]).place == 1)
        let text = String(decoding: try FileFormat.encode(d), as: UTF8.self)
        #expect(d.pupils[id: p[1]]!.isErased && !text.contains("\"P1\""))
        #expect(d.courses[0].works[1].marks[p[1]] == nil && d.courses[0].works[0].marks[p[1]] == .points(8000))
        // Nothing closed: gone without a trace
        var s = Small(); let k = s.klass("1"), q = s.pupil("Q", k), c = s.course(k, s.subject("M")); s.work(c, [q: .points(5)])
        var e = try Editor(s)
        #expect(try !e.erase(q)); #expect(e.document.pupils.isEmpty && e.document.courses[0].works[0].marks.isEmpty)
        _ = e.undo(); #expect(e.document.pupils.count == 1)
        // With the year go those without a name
        try x.e.removeYear(x.s.year)
        #expect(x.e.document.pupils.map(\.id) == [p[0], p[2]])
    }
    @Test func undoAndNumbers() throws {
        var x = try school()
        let start = x.e.document
        for n in 0..<250 { try x.e.change("C\(n)") { d in let i = d.number(); d.rooms.put(Room(id: i, name: "R\(n)")) } }
        var steps = 0
        while x.e.undo() != nil { steps += 1 }
        #expect(steps == 200)
        while x.e.redo() != nil {}
        #expect(x.e.document.rooms.count == 250)
        // A number is never used again, not even after undo
        let last = x.e.document.rooms.last!.id
        _ = x.e.undo()
        try x.e.change("New") { d in let i = d.number(); d.rooms.put(Room(id: i, name: "N")) }
        #expect(x.e.document.rooms.last!.id > last && x.e.redoTitle == nil && start.rooms.isEmpty)
    }
    /// What is wrong is refused as a whole.
    @Test func refusals() throws {
        var x = try school()
        let (p, c, k, s) = (x.p, x.c, x.k, x.s), d = x.e.document
        let w = d.courses[0].works[1].id
        let tries: [(String, (inout Document) throws -> Void)] = [
            ("more than the highest", { try $0.set(.points(10001), pupil: p[0], work: w, course: c) }),
            ("two classes at once", { var q = $0.pupils[id: p[0]]!; q.stays.append(Stay(klass: k, from: s.day(3))); $0.pupils.put(q) }),
            ("needs a name", { var q = $0.pupils[id: p[0]]!; (q.first, q.last) = ("", " "); $0.pupils.put(q) }),
            ("lowest grade must begin at 0", { var q = $0.scales[0]; q.steps = [Step(100, "A")]; $0.scales.put(q) }),
            ("begin lower", { var q = $0.scales[0]; q.steps = [Step(100, "A"), Step(100, "B"), Step(0, "C")]; $0.scales.put(q) }),
            ("only once", { let i = $0.number(); $0.courses.put(Course(id: i, klass: k, subject: $0.subjects[0].id, counting: $0.countings[0].id)) }),
            ("outside", { d in try d.update(course: c) { $0.works[1].day = s.day(95) } }),
            ("overlap", { var y = $0.years[0]; y.terms[2].from = s.day(150); $0.years.put(y) }),
            ("its scale", { $0.scales.remove($0.scales[0].id) }),
            ("not there", { $0.pupils.remove(p[0]) }),
            ("marks or registers", { try $0.remove(klass: k) }), ("marks or registers", { try $0.remove(course: c) }),
            ("part that the counting does not have", { d in var q = d.countings[0]; q.parts = [Part(id: d.number(), name: "Z", weight: 1)]; d.countings.put(q) }),
        ]
        for (word, t) in tries { let r = refusal { try x.e.change("Try", t) }; #expect(r.contains(word), "“\(r)” for “\(word)”") }
        #expect(x.e.document == d)
    }
    @Test func copyToNextYear() throws {
        var x = try school()
        let s = x.s
        try x.e.change("Year") { d in
            let y = Year(id: d.number(), name: "27/28", from: s.day(330), to: s.day(600))
            d.years.put(y)
            d.plans.put(Plan(id: d.number(), year: s.year, name: "P", from: s.day(0), periods: Start.periods(&d)))
            var p = d.plans[0]; p.lessons = [Lesson(id: d.number(), course: d.courses[0].id, teacher: 0, room: 0, day: 1, period: p.periods[0].id, weeks: 1)]; d.plans.put(p)
            d.copyClasses(from: s.year, to: y.id)
        }
        let d = x.e.document, y = d.years[1].id
        #expect(d.classes(of: y).map(\.name) == ["1", "2"] && d.courses(of: d.classes(of: y)[0].id).first!.works.isEmpty)
        #expect(d.plans.count == 2 && d.plans[1].lessons.count == 1 && d.plans[1].span(d.plans[1].lessons[0]) == 0..<1)
    }
    /// The reason for opening a term again is not printed on the card of a child whose own entries did not change.
    @Test func reasonStaysWithItsChild() throws {
        var s = Small(parts: [("All", 100, false)]); s.d.settings.positions = true
        let k = s.klass("1"), c = s.course(k, s.subject("Maths")), a = s.pupil("Ada", k), b = s.pupil("Bola", k), t = s.terms[0], w = s.work(c, [a: .points(500), b: .points(700)])
        var e = try Editor(s); try e.close(t, at: 1_800_000_000)
        try e.reopen(t, reason: "Ada was ill", at: 1_800_000_001)
        try e.change("x") { try $0.set(.points(900), pupil: a, work: w, course: c); $0.set(remark: "Well done", slot: 0, pupil: a, term: t) }
        try e.close(t, at: 1_800_000_002)
        func notes(_ p: ID, _ blocks: [Block]) -> String { "\(CardMaker.page(Book(e.document, term: t)!, p, Card(id: 1, name: "C", blocks: blocks), today: s.day(95), zone: utc)!.elements.last!)" }
        // Only marks: nothing is said about a position that this card does not show
        #expect(!notes(b, [Block(.marks)]).contains("Corrected"))
        let full = notes(b, [Block(.marks), Block(.overall)])
        #expect(full.contains("Position: 1 of 2 → 2 of 2") && full.contains(Correction.elsewhere) && !full.contains("ill"))
        let own = notes(a, [Block(.marks), Block(.remark)])
        #expect(own.contains("Maths: 50 → 90") && own.contains("Ada was ill") && own.contains("Remark (Class teacher) changed") && !own.contains("Position"))
        #expect(!notes(a, [Block(.marks), Block(.remark, slot: 1)]).contains("Remark ("))
    }
    @Test func subjectsWithOneName() throws {
        var s = Small(parts: [("All", 100, false)])
        let k = s.klass("1"), c = s.course(k, s.subject("Art")), c2 = s.course(k, s.subject("Art")), a = s.pupil("Ada", k), b = s.pupil("Bola", k)
        s.work(c, [a: .points(500), b: .points(500)]); let w = s.work(c2, [a: .points(900), b: .points(900)])
        var e = try Editor(s); try e.close(s.terms[0], at: 1)
        try e.correct(s.terms[0], reason: "typo", at: 2) { try $0.set(.points(800), pupil: a, work: w, course: c2) }
        let log = e.document.years[0].terms[0].log
        #expect(log.first { $0.pupil == a }!.lines.filter { $0.kind == .result }.map(\.text) == ["Art: 90 → 80"])
        #expect(log.first { $0.pupil == b }!.lines.map(\.kind) == [.classAverage])
    }
}
extension Correction { var text: String { lines.map(\.text).joined() } }
