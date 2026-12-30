import Foundation

/// Every change goes through here, is checked as a whole, and can be undone.
public struct Editor: Sendable {
    public private(set) var document: Document
    /// Goes up with every change, also with undo and with another file.
    public private(set) var revision: Int
    private struct Step: Sendable { var title: String, before: Document }
    private var past: [Step] = [], future: [Step] = []

    public init(_ d: Document = Document(), revision: Int = 0) throws(Refusal) { try Check.document(d); (document, self.revision) = (d, revision) }
    /// Nothing in it yet but examples to begin with.
    public init(fresh comma: Bool, letterPaper: Bool = false, revision: Int = 0) {
        var d = Start.document()
        (d.settings.comma, d.settings.letterPaper) = (comma, letterPaper)
        (document, self.revision) = (d, revision)
    }

    // MARK: Undo

    public var undoTitle: String? { past.last?.title }
    public var redoTitle: String? { future.last?.title }
    /// What cannot be right is refused, and nothing has changed then. Closed terms cannot be touched.
    public mutating func change(_ title: String, _ body: (inout Document) throws -> Void) throws {
        var d = document
        try body(&d)
        if let c = Closed.changes(document, d).first { throw Self.locked(document, c) }
        try take(title, d)
    }
    private static func locked(_ d: Document, _ c: Closed.Change) -> Refusal {
        let t = d.years.flatMap(\.terms).first { $0.id == c.term }?.name ?? "The term"
        return Refusal("\(t) is closed, and this would change it (\(c.text)). Correct a single entry with a reason, or open the term again in School.")
    }
    private mutating func take(_ title: String, _ d: Document) throws {
        guard d != document else { return }
        try Check.document(d, old: document)
        past.append(Step(title: title, before: document))
        if past.count > 200 { past.removeFirst(past.count - 200) }
        future = []
        document = d
        revision += 1
    }
    public mutating func undo() -> String? { step(\.past, \.future) }
    public mutating func redo() -> String? { step(\.future, \.past) }
    private mutating func step(_ from: WritableKeyPath<Editor, [Step]>, _ to: WritableKeyPath<Editor, [Step]>) -> String? {
        guard var s = self[keyPath: from].popLast() else { return nil }
        self[keyPath: to].append(Step(title: s.title, before: document))
        s.before.next = max(s.before.next, document.next)
        document = s.before
        revision += 1
        return s.title
    }
    /// With a password, nothing of the time before stays behind.
    public mutating func forget() { (past, future) = ([], []) }

    // MARK: Closing a term

