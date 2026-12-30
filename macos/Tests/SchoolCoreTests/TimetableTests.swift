import Foundation
@testable import SchoolCore
import Testing

@Suite struct Timetables {
    struct Dice { var s: UInt64; mutating func roll(_ n: Int) -> Int { s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((s >> 33) % UInt64(n)) } }

    /// Looks at every pair of lessons, minute by minute. Written apart from `Timetable.clashes`; knows nothing of periods as numbers.
    static func faults(_ p: Plan, _ d: Document) -> [String] {
        var out: [String] = []
        func minutes(_ l: Lesson) -> (Int, Int)? {
            guard let n = p.periods.firstIndex(where: { $0.id == l.period }), n + l.length <= p.periods.count else { return nil }
            for q in p.periods[n..<n + l.length] where q.isBreak { return nil }
            return (p.periods[n].from, p.periods[n + l.length - 1].to)
        }
        for (i, a) in p.lessons.enumerated() {
            guard let x = minutes(a), p.days.contains(a.day) else { out.append("lesson \(a.id) has no time"); continue }
            for o in d.teachers[id: a.teacher]?.off ?? [] where o.day == a.day && max(o.from, x.0) < min(o.to, x.1) { out.append("teacher away") }
            for b in p.lessons[(i + 1)...] where a.day == b.day && a.weeks & b.weeks != 0 {
                guard let y = minutes(b), max(x.0, y.0) < min(x.1, y.1) else { continue }
                if a.teacher != 0 && a.teacher == b.teacher { out.append("teacher twice") }
                if a.room != 0 && a.room == b.room { out.append("room twice") }
                let c = d.courses[id: a.course]!, e = d.courses[id: b.course]!
                if c.klass == e.klass {
                    let roll = d.pupils.filter { $0.klass(on: p.from) == c.klass }.map(\.id)
                    if c.id == e.id || roll.isEmpty || roll.contains(where: { !c.without.contains($0) && !e.without.contains($0) }) { out.append("class twice") }
                }
            }
        }
        return out
    }
    static func fulfils(_ p: Plan) -> Bool {
        p.wants.allSatisfy { w in p.lessons.filter { $0.course == w.course && $0.length == w.length && $0.weeks == w.weeks }.count == p.wants.filter { $0.course == w.course && $0.length == w.length && $0.weeks == w.weeks }.reduce(0) { $0 + $1.count } }
    }
    /// `classes` × `subjects`, teachers shared; `per` periods a day.
    func school(classes: Int, teachers: Int, counts: [Int], per: Int = 6, days: [Int] = [1, 2, 3, 4, 5], weeks: Int = 1) -> (Small, Plan) {
        var s = Small()
        let t = (0..<teachers).map { s.teacher("T\($0)") }, subjects = counts.indices.map { s.subject("S\($0)") }
        var p = Plan(id: s.d.number(), year: s.year, name: "P", from: s.day(0), days: days, weeks: weeks, periods: (0..<per).map { n in Period(id: 0, name: "\(n + 1)", from: 480 + n * 50, to: 525 + n * 50) })
        for n in p.periods.indices { p.periods[n].id = s.d.number() }
        for k in 0..<classes {
            let r = s.room("R\(k)"), i = s.klass("K\(k)")
            var x = s.d.classes[id: i]!; x.room = r; s.d.classes.put(x)
            for (n, c) in counts.enumerated() { let j = s.course(i, subjects[n], teacher: t[(k + n) % teachers]); p.wants.append(Want(id: s.d.number(), course: j, count: c, weeks: (1 << weeks) - 1)) }
        }
        s.d.plans.put(p)
        return (s, p)
    }
    func solve(_ s: Small, _ p: Plan, keep: [Lesson] = [], seconds: Double = 60) -> Helper.Outcome { Helper(p, s.d, keep: keep, today: s.day(0), seconds: seconds).run() }

    // MARK: Clashes

