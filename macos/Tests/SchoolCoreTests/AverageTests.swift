import Foundation
@testable import SchoolCore
import Testing

@Suite struct Averages {
    // MARK: Against a second calculation, made in Python from the design

    struct Case: Decodable {
        struct Part: Decodable { var name: String, weight: Int, byPoints: Bool }
        struct Counting: Decodable { var zero: Bool, parts: [Part] }
        enum Entry: Decodable { case points(Int), word(String)
            init(from d: any Decoder) throws { let c = try d.singleValueContainer(); if let n = try? c.decode(Int.self) { self = .points(n) } else { self = .word(try c.decode(String.self)) } }
            var mark: Mark { switch self { case .points(let n): .points(n); case .word("m"): .missing; default: .excused } }
        }
        struct Work: Decodable { var part: Int, day: Int, highest: Int, weight: Int, marks: [String: Entry] }
        struct Course: Decodable { var klass: Int, subject: Int, counting: Int, weight: Int, without: [Int], works: [Work] }
        struct Answer: Decodable { let exact: [Int]?; let rounded: Int?; let full: Bool; let trouble: Bool? }
        struct Pupil: Decodable { let home: Int; let subjects: [String: Answer]; let overall: Answer; let position: Int?; let of: Int }
        var countings: [Counting], places: [Int], pupils: [[[Int?]]], courses: [Course], results: [Pupil]
    }
    @Test func sameAsSecondCalculation() throws {
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: Bundle.module.url(forResource: "averages", withExtension: "json")!))
        var compared = 0
        for (number, z) in cases.enumerated() {
            var s = Small()
            let countings = z.countings.map { c in s.addCounting(c.parts.map { ($0.name, $0.weight, $0.byPoints) }, zero: c.zero) }
            let scales = z.places.map { p in let i = s.d.number(); s.d.scales.put(Scale(id: i, name: "P\(p)", places: p, steps: [])); return i }
            let k = [s.klass("A", scale: scales[0]), s.klass("B", scale: scales[1])], subjects = (0..<3).map { s.subject("S\($0)") }
            let pupils = z.pupils.enumerated().map { n, stays in
                var p = Pupil(id: s.d.number(), first: "P\(n)", last: "X")
                p.stays = stays.map { Stay(klass: k[$0[0]!], from: s.day($0[1]!), to: $0[2].map(s.day)) }
                s.d.pupils.put(p)
                return p.id
            }
            for c in z.courses {
                let i = s.course(k[c.klass], subjects[c.subject], counting: countings[c.counting])
                var x = s.d.courses[id: i]!
                (x.weight, x.without) = (c.weight, c.without.map { pupils[$0] })
                s.d.courses.put(x)
                for w in c.works { s.work(i, part: w.part, day: w.day, highest: w.highest, weight: w.weight, Dictionary(uniqueKeysWithValues: w.marks.map { (pupils[Int($0)!], $1.mark) })) }
            }
            try Check.document(s.d)
            let b = s.book()
            for (n, want) in z.results.enumerated() {
                let p = pupils[n], got = b.results(p)
                #expect(b.home(p) == k[want.home])
                #expect(Set(got.map(\.subject)) == Set(want.subjects.keys.map { subjects[Int($0)!] }), "school \(number), pupil \(n)")
                for (name, r) in want.subjects {
                    guard let g = b.result(p, subject: subjects[Int(name)!]) else { continue }
                    #expect(g.rounded == r.rounded, "school \(number), pupil \(n), subject \(name)")
                    #expect(g.isFull == r.full, "school \(number), pupil \(n), subject \(name): \(g.gaps)")
                    #expect((g.trouble != nil) == (r.trouble ?? false))
                    if let e = r.exact { #expect(g.exact == Exact(e[0], e[1])) }
                    compared += 1
                }
                let o = b.overall(p)
                #expect(o.rounded == want.overall.rounded && o.isFull == want.overall.full, "school \(number), pupil \(n), overall")
                if let e = want.overall.exact { #expect(o.exact == Exact(e[0], e[1])) }
                let q = b.position(p)
                #expect(q.place == want.position && q.of == want.of, "school \(number), pupil \(n), position")
            }
        }
        #expect(compared > 5000)
    }

    // MARK: By hand

    @Test func byHand() {
        // Tests 40: 15 of 20 (weight 1) and 30 of 50 (weight 2) = (0.75 + 1.2) / 3 = 0.65. Exam 60: 72 of 100.
        // 0.65 × 40 + 0.72 × 60 = 26 + 43.2 = 69.2
        var s = Small(places: 1)
        let k = s.klass("1"), m = s.subject("M"), p = s.pupil("A", k), c = s.course(k, m)
        s.work(c, highest: 2000, [p: .points(1500)]); s.work(c, highest: 5000, weight: 200, [p: .points(3000)]); s.work(c, part: 1, highest: 10000, [p: .points(7200)])
        let r = s.book().result(p, subject: m)!
        #expect(r.exact == Exact(692, 10)); #expect(r.rounded == 6920); #expect(r.isFull)
        #expect(Say.part(r.parts[0], places: 2) == "26" && Say.part(r.parts[1], places: 2) == "43.2")
    }
    @Test func nigerianByPoints() {
        // CA: 8 of 10, 13 of 20, 7 of 10 = 28 of 40; exam 41 of 60 = 69 of 100
        var s = Small(parts: [("CA", 4000, true), ("Exam", 6000, true)])
        let k = s.klass("1"), m = s.subject("M"), p = s.pupil("A", k), c = s.course(k, m)
        s.work(c, [p: .points(800)]); s.work(c, highest: 2000, [p: .points(1300)]); s.work(c, [p: .points(700)]); s.work(c, part: 1, highest: 6000, [p: .points(4100)])
        #expect(s.book().result(p, subject: m)!.exact == Exact(69))
    }
    /// Zero, missing, excused and not entered never become each other.
    @Test func fourKinds() {
        func one(_ m: Mark?, zero: Bool) -> SchoolCore.Result {
            var s = Small(parts: [("All", 10000, false)], zero: zero)
            let k = s.klass("1"), j = s.subject("M"), p = s.pupil("A", k), c = s.course(k, j)
            s.work(c, [p: .points(800)]); s.work(c, title: "Second", m.map { [p: $0] } ?? [:])
            return s.book().result(p, subject: j)!
        }
        for zero in [true, false] {
            #expect(one(.points(0), zero: zero).rounded == 4000 && one(.points(0), zero: zero).isFull)
            #expect(one(.missing, zero: zero).rounded == (zero ? 4000 : 8000) && one(.missing, zero: zero).isFull)
            #expect(one(.excused, zero: zero).rounded == 8000 && one(.excused, zero: zero).isFull)
            #expect(one(nil, zero: zero).rounded == 8000 && !one(nil, zero: zero).isFull)
        }
        #expect([Mark.points(0), .missing, .excused, nil].map { Say.mark($0) } == ["0", "M", "E", "–"])
        #expect(one(.missing, zero: true).parts[0].works[1].use == .missingAsZero)
        #expect(one(.missing, zero: false).parts[0].works[1].use == .missingLeftOut)
        #expect(one(nil, zero: true).gaps == ["Second is not entered yet"])
    }
    @Test func emptyPartsAreSaid() {
        var s = Small()
        let k = s.klass("1"), m = s.subject("M"), a = s.pupil("A", k), b = s.pupil("B", k), c = s.course(k, m)
        s.work(c, [a: .points(500), b: .points(900)])
        #expect(s.book().result(a, subject: m)!.gaps == ["Exam has no marks that count yet"])
        #expect(s.book().result(a, subject: m)!.rounded == 5000)
        s.work(c, part: 1, [a: .excused, b: .points(700)])
        let r = s.book().result(a, subject: m)!
        #expect(r.gaps == ["Exam is excused"] && !r.isFull && r.weights == (4000, 10000))
        #expect(s.book().result(b, subject: m)!.rounded == 7800)
        // A work that does not count is not an excused one
        let z = s.subject("Z"), y = s.course(k, z)
        s.work(y, [a: .points(500)]); s.work(y, part: 1, weight: 0, [a: .points(700)])
        #expect(s.book().result(a, subject: z)!.gaps == ["Exam has no marks that count yet"])
        // No marks at all is not zero
        let n = s.subject("N"); _ = s.course(k, n)
        #expect(s.book().result(a, subject: n)!.rounded == nil)
        #expect(s.book().overall(a).rounded == 5000 && !s.book().overall(a).isFull)
    }
    @Test func roundingAndGradesAtTheEdge() {
        let steps = [Step(7000, "A"), Step(6950, "A−"), Step(5000, "C"), Step(0, "F")]
        func one(_ points: Int, _ highest: Int, places: Int) -> (Int?, String?) {
            var s = Small(parts: [("All", 100, false)], places: places, steps: steps)
            let k = s.klass("1"), m = s.subject("M"), p = s.pupil("A", k), c = s.course(k, m)
            s.work(c, highest: highest, [p: .points(points)])
            let r = s.book().result(p, subject: m)!
            return (r.rounded, r.step?.grade)
        }
        #expect(one(6950, 10000, places: 0) == (7000, "A"))
        #expect(one(6949, 10000, places: 0) == (6900, "C"))
        #expect(one(6950, 10000, places: 1) == (6950, "A−"))
        #expect(one(6944, 10000, places: 1) == (6940, "C"))
        #expect(one(6945, 10000, places: 1) == (6950, "A−"))
        #expect(one(6999, 10000, places: 2) == (6999, "A−"))
        #expect(one(0, 10000, places: 0) == (0, "F"))
        #expect(one(10000, 10000, places: 0) == (10000, "A"))
        // 2/3 and 1/3, and a half that a binary number would miss: 1.005 of 100
        #expect(one(200, 300, places: 2).0 == 6667 && one(100, 300, places: 2).0 == 3333)
        #expect(Exact(1005, 1000).rounded(places: 2) == 101)
        // Seven thirds of a tenth: 0.1 + 0.2 = 0.3 exactly
        #expect(Exact(1, 10) + Exact(2, 10) == Exact(3, 10))
    }
    @Test func largeFractions() {
        var a = Exact(0)
        let primes = [9973, 9967, 9949, 9941, 9931, 9929, 9923, 9907, 9901, 9887]
        for p in primes { a = a + Exact(1, p) }
        var b = Exact(0)
        for p in primes.reversed() { b = b + Exact(1, p) }
        #expect(a == b)
        #expect((a * Exact(1_000_000) / 10).rounded(places: 0) == 10_081 * 0 + (a * Exact(100_000)).rounded(places: 0))
        #expect(a != a + Exact(1, 1_000_000_007))
        #expect(Exact(1, 3).words == "1⁄3 = 0.333333…" && Exact(5, 2).words == "5⁄2 = 2.5" && Exact(70).words == "70")
    }
    /// The overall average comes from the exact ones: 69.5 and 69.5 make 69.5, not 70.
    @Test func overallFromExact() {
        var s = Small(parts: [("All", 100, false)], places: 0)
        let k = s.klass("1"), p = s.pupil("A", k)
        for (n, x) in [("M", 6950), ("N", 6850)] { let j = s.subject(n), c = s.course(k, j); s.work(c, highest: 10000, [p: .points(x)]) }
        #expect(s.book().results(p).map(\.rounded) == [7000, 6900])
        #expect(s.book().overall(p).exact == Exact(69) && s.book().overall(p).rounded == 6900)
        // Weight 0: the subject is shown and does not count
        let j = s.subject("O"), c = s.course(k, j)
        s.work(c, highest: 10000, [p: .points(100)])
        var x = s.d.courses[id: c]!; x.weight = 0; s.d.courses.put(x)
        #expect(s.book().results(p).count == 3 && s.book().overall(p).rounded == 6900)
    }
    @Test func ties() {
        var s = Small(parts: [("All", 100, false)])
        s.d.settings.positions = true
        let k = s.klass("1"), m = s.subject("M"), c = s.course(k, m), p = (0..<6).map { s.pupil("P\($0)", k) }
        // 80.4 and 79.6 are both 80 on the paper, so they share the place. The last one has no mark.
        s.work(c, highest: 10000, [p[0]: .points(9000), p[1]: .points(8040), p[2]: .points(7960), p[3]: .points(7000), p[4]: .points(0)])
        let b = s.book()
        #expect(p.map { b.position($0).place } == [1, 2, 2, 4, 5, nil])
        #expect(b.position(p[5]).of == 5)
    }

    // MARK: Changing class

    @Test func moveKeepsMarks() throws {
        var s = Small(parts: [("Tests", 4000, false), ("Exam", 6000, false)])
        let a = s.klass("A"), b = s.klass("B"), m = s.subject("M"), h = s.subject("Handwork"), p = s.pupil("Ada", a), q = s.pupil("Bola", b)
        let other = s.addCounting([("exam", 5000, false), ("tests", 5000, false)])
        let ca = s.course(a, m), cb = s.course(b, m, counting: other), only = s.course(a, h)
        s.work(ca, day: 10, title: "Early", [p: .points(800)])
        s.work(only, day: 11, [p: .points(900)]); s.work(only, part: 1, day: 12, [p: .points(900)])
        s.work(cb, part: 1, day: 10, title: "Before p came", [q: .points(100)])
        s.work(cb, part: 1, day: 50, title: "Late", [p: .points(600), q: .points(500)])
        s.work(cb, part: 0, day: 80, title: "Exam", [p: .points(500), q: .points(500)])
        try s.d.move(p, to: b, from: s.day(40))
        try Check.document(s.d)
        let k = s.book(), r = k.result(p, subject: m)!
        // Tests (0.8 + 0.6) / 2 = 0.7, exam 0.5, both 50
        #expect(r.rounded == 6000 && r.isFull && r.klass == b)
        #expect(r.parts.flatMap(\.works).map(\.title) == ["Exam", "Early (A)", "Late"])
        // The subject that B does not have is not lost
        #expect(k.result(p, subject: h)?.rounded == 9000 && k.results(p).count == 2)
        #expect(k.results(q).count == 1 && k.roll(b).map(\.id) == [p, q] && k.roll(a).isEmpty)
        // A part that B does not count: no average instead of a wrong one
        var t = s
        var c = t.d.countings[id: other]!; c.parts[1].name = "Something else"; t.d.countings.put(c)
        let z = t.book().result(p, subject: m)!
        #expect(z.rounded == nil && z.trouble?.contains("Early (A)") == true && !t.book().overall(p).isFull)
    }
    @Test func movesThatCannotBe() throws {
        var s = Small()
        let a = s.klass("A"), b = s.klass("B"), p = s.pupil("Ada", a)
        try s.d.move(p, to: b, from: s.day(40))
        #expect(refusal { try s.d.move(p, to: b, from: s.day(50)) }.contains("already"))
        #expect(refusal { try s.d.move(p, to: a, from: s.day(20)) }.contains("already written into B"))
        #expect(refusal { try s.d.move(p, to: a, from: s.day(400)) }.contains("is not in"))
        try s.d.move(p, to: a, from: s.day(60))
        #expect(s.d.pupils[id: p]!.stays == [Stay(klass: a, from: s.day(0), to: s.day(39)), Stay(klass: b, from: s.day(40), to: s.day(59)), Stay(klass: a, from: s.day(60))])
        try s.d.leave(p, last: s.day(70))
        #expect(s.d.pupils[id: p]!.klass(on: s.day(70)) == a && s.d.pupils[id: p]!.klass(on: s.day(71)) == nil)
        // On the first day of a stay: the stay is replaced
        let q = s.pupil("Q", a)
        try s.d.move(q, to: b, from: s.day(0))
        #expect(s.d.pupils[id: q]!.stays == [Stay(klass: b, from: s.day(0))])
        try Check.document(s.d)
    }
    @Test func yearSoFarAndClassAverage() {
        var s = Small(parts: [("All", 100, false)])
        let k = s.klass("1"), m = s.subject("M"), c = s.course(k, m), p = s.pupil("A", k), q = s.pupil("B", k)
        s.work(c, highest: 10000, [p: .points(6050), q: .points(4000)])
        s.work(c, term: 1, highest: 10000, [p: .points(7000)])
        #expect(s.book(0).yearSoFar(p, subject: m).exact == Exact(121, 2))
        #expect(s.book(1).yearSoFar(p, subject: m).exact == Exact(13050, 200) && s.book(1).yearSoFar(p, subject: m).isFull)
        #expect(!s.book(1).yearSoFar(q, subject: m).isFull)
        #expect(s.book(0).classAverage(k, subject: m).rounded == 5000)   // 50.25
        #expect(s.book(2).yearSoFar(p, subject: m).gaps == ["T3 has no average"])
    }
    @Test func attendanceTotals() throws {
        var s = Small()
        let k = s.klass("1"), j = s.klass("2"), p = s.pupil("A", k), q = s.pupil("B", k), ill = s.d.number(), late = s.d.number()
        s.d.reasons.put(Reason(id: ill, name: "Ill", isExcused: true)); s.d.reasons.put(Reason(id: late, name: "Skipped", isExcused: false))
        try s.d.set([(p, Presence(.present)), (q, Presence(.present))], klass: k, day: s.day(1))
        try s.d.set([(p, Presence(.absent, reason: ill))], klass: k, day: s.day(2))
        try s.d.set([(p, Presence(.absent, reason: late))], klass: k, day: s.day(3))
        try s.d.set([(p, Presence(.absent))], klass: k, day: s.day(4))
        try s.d.set([(p, Presence(.late))], klass: j, day: s.day(5))
        try s.d.set([(p, Presence(.present))], klass: k, day: s.day(100))
        let a = s.book().attendance(p).days
        #expect(a == Totals(taken: 5, late: 1, excused: 1, open: 2) && a.absent == 3 && a.present == 2)
        #expect(s.book().attendance(q).days == Totals(taken: 1))
        #expect(refusal { try s.d.set([(p, Presence(.present))], klass: k, day: s.day(95)) }.contains("in no term"))
        // The register goes with its last entry
        try s.d.set([(p, nil), (q, nil)], klass: k, day: s.day(1))
        #expect(s.d.classes[id: k]!.registers.map(\.day) == [2, 3, 4, 100].map(s.day))
    }
}