    public mutating func close(_ term: ID, at: Int) throws {
        var d = document
        guard let (y, n) = Self.place(d, term) else { throw Refusal("This term is not there any more.") }
        var year = y
        guard !year.terms[n].isClosed else { throw Refusal("\(year.terms[n].name) is closed already.") }
        if let open = year.terms[..<n].first(where: { !$0.isClosed }) { throw Refusal("Close \(open.name) first.") }
        year.terms[n].closing = Closing(at: at, frame: Frame(d, year: year.id))
        if let was = year.terms[n].before, let b = Book(d, term: term) {
            // What changed while it was open again is written down for every pupil
            let old = Dictionary(was.facts.map { ($0.pupil, $0) }) { a, _ in a }
            for p in Set(old.keys).union(b.pupils).sorted() where d.pupils[id: p]?.isErased != true {
                let diff = Closed.difference(old[p], b.home(p) == nil ? nil : b.facts(p))
                if !diff.isEmpty { year.terms[n].log.append(Correction(at: at, pupil: p, reason: Closed.isElsewhere(diff) ? Correction.elsewhere : was.reason, lines: Closed.cut(diff))) }
            }
            year.terms[n].before = nil
        }
        d.years.put(year)
        try take("Close \(year.terms[n].name)", d)
    }
    public mutating func reopen(_ term: ID, reason: String, at: Int) throws {
        var d = document
        guard let (y, n) = Self.place(d, term), y.terms[n].isClosed else { throw Refusal("This term is not closed.") }
        let reason = try Self.reason(reason)
        if let later = y.terms[(n + 1)...].last(where: \.isClosed) { throw Refusal("Open \(later.name) first. Its cards show the year so far.") }
        guard let b = Book(d, term: term) else { throw Refusal("This term is not there any more.") }
        var year = y
        year.terms[n].before = Before(at: at, reason: reason, facts: b.pupils.map(b.facts))
        year.terms[n].closing = nil
        year.terms[n].log.append(Correction(at: at, pupil: 0, reason: reason, lines: [Correction.Line(.term, "Opened again")]))
        d.years.put(year)
        // The counting of a course may be another one now
        for c in d.courses where c.works.contains(where: { $0.term == term }) { try d.fit(course: c.id, from: y.terms[n].closing?.frame.countings ?? Rows()) }
        try take("Open \(year.terms[n].name) Again", d)
    }
    /// One change in a closed term. It is written down for every pupil whose card it changes, also in later closed terms.
    public mutating func correct(_ term: ID, reason: String, at: Int, _ body: (inout Document) throws -> Void) throws {
        let reason = try Self.reason(reason)
        var d = document
        try body(&d)
        let all = Closed.changes(document, d)
        guard !all.isEmpty else { return }
        if let c = all.first(where: { $0.term != term || $0.pupil == 0 }) { throw Self.locked(document, c) }
        guard let (y, _) = Self.place(document, term) else { throw Refusal("This term is not there any more.") }
        let touched = Set(all.map(\.pupil))
        var logs: [ID: [Correction]] = [:]
        for t in y.terms where t.isClosed {
            guard let from = y.terms.first(where: { $0.id == term })?.from, t.from >= from, let a = Book(document, term: t.id), let b = Book(d, term: t.id) else { continue }
            // Whoever shares a class with somebody touched can move in the order of the class
            var who = touched
            for k in Set(touched.compactMap(a.home)) { who.formUnion(a.roll(k).map(\.id)) }
            for p in who.sorted() {
                let direct = t.id == term ? all.filter { $0.pupil == p && $0.kind != .remark }.map { Correction.Line($0.kind, $0.text) } : []
                let lines = direct + Closed.difference(a.home(p) == nil ? nil : a.facts(p), b.home(p) == nil ? nil : b.facts(p))
                if !lines.isEmpty { logs[t.id, default: []].append(Correction(at: at, pupil: p, reason: touched.contains(p) ? reason : Correction.elsewhere, lines: Closed.cut(lines))) }
            }
        }
        guard var year = d.years[id: y.id] else { throw Refusal("This year is not there any more.") }
        for n in year.terms.indices { year.terms[n].log += logs[year.terms[n].id] ?? [] }
        d.years.put(year)
        try take("Correction", d)
    }
    private static func reason(_ s: String) throws -> String {
        let r = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty else { throw Refusal("Write why. It is printed on the card.") }
        guard r.count <= Limits.text else { throw Refusal("The reason is longer than \(Limits.text) characters.") }
        return r
    }
    private static func place(_ d: Document, _ term: ID) -> (Year, Int)? {
        for y in d.years { if let n = y.terms.firstIndex(where: { $0.id == term }) { return (y, n) } }
        return nil
    }

    // MARK: Taking away for good