    @Test func clashes() throws {
        var (s, p) = school(classes: 2, teachers: 2, counts: [1, 1])
        let c = s.d.courses.map(\.id), t = s.d.teachers.map(\.id), r = s.d.rooms.map(\.id)
        func lesson(_ id: Int, _ course: Int, _ teacher: Int, _ room: Int, _ day: Int, _ n: Int, length: Int = 1, weeks: Int = 1) -> Lesson { Lesson(id: id, course: course, teacher: teacher, room: room, day: day, period: p.periods[n].id, length: length, weeks: weeks) }
        func kinds(_ l: [Lesson]) -> [Clash.Kind] { var q = p; q.lessons = l; let all = Timetable.clashes(q, s.d, today: s.day(0)); #expect(all.isEmpty == Self.faults(q, s.d).isEmpty); return all.map(\.kind) }
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0), lesson(902, c[2], t[0], r[1], 1, 0)]) == [.teacher])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0), lesson(902, c[2], t[1], r[0], 1, 0)]) == [.room])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0), lesson(902, c[1], t[1], r[1], 1, 0)]) == [.klass])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0), lesson(902, c[2], t[0], r[0], 1, 1)]) == [])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0), lesson(902, c[2], t[0], r[0], 2, 0)]) == [])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0, length: 2), lesson(902, c[2], t[0], r[1], 1, 1)]) == [.teacher])
        #expect(kinds([lesson(901, c[0], 0, 0, 1, 0), lesson(902, c[2], 0, 0, 1, 0)]) == [])
        p.weeks = 2
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0, weeks: 1), lesson(902, c[2], t[0], r[1], 1, 0, weeks: 2)]) == [])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0, weeks: 1), lesson(902, c[2], t[0], r[1], 1, 0, weeks: 3)]) == [.teacher])
        var x = s.d.teachers[id: t[0]]!; x.off = [Off(day: 1, from: 500, to: 510)]; s.d.teachers.put(x)
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 0)]) == [.off])
        #expect(kinds([lesson(901, c[0], t[0], r[0], 1, 1)]) == [])
        // Two courses that nobody takes both may lie beside each other
        let k = s.d.classes[0].id, a = s.pupil("A", k), b = s.pupil("B", k)
        for (course, who) in [(c[0], a), (c[1], b)] { var y = s.d.courses[id: course]!; y.without = [who]; s.d.courses.put(y) }
        #expect(kinds([lesson(901, c[0], t[1], r[0], 2, 0), lesson(902, c[1], t[0], r[1], 2, 0)]) == [])
        _ = s.pupil("C", k)
        #expect(kinds([lesson(901, c[0], t[1], r[0], 2, 0), lesson(902, c[1], t[0], r[1], 2, 0)]) == [.klass])
        let text = { () -> String in var q = p; q.lessons = [lesson(901, c[0], t[0], r[0], 2, 0), lesson(902, c[2], t[0], r[1], 2, 0)]; return Timetable.text(Timetable.clashes(q, s.d, today: s.day(0))[0], q, s.d) }()
        #expect(text == "Tuesday, 1: T0 would be in two places. S0, K0 and S0, K1.")
    }
    @Test func clashesAgainstPairs() {
        var dice = Dice(s: 5)
        for _ in 0..<300 {
            var (s, p) = school(classes: 3, teachers: 3, counts: [1, 1, 1], per: 4, days: [1, 2], weeks: 2)
            let c = s.d.courses.map(\.id), t = [0] + s.d.teachers.map(\.id), r = [0] + s.d.rooms.map(\.id)
            p.periods[2].isBreak = dice.roll(3) == 0
            for i in 0..<5 { p.lessons.append(Lesson(id: 900 + i, course: c[dice.roll(c.count)], teacher: t[dice.roll(4)], room: r[dice.roll(4)], day: 1 + dice.roll(2), period: p.periods[dice.roll(2)].id, length: 1 + (p.periods[2].isBreak ? 0 : dice.roll(2)), weeks: 1 + dice.roll(3))) }
            var x = s.d.teachers[0]; x.off = [Off(day: 1, from: 500, to: 520)]; s.d.teachers.put(x)
            let mine = Timetable.clashes(p, s.d, today: s.day(0)), theirs = Self.faults(p, s.d)
            #expect(mine.count == theirs.count, "\(mine) \(theirs)")
        }
    }
    @Test func weeksAndDays() {
        var (s, p) = school(classes: 1, teachers: 1, counts: [1], weeks: 2)
        // 1 September 2026 is a Tuesday: its whole week is A
        #expect(p.week(on: Day(2026, 9, 1)!) == 0 && p.week(on: Day(2026, 9, 6)!) == 0 && p.week(on: Day(2026, 9, 7)!) == 1 && p.week(on: Day(2026, 9, 14)!) == 0 && p.week(on: Day(2026, 8, 31)!) == 0)
        p.lessons = [Lesson(id: 900, course: s.d.courses[0].id, teacher: 0, room: 0, day: 1, period: p.periods[0].id, weeks: 2)]
        s.d.plans.put(p)
        #expect(Timetable.lessons(s.d, on: Day(2026, 9, 7)!)?.lessons.count == 1 && Timetable.lessons(s.d, on: Day(2026, 9, 14)!)?.lessons.isEmpty == true)
        var y = s.d.years[0]; y.holidays = [Holiday(id: s.d.number(), name: "H", from: Day(2026, 9, 7)!, to: Day(2026, 9, 7)!)]; s.d.years.put(y)
        #expect(Timetable.lessons(s.d, on: Day(2026, 9, 7)!) == nil)
        // The latest plan that has begun
        var q = p; (q.id, q.from) = (s.d.number(), Day(2026, 9, 21)!); q.lessons = []; s.d.plans.put(q)
        #expect(Timetable.plan(s.d, on: Day(2026, 9, 20)!)?.id == p.id && Timetable.plan(s.d, on: Day(2026, 9, 21)!)?.id == q.id)
    }

    // MARK: The helper

    @Test func findsWholeTimetables() throws {
        for (classes, teachers, counts, per, weeks) in [(3, 5, [5, 5, 4, 3, 3], 6, 1), (6, 9, [5, 5, 4, 4, 3, 3, 2], 6, 1), (10, 14, [5, 5, 4, 4, 3, 3, 2, 2], 7, 1), (4, 6, [5, 4, 4, 3], 5, 2)] {
            var (s, p) = school(classes: classes, teachers: teachers, counts: counts, per: per, weeks: weeks)
            guard case .found(let l) = solve(s, p) else { Issue.record("none found for \(classes) classes"); continue }
            p.lessons = l
            #expect(Self.faults(p, s.d).isEmpty && Self.fulfils(p))
            #expect(l.allSatisfy { x in x.room == s.d.classes[id: s.d.courses[id: x.course]!.klass]!.room && x.teacher == s.d.courses[id: x.course]!.teacher })
            for n in l.indices { p.lessons[n].id = s.d.number() }
            s.d.plans.put(p)
            try Check.document(s.d)
        }
    }
    /// Every period of every class and every teacher is needed.
    @Test func fullTimetable() {
        var (s, p) = school(classes: 5, teachers: 5, counts: [6, 6, 6, 6, 6])
        guard case .found(let l) = solve(s, p) else { Issue.record("none found"); return }
        p.lessons = l
        #expect(l.count == 150 && Self.faults(p, s.d).isEmpty && Self.fulfils(p))
        s.d.settings.comma = false
    }
    @Test func doubleLessonsBreaksAndAway() {
        var (s, p) = school(classes: 3, teachers: 3, counts: [2, 4, 4])
        p.periods[2].isBreak = true
        for n in p.wants.indices where n % 3 == 0 { p.wants[n].length = 2 }
        var x = s.d.teachers[0]; x.off = [Off(day: 1, from: 0, to: 1440), Off(day: 2, from: 480, to: 570)]; s.d.teachers.put(x)
        let kept = Lesson(id: 5000, course: p.wants[1].course, teacher: s.d.courses[id: p.wants[1].course]!.teacher, room: 0, day: 3, period: p.periods[0].id, weeks: 1)
        guard case .found(let l) = solve(s, p, keep: [kept]) else { Issue.record("none found"); return }
        p.lessons = [kept] + l
        // The one that stays counts for what is wanted
        #expect(Self.faults(p, s.d).isEmpty && Self.fulfils(p))
    }
    @Test func sayWhyNot() {
        // 31 lessons for 30 periods
        var (s, p) = school(classes: 1, teachers: 7, counts: [5, 5, 5, 5, 5, 5, 1])
        guard case .impossible(let a) = solve(s, p) else { Issue.record("not seen"); return }
        #expect(a == ["K0: 31 periods of lessons, but only 30 are possible for them."])
        // A teacher who is there on one day only
        (s, p) = school(classes: 2, teachers: 2, counts: [4, 1])
        var x = s.d.teachers[0]; x.off = (2...5).map { Off(day: $0, from: 0, to: 1440) }; s.d.teachers.put(x)
        for n in s.d.courses.indices { var c = s.d.courses[n]; if n % 2 == 0 { c.teacher = x.id }; s.d.courses.put(c) }
        guard case .impossible(let b) = solve(s, p) else { Issue.record("not seen"); return }
        #expect(b.contains { $0.hasPrefix("T0: ") && $0.hasSuffix("only 6 are possible for them.") })
        // Nowhere for a triple lesson
        (s, p) = school(classes: 1, teachers: 1, counts: [1], per: 5)
        p.periods[2].isBreak = true; p.wants[0].length = 3
        guard case .impossible(let c) = solve(s, p) else { Issue.record("not seen"); return }
        #expect(c[0].contains("no place of 3 periods"))
        // What stays clashes with itself
        (s, p) = school(classes: 1, teachers: 1, counts: [2])
        let l = Lesson(id: 1, course: p.wants[0].course, teacher: 0, room: 0, day: 1, period: p.periods[0].id, weeks: 1); var m = l; m.id = 2
        guard case .impossible(let e) = solve(s, p, keep: [l, m]) else { Issue.record("not seen"); return }
        #expect(e[0].contains("already"))
    }
    /// Small cases: is there a timetable at all? Tried out by plain counting, and compared.
    @Test func sameAsPlainCounting() {
        func exists(_ s: Small, _ p: Plan) -> Bool {
            var all: [Lesson] = []
            for w in p.wants { let c = s.d.courses[id: w.course]!; for _ in 0..<w.count { all.append(Lesson(id: 7000 + all.count, course: c.id, teacher: c.teacher, room: Helper.room(c, s.d), day: 0, period: 0, length: w.length, weeks: w.weeks)) } }
            func go(_ n: Int, _ q: Plan) -> Bool {
                if n == all.count { return true }
                for d in p.days { for x in p.periods where !x.isBreak { var r = q, l = all[n]; (l.day, l.period) = (d, x.id); r.lessons.append(l); if Self.faults(r, s.d).isEmpty, go(n + 1, r) { return true } } }
                return false
            }
            return go(0, p)
        }
        var dice = Dice(s: 11), yes = 0, no = 0
        for _ in 0..<120 {
            var (s, p) = school(classes: 2, teachers: 2, counts: [1 + dice.roll(2), 1 + dice.roll(2)], per: 2, days: [1, 2])
            for n in s.d.courses.indices { var c = s.d.courses[n]; c.teacher = s.d.teachers[dice.roll(2)].id; if dice.roll(3) == 0 { c.room = s.d.rooms[0].id }; s.d.courses.put(c) }
            for n in 0..<2 where dice.roll(2) == 0 { var t = s.d.teachers[n]; t.off = [Off(day: 1 + dice.roll(2), from: [480, 530][dice.roll(2)], to: 600)]; s.d.teachers.put(t) }
            let want = exists(s, p)
            switch solve(s, p) {
            case .found(let l): p.lessons = l; #expect(want && Self.faults(p, s.d).isEmpty && Self.fulfils(p)); yes += 1
            case .impossible: #expect(!want); no += 1
            default: Issue.record("no answer")
            }
        }
        #expect(yes > 20 && no > 20)
    }
    @Test func stopsAndIsHonest() {
        // 5 classes that all want the one teacher 7 times, with 30 periods: seen at once. With odd rooms nobody sees it soon.
        let (s, p) = school(classes: 12, teachers: 12, counts: [3, 3, 3, 3, 3, 3, 3, 3, 3, 3], per: 6)
        let h = Helper(p, s.d, keep: [], today: s.day(0), seconds: 0.05)
        switch h.run() { case .found(let l): #expect(l.count == h.total); case .notFound(let best, let left, _): #expect(best.count + left.values.reduce(0, +) == h.total); default: Issue.record("a wrong answer") }
        let g = Helper(p, s.d, keep: [], today: s.day(0), seconds: 600)
        g.stop()
        switch g.run() { case .stopped, .found: break; default: Issue.record("did not stop") }
    }
}