    /// Personal data of a child go. Marks in closed terms stay without a name. Gives back whether such marks are left.
    @discardableResult public mutating func erase(_ pupil: ID) throws -> Bool {
        var d = document
        guard let p = d.pupils[id: pupil] else { throw Refusal("This pupil is not there any more.") }
        var closed: Set<ID> = [], isLeft = false
        d.years.update { y in
            for n in y.terms.indices {
                y.terms[n].log.removeAll { $0.pupil == pupil }
                y.terms[n].before?.facts.removeAll { $0.pupil == pupil }
                guard var f = y.terms[n].closing?.frame else { continue }
                closed.insert(y.terms[n].id)
                guard let was = f.pupils[id: pupil] else { continue }
                var bare = Pupil(id: pupil, first: "", last: "")
                (bare.stays, bare.isErased) = (was.stays, true)
                f.pupils.put(bare)
                y.terms[n].closing?.frame = f
                isLeft = true
            }
        }
        let days = d.years.map { y in (y.id, y.terms.filter { closed.contains($0.id) }.map { $0.from...$0.to }) }.reduce(into: [ID: [ClosedRange<Day>]]()) { $0[$1.0] = $1.1 }
        d.courses.update { c in
            for n in c.works.indices where c.works[n].marks[pupil] != nil { if closed.contains(c.works[n].term) { isLeft = true } else { c.works[n].marks[pupil] = nil } }
            for n in c.homework.indices where c.homework[n].done[pupil] != nil { c.homework[n].done[pupil] = nil }
            if c.without.contains(pupil) { c.without.removeAll { $0 == pupil } }
        }
        d.classes.update { k in
            for n in k.registers.indices where k.registers[n].entries[pupil] != nil {
                if days[k.year]?.contains(where: { $0.contains(k.registers[n].day) }) == true { isLeft = true } else { k.registers[n].entries[pupil] = nil }
            }
            // A register about nobody says nothing
            if k.registers.contains(where: \.entries.isEmpty) { k.registers.removeAll(where: \.entries.isEmpty) }
        }
        d.remarks.removeAll { $0.pupil == pupil }
        if isLeft { var bare = Pupil(id: pupil, first: "", last: ""); bare.isErased = true; d.pupils.put(bare) } else { d.pupils.remove(pupil) }
        try take("Remove \(p.name(lastFirst: false))", d)
        return isLeft
    }
    /// A year with its classes, courses, marks, registers, remarks and timetables. Pupils stay.
    public mutating func removeYear(_ id: ID) throws {
        var d = document
        guard let y = d.years.remove(id) else { throw Refusal("This year is not there any more.") }
        let classes = Set(d.classes.filter { $0.year == id }.map(\.id)), terms = Set(y.terms.map(\.id))
        d.classes.removeAll { classes.contains($0.id) }
        d.courses.removeAll { classes.contains($0.klass) }
        d.remarks.removeAll { terms.contains($0.term) }
        d.plans.removeAll { $0.year == id }
        d.pupils.update { p in if p.stays.contains(where: { classes.contains($0.klass) }) { p.stays.removeAll { classes.contains($0.klass) } } }
        // Those without a name whose last marks went with the year
        let empty = Set(d.pupils.filter { $0.isErased && !d.isUsed(pupil: $0.id) }.map(\.id))
        d.pupils.removeAll { empty.contains($0.id) }
        try take("Remove \(y.name)", d)
    }
    /// Everything is replaced, as one step.
    public mutating func replaceAll(with d: Document) throws { var d = d; d.next = max(d.next, document.next); try take("Bring Back a Copy", d) }
}

extension Document {
    public func isUsed(pupil: ID) -> Bool {
        courses.contains { $0.works.contains { $0.marks[pupil] != nil } } || classes.contains { $0.registers.contains { $0.entries[pupil] != nil } } || years.contains { $0.terms.contains { $0.closing?.frame.pupils[id: pupil] != nil } }
    }

    // MARK: Moving between classes

    /// The day is the first one in the new class. Marks and registers stay with the pupil.
    public mutating func move(_ pupil: ID, to klass: ID, from day: Day) throws {
        guard var p = pupils[id: pupil], let k = classes[id: klass], let y = years[id: k.year] else { throw Refusal("The pupil or the class is not there any more.") }
        let who = p.name(lastFirst: false)
        guard y.from <= day, day <= y.to else { throw Refusal("\(day.long) is not in \(y.name).") }
        if let later = p.stays.first(where: { $0.from > day }) { throw Refusal("\(who) is already written into \(classes[id: later.klass]?.name ?? "a class") from \(later.from.long) on. Take that away first.") }
        if p.klass(on: day) == klass { throw Refusal("\(who) is in \(k.name) already.") }
        try p.leave(before: day)
        // Back into the class that ended just the day before: one stay goes on
        if let n = p.stays.indices.last, p.stays[n].klass == klass, p.stays[n].to == day.adding(days: -1) { p.stays[n].to = nil } else { p.stays.append(Stay(klass: klass, from: day)) }
        pupils.put(p)
    }
    /// The last day in the school.
    public mutating func leave(_ pupil: ID, last day: Day) throws {
        guard var p = pupils[id: pupil] else { throw Refusal("This pupil is not there any more.") }
        guard p.stays.contains(where: { $0.covers(day) }) else { throw Refusal("\(p.name(lastFirst: false)) is in no class on \(day.long).") }
        if p.stays.contains(where: { $0.from > day }) { throw Refusal("\(p.name(lastFirst: false)) is written into a class after that day.") }
        try p.leave(before: day.adding(days: 1))
        pupils.put(p)
    }

    // MARK: Countings

    /// Another counting for a course. Marks of open terms go into the parts with the same names, or nothing changes.
    public mutating func count(course: ID, by counting: ID) throws {
        guard var c = courses[id: course] else { throw Refusal("This course is not there any more.") }
        c.counting = counting
        courses.put(c)
        try fit(course: course, from: Rows())
    }
    mutating func fit(course: ID, from other: Rows<Counting>) throws {
        guard var c = courses[id: course], let own = countings[id: c.counting], let k = classes[id: c.klass] else { throw Refusal("The counting is not there any more.") }
        let open = Set((years[id: k.year]?.terms ?? []).filter { !$0.isClosed }.map(\.id))
        let names = Dictionary((countings.flatMap(\.parts) + other.flatMap(\.parts)).map { ($0.id, $0.name) }) { a, _ in a }
        for n in c.works.indices where open.contains(c.works[n].term) && !own.parts.contains(where: { $0.id == c.works[n].part }) {
            let name = names[c.works[n].part] ?? ""
            guard let p = own.parts.first(where: { Words.fold($0.name) == Words.fold(name) }) else { throw Refusal("“\(own.name)” has no part “\(name)”, but “\(c.works[n].title)” belongs to it. Give the part this name, or move the work first.") }
            c.works[n].part = p.id
        }
        courses.put(c)
    }

    // MARK: Entries

    public mutating func update(course: ID, _ body: (inout Course) throws -> Void) throws {
        guard var c = courses[id: course] else { throw Refusal("This course is not there any more.") }
        try body(&c)
        courses.put(c)
    }
    public mutating func set(_ mark: Mark?, pupil: ID, work: ID, course: ID) throws {
        let comma = settings.comma
        try update(course: course) { c in
            guard let n = c.works.firstIndex(where: { $0.id == work }) else { throw Refusal("This work is not there any more.") }
            if case .points(let p)? = mark, p > c.works[n].highest { throw Refusal("\(Numbers.text(p, comma: comma)) is more than the highest points, \(Numbers.text(c.works[n].highest, comma: comma)).") }
            c.works[n].marks[pupil] = mark
        }
    }
    /// The register is made with the first entry, and goes with the last.
    public mutating func set(_ entries: [(pupil: ID, presence: Presence?)], klass: ID, day: Day, period: ID = 0, course: ID = 0) throws {
        guard var k = classes[id: klass], let y = years[id: k.year] else { throw Refusal("This class is not there any more.") }
        guard y.term(on: day) != nil else { throw Refusal("\(day.long) is in no term.") }
        if entries.contains(where: { $0.presence != nil }), let h = y.holiday(on: day) { throw Refusal("\(day.long) is a holiday: \(h.name).") }
        let probe = Register(day: day, period: period, course: course)
        var n = k.registers.firstIndex { !$0.isBefore(probe) } ?? k.registers.count
        if n == k.registers.count || k.registers[n].day != day || k.registers[n].period != period || k.registers[n].course != course { k.registers.insert(probe, at: n) }
        for e in entries { k.registers[n].entries[e.pupil] = e.presence }
        if k.registers[n].entries.isEmpty { k.registers.remove(at: n); n = 0 }
        classes.put(k)
    }
    public mutating func set(remark text: String, slot: Int, pupil: ID, term: ID) {
        let old = remarks.first { $0.term == term && $0.pupil == pupil && $0.slot == slot }, t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { if let old { remarks.remove(old.id) }; return }
        if var r = old { r.text = text; remarks.put(r) } else { let id = number(); remarks.put(Remark(id: id, term: term, pupil: pupil, slot: slot, text: text)) }
    }
    public func remark(_ slot: Int, pupil: ID, term: ID) -> String { remarks.first { $0.term == term && $0.pupil == pupil && $0.slot == slot }?.text ?? "" }

    // MARK: Looking things up

    /// Everybody who was in the class in these days, or has an entry in one of the works, by name.
    public func pupils(of klass: ID, _ from: Day, _ to: Day, with works: [Work] = []) -> [Pupil] {
        var all = Set(works.flatMap { $0.marks.all.map { ID($0.pupil) } })
        pupils.forEach { if $0.stays.contains(where: { $0.klass == klass && $0.touches(from, to) }) { all.insert($0.id) } }
        return Names.sorted(all.compactMap { pupils[id: $0] })
    }
    public func pupils(of klass: ID, on d: Day) -> [Pupil] { pupils(of: klass, d, d) }
    public func classes(of year: ID) -> [Klass] { classes.filter { $0.year == year }.sorted { Names.isBefore($0.name, $1.name) } }
    public func courses(of klass: ID) -> [Course] { courses.filter { $0.klass == klass }.sorted { rank($0) < rank($1) } }
    private func rank(_ c: Course) -> (Int, ID) { (subjects[id: c.subject]?.rank ?? 0, c.subject) }
    public func title(_ c: Course) -> String { "\(subjects[id: c.subject]?.name ?? "?"), \(classes[id: c.klass]?.name ?? "?")" }
    public func name(_ p: Pupil) -> String { p.name(lastFirst: settings.lastFirst) }

    // MARK: Taking away what nothing hangs on

    public mutating func remove(klass id: ID) throws {
        guard let k = classes[id: id] else { return }
        guard k.registers.isEmpty, !courses.contains(where: { $0.klass == id && !$0.works.isEmpty }) else { throw Refusal("\(k.name) has marks or registers. They would be lost, so it stays. A whole year can be removed in School.") }
        let gone = Set(courses.filter { $0.klass == id }.map(\.id))
        courses.removeAll { gone.contains($0.id) }
        plans.update { p in if p.lessons.contains(where: { gone.contains($0.course) }) || p.wants.contains(where: { gone.contains($0.course) }) { p.lessons.removeAll { gone.contains($0.course) }; p.wants.removeAll { gone.contains($0.course) } } }
        pupils.update { p in if p.stays.contains(where: { $0.klass == id }) { p.stays.removeAll { $0.klass == id } } }
        classes.remove(id)
    }
    public mutating func remove(course id: ID) throws {
        guard let c = courses[id: id] else { return }
        guard c.works.isEmpty, classes[id: c.klass]?.registers.contains(where: { $0.course == id }) != true else { throw Refusal("\(title(c)) has marks or registers. They would be lost, so it stays.") }
        plans.update { p in if p.lessons.contains(where: { $0.course == id }) || p.wants.contains(where: { $0.course == id }) { p.lessons.removeAll { $0.course == id }; p.wants.removeAll { $0.course == id } } }
        courses.remove(id)
    }
    /// Who or what still needs it, or nil. Closed terms have kept their own.
    public func use(ofSubject id: ID) -> String? { courses.first { $0.subject == id }.map(title) }
    public func use(ofTeacher id: ID) -> String? {
        if let c = courses.first(where: { $0.teacher == id }) { return title(c) }
        if let k = classes.first(where: { $0.teacher == id }) { return k.name }
        return plans.first { $0.lessons.contains { $0.teacher == id } }.map { "“\($0.name)”" }
    }
    public func use(ofRoom id: ID) -> String? {
        if let c = courses.first(where: { $0.room == id }) { return title(c) }
        if let k = classes.first(where: { $0.room == id }) { return k.name }
        return plans.first { $0.lessons.contains { $0.room == id } }.map { "“\($0.name)”" }
    }
    public func use(ofReason id: ID) -> String? { classes.first { $0.registers.contains { $0.entries.all.contains { $0.value.reason == id } } }.map { "the registers of \($0.name)" } }
    public func use(ofCounting id: ID) -> String? { courses.first { $0.counting == id }.map(title) }
    public func use(ofScale id: ID) -> String? { classes.first { $0.scale == id }?.name }

    // MARK: The next year

    /// Classes with their courses, and the timetable, as empty copies in the new year. Pupils are moved by hand, since who goes up is not for the app to say.
    public mutating func copyClasses(from old: ID, to new: ID) {
        guard let y = years[id: new] else { return }
        var course: [ID: ID] = [:]
        for k in classes(of: old) {
            var x = k
            (x.id, x.year, x.registers) = (number(), new, [])
            classes.put(x)
            for c in courses(of: k.id) {
                var z = c
                (z.id, z.klass, z.works, z.homework, z.without) = (number(), x.id, [], [], [])
                course[c.id] = z.id
                courses.put(z)
            }
        }
        if let p = plans.filter({ $0.year == old }).max(by: { $0.from < $1.from }) {
            var q = p, period: [ID: ID] = [:]
            (q.id, q.year, q.from) = (number(), new, y.from)
            for n in q.periods.indices { let i = number(); period[q.periods[n].id] = i; q.periods[n].id = i }
            q.lessons = p.lessons.compactMap { l in guard let c = course[l.course], let i = period[l.period] else { return nil }; var x = l; (x.id, x.course, x.period) = (number(), c, i); return x }
            q.wants = p.wants.compactMap { w in guard let c = course[w.course] else { return nil }; var x = w; (x.id, x.course) = (number(), c); return x }
            plans.put(q)
        }
    }
}
extension Pupil {
    /// The stay that goes on over this day ends the day before. One that would be empty goes.
    mutating func leave(before day: Day) throws {
        for n in stays.indices.reversed() where stays[n].to.map({ $0 >= day }) ?? true {
            if stays[n].from >= day { stays.remove(at: n) } else { stays[n].to = day.adding(days: -1) }
        }
    }
}
