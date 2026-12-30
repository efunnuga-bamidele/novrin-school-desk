import Foundation

/// Nothing that is wrong gets into the document or into the file. Refusals are words for the user.
public enum Check {
    /// `old` is a document that was checked before: what is the same in both is not looked at again.
    public static func document(_ d: Document, old: Document? = nil) throws(Refusal) {
        func no(_ s: String) -> Refusal { Refusal(s) }
        func name(_ s: String, _ what: String) throws(Refusal) {
            guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw no("\(what) needs a name.") }
            try text(s, what)
        }
        func text(_ s: String, _ what: String, most: Int = Limits.text) throws(Refusal) { guard s.utf8.count <= most * 12, s.count <= most else { throw no("\(what): a text is longer than \(most) characters.") } }
        var top = 0
        func ids(_ all: some Sequence<ID>, _ what: String) throws(Refusal) {
            var seen: Set<ID> = []
            for i in all { guard i > 0, i <= Limits.id, seen.insert(i).inserted else { throw no("\(what): a number is wrong or used twice.") }; top = max(top, i) }
        }
        try ids(d.years.map(\.id), "Years"); try ids(d.subjects.map(\.id), "Subjects"); try ids(d.teachers.map(\.id), "Teachers"); try ids(d.rooms.map(\.id), "Rooms"); try ids(d.reasons.map(\.id), "Reasons")
        try ids(d.countings.map(\.id), "Countings"); try ids(d.scales.map(\.id), "Scales"); try ids(d.classes.map(\.id), "Classes"); try ids(d.courses.map(\.id), "Courses"); try ids(d.pupils.map(\.id), "Pupils")
        try ids(d.remarks.map(\.id), "Remarks"); try ids(d.plans.map(\.id), "Timetables"); try ids(d.cards.map(\.id), "Report cards")
        try ids(d.years.flatMap { $0.terms.map(\.id) }, "Terms"); try ids(d.years.flatMap { $0.holidays.map(\.id) }, "Holidays"); try ids(d.countings.flatMap { $0.parts.map(\.id) }, "Parts")
        try ids(d.plans.flatMap { $0.periods.map(\.id) }, "Lesson times"); try ids(d.plans.flatMap { $0.lessons.map(\.id) + $0.wants.map(\.id) }, "Lessons"); try ids(d.cards.flatMap { $0.blocks.map(\.id) }, "Blocks")
        try ids(d.courses.flatMap { $0.works.map(\.id) }, "Works"); try ids(d.courses.flatMap { $0.homework.map(\.id) }, "Homework")
        guard d.next > top, d.next <= Limits.id else { throw no("The next free number is wrong.") }

        guard d.pupils.count <= Limits.pupils else { throw no("At most \(Limits.pupils) pupils fit.") }
        guard d.classes.count <= Limits.classes else { throw no("At most \(Limits.classes) classes fit.") }
        guard d.courses.count <= Limits.courses else { throw no("At most \(Limits.courses) courses fit.") }
        guard [d.years.count, d.countings.count, d.scales.count, d.reasons.count, d.cards.count, d.plans.count].allSatisfy({ $0 <= Limits.few * 3 }), [d.subjects.count, d.teachers.count, d.rooms.count].allSatisfy({ $0 <= Limits.some }), d.remarks.count <= Limits.pupils * 12 else { throw no("There are too many entries in a list.") }
        try text(d.school.name, "School"); try text(d.school.address, "Address", most: Limits.note); try text(d.school.contact, "Contact")
        guard (d.school.logo?.count ?? 0) <= Limits.logo else { throw no("The logo is too large.") }
        guard (0...240).contains(d.settings.coverAfter) else { throw no("The time until covering is wrong.") }

        // Years
        for y in d.years {
            try name(y.name, "A year")
            guard y.from <= y.to, y.to.number - y.from.number <= 800 else { throw no("\(y.name): the last day must come after the first, and within about two years.") }
            guard y.terms.count <= Limits.few, y.holidays.count <= Limits.few * 3 else { throw no("\(y.name) has too many terms or holidays.") }
            var last: Term?
            for t in y.terms {
                try name(t.name, "A term")
                guard t.from <= t.to, y.from <= t.from, t.to <= y.to else { throw no("\(t.name) must lie inside \(y.name), and end after it begins.") }
                if let last {
                    guard last.to < t.from else { throw no("\(last.name) and \(t.name) overlap.") }
                    guard !t.isClosed || last.isClosed else { throw no("\(t.name) cannot be closed while \(last.name) before it is open.") }
                }
                if let c = t.closing {
                    guard t.before == nil else { throw no("\(t.name) is closed and open at once.") }
                    if old?.years[id: y.id]?.terms.first(where: { $0.id == t.id })?.closing != c { try frame(c.frame, y, d) }
                }
                guard t.log.count <= 200_000 else { throw no("\(t.name) has too many corrections.") }
                for c in t.log { try text(c.reason, "A reason", most: Limits.note); guard c.lines.count <= 61 else { throw no("\(t.name) has a correction that is too long.") }; for l in c.lines { try text(l.text, "A correction", most: Limits.note * 3) } }
                last = t
            }
            for h in y.holidays { try name(h.name, "A holiday"); guard h.from <= h.to, h.from <= y.to, y.from <= h.to else { throw no("\(h.name) must touch \(y.name), and end after it begins.") } }
        }
        // Lists
        for s in d.subjects { try name(s.name, "A subject"); try text(s.short, s.name); guard abs(s.rank) <= Limits.id else { throw no("The order of the subjects is wrong.") } }
        for t in d.teachers {
            try name(t.name, "A teacher"); try text(t.short, t.name)
            guard t.off.count <= 200, t.off.allSatisfy({ (1...7).contains($0.day) && 0 <= $0.from && $0.from < $0.to && $0.to <= 1440 }) else { throw no("\(t.name): a time that is not free is wrong.") }
        }
        for r in d.rooms { try name(r.name, "A room") }
        for r in d.reasons { try name(r.name, "A reason") }
        for c in d.countings { try counting(c) }
        for s in d.scales { try scale(s) }

        // Pupils and classes
        var yearOf: [ID: ID] = [:]
        for k in d.classes { yearOf[k.id] = k.year }
        let years = Dictionary(uniqueKeysWithValues: d.years.map { ($0.id, $0) })
        let pupilIDs = d.pupils.map(\.id), samePupils = old.map { $0.pupils.map(\.id) == pupilIDs } ?? false, isPupil = Set(pupilIDs)
        let sameYears = old.map { $0.years == d.years && $0.classes.map(\.id) == d.classes.map(\.id) && $0.classes.map(\.year) == d.classes.map(\.year) } ?? false
        if !(sameYears && old?.pupils == d.pupils) {
            for p in d.pupils {
                guard p.isErased || !(p.first + p.last).trimmingCharacters(in: .whitespaces).isEmpty else { throw no("A pupil needs a name.") }
                try text(p.first, "A pupil"); try text(p.last, "A pupil"); try text(p.number, "A pupil’s number"); try text(p.note, "A note", most: Limits.note)
                guard p.guardians.count <= 10, p.stays.count <= Limits.few else { throw no("\(p.name(lastFirst: false)) has too many guardians or classes.") }
                for g in p.guardians { for t in [g.name, g.relation, g.phone, g.email] { try text(t, "A guardian") } }
                try stays(p, years, yearOf)
            }
        }
        let reasons = Set(d.reasons.map(\.id)), periods = Set(d.plans.flatMap { $0.periods.map(\.id) }), sameRefs = sameYears && samePupils && old?.reasons == d.reasons && old?.plans.flatMap { $0.periods.map(\.id) } == d.plans.flatMap { $0.periods.map(\.id) }
        var entries = 0
        for k in d.classes {
            entries += k.registers.reduce(0) { $0 + $1.entries.count }
            guard let y = years[k.year] else { throw no("The year of a class is not there.") }
            guard d.scales[id: k.scale] != nil, k.teacher == 0 || d.teachers[id: k.teacher] != nil, k.room == 0 || d.rooms[id: k.room] != nil else { throw no("\(k.name): its scale, teacher or room is not there.") }
            if sameRefs, old?.classes[id: k.id] == k { continue }
            try name(k.name, "A class")
            for (a, b) in zip(k.registers, k.registers.dropFirst()) { guard a.isBefore(b) else { throw no("\(k.name): a register is there twice, or not in order.") } }
            for r in k.registers {
                guard let t = y.term(on: r.day) else { throw no("The register of \(k.name) for \(r.day.long) would lie outside the terms.") }
                _ = t
                guard (r.period == 0) == (r.course == 0), r.period == 0 || periods.contains(r.period) else { throw no("\(k.name): the lesson of a register is not there.") }
                if r.course != 0 { guard d.courses[id: r.course]?.klass == k.id else { throw no("\(k.name): the course of a register is not there.") } }
                for e in r.entries.all {
                    guard isPupil.contains(ID(e.pupil)) else { throw no("\(k.name): a pupil of a register is not there.") }
                    guard e.value.reason == 0 || e.value.state == .absent && reasons.contains(e.value.reason) else { throw no("\(k.name): a reason in a register is not there.") }
                }
            }
        }
        guard entries <= Limits.entries else { throw no("There are more than \(Limits.entries) entries in registers.") }

        // Courses
        var seen: Set<[ID]> = [], marks = 0
        let isSame = sameYears && samePupils && old?.countings == d.countings
        for c in d.courses {
            guard let y = yearOf[c.klass].flatMap({ years[$0] }) else { throw no("The class of a course is not there.") }
            guard let s = d.subjects[id: c.subject] else { throw no("The subject of a course is not there.") }
            let what = "\(s.name), \(d.classes[id: c.klass]?.name ?? "")"
            guard seen.insert([c.klass, c.subject]).inserted else { throw no("\(what): a class can have a subject only once.") }
            guard let own = d.countings[id: c.counting], c.teacher == 0 || d.teachers[id: c.teacher] != nil, c.room == 0 || d.rooms[id: c.room] != nil else { throw no("\(what): its counting, teacher or room is not there.") }
            for w in c.works { marks += w.marks.count }
            if isSame, old?.courses[id: c.id] == c { continue }
            guard (0...Limits.weight).contains(c.weight), Set(c.without).count == c.without.count, c.without.allSatisfy(isPupil.contains) else { throw no("\(what): the weight, or who does not take it, is wrong.") }
            guard c.works.count <= Limits.works, c.homework.count <= Limits.homework else { throw no("\(what): more than \(Limits.works) works or \(Limits.homework) pieces of homework do not fit.") }
            guard Set(c.works.map(\.highest)).count <= Limits.highs else { throw no("\(what): at most \(Limits.highs) different numbers of highest points fit in one course.") }
            for w in c.works {
                try name(w.title, "A work")
                guard let t = y.terms.first(where: { $0.id == w.term }) else { throw no("\(what): the term of “\(w.title)” is not there.") }
                guard t.from <= w.day, w.day <= t.to else { throw no("“\(w.title)” (\(what)) on \(w.day.long) would lie outside \(t.name).") }
                let parts = t.closing.map { f in f.frame.courses[id: c.id].flatMap { f.frame.countings[id: $0.counting] }?.parts ?? [] } ?? own.parts
                guard parts.contains(where: { $0.id == w.part }) else { throw no("“\(w.title)” (\(what)) belongs to a part that the counting does not have.") }
                guard (1...Limits.points).contains(w.highest) else { throw no("“\(w.title)”: the highest points must be from 0.01 to 1000.") }
                guard (0...Limits.weight).contains(w.weight) else { throw no("“\(w.title)”: the weight must be from 0 to 1000.") }
                for m in w.marks.all {
                    guard isPupil.contains(ID(m.pupil)) else { throw no("“\(w.title)”: a pupil is not there.") }
                    if case .points(let n) = m.value { guard n >= 0, n <= w.highest else { throw no("“\(w.title)”: \(Numbers.text(n)) is more than the highest points, \(Numbers.text(w.highest)).") } }
                }
            }
            for h in c.homework {
                try name(h.title, "Homework"); try text(h.text, h.title, most: Limits.note)
                guard h.set <= h.due else { throw no("“\(h.title)” is due before it is set.") }
                guard h.done.all.allSatisfy({ isPupil.contains(ID($0.pupil)) }) else { throw no("“\(h.title)”: a pupil is not there.") }
            }
        }
        guard marks <= Limits.marks else { throw no("There are more than \(Limits.marks) marks.") }
        // Remarks
        let terms = Set(d.years.flatMap { $0.terms.map(\.id) })
        if !(sameYears && samePupils && old?.remarks == d.remarks) {
            var there: Set<[ID]> = []
            for r in d.remarks {
                guard terms.contains(r.term), isPupil.contains(r.pupil), Remark.slots.indices.contains(r.slot), there.insert([r.term, r.pupil, r.slot]).inserted else { throw no("A remark belongs to nobody, or is there twice.") }
                try text(r.text, "A remark", most: Limits.note)
            }
        }
        for p in d.plans { try plan(p, d, yearOf) }
        for c in d.cards {
            try name(c.name, "A report card")
            guard (1...Limits.few).contains(c.blocks.count) else { throw no("“\(c.name)” needs 1 to \(Limits.few) blocks.") }
            for b in c.blocks { try text(b.text, c.name, most: Limits.note); guard Remark.slots.indices.contains(b.slot), Set(b.extras).count == b.extras.count else { throw no("“\(c.name)” has a block that is wrong.") } }
        }
    }

    static func counting(_ c: Counting) throws(Refusal) {
        guard !c.name.isEmpty, c.name.count <= Limits.text else { throw Refusal("A counting needs a name of at most \(Limits.text) characters.") }
        guard (1...Limits.parts).contains(c.parts.count) else { throw Refusal("“\(c.name)” needs 1 to \(Limits.parts) parts.") }
        var names: Set<String> = [], numbers: Set<ID> = []
        for p in c.parts {
            let n = Words.fold(p.name)
            guard !n.isEmpty, p.name.count <= Limits.text, names.insert(n).inserted, numbers.insert(p.id).inserted else { throw Refusal("“\(c.name)”: each part needs a name of its own.") }
            guard (1...Limits.weight).contains(p.weight) else { throw Refusal("“\(p.name)”: the weight must be from 0.01 to 1000.") }
        }
    }
    static func scale(_ s: Scale) throws(Refusal) {
        guard !s.name.isEmpty, s.name.count <= Limits.text else { throw Refusal("A scale needs a name of at most \(Limits.text) characters.") }
        guard (0...2).contains(s.places), s.steps.count <= Limits.steps else { throw Refusal("“\(s.name)”: at most \(Limits.steps) grades and 2 places fit.") }
        for x in s.steps { guard !x.grade.trimmingCharacters(in: .whitespaces).isEmpty, x.grade.count <= 20, x.remark.count <= Limits.text, (0...10_000).contains(x.from) else { throw Refusal("“\(s.name)”: each grade needs a short name, and a lowest percent from 0 to 100.") } }
        guard zip(s.steps, s.steps.dropFirst()).allSatisfy({ $0.from > $1.from }) else { throw Refusal("“\(s.name)”: each grade must begin lower than the one above it.") }
        if let l = s.steps.last { guard l.from == 0 else { throw Refusal("“\(s.name)”: the lowest grade must begin at 0, or some averages would have no grade.") } }
    }
    private static func stays(_ p: Pupil, _ years: [ID: Year], _ yearOf: [ID: ID]) throws(Refusal) {
        var last: Stay?
        for s in p.stays {
            guard let y = yearOf[s.klass].flatMap({ years[$0] }) else { throw Refusal("The class of \(p.name(lastFirst: false)) is not there.") }
            guard s.to.map({ s.from <= $0 }) ?? true, s.touches(y.from, y.to) else { throw Refusal("\(p.name(lastFirst: false)): the time in a class must touch \(y.name), and end after it begins.") }
            if let last { guard let end = last.to, end < s.from else { throw Refusal("\(p.name(lastFirst: false)) would be in two classes at once.") } }
            last = s
        }
    }
    private static func frame(_ f: Frame, _ y: Year, _ d: Document) throws(Refusal) {
        let bad = Refusal("What was kept when a term was closed is not right.")
        for c in f.countings { try counting(c) }
        for s in f.scales { try scale(s) }
        guard f.classes.count <= Limits.classes, f.courses.count <= Limits.courses, f.pupils.count <= Limits.pupils else { throw bad }
        for k in f.classes { guard k.year == y.id, k.registers.isEmpty, f.scales[id: k.scale] != nil else { throw bad } }
        for c in f.courses { guard f.classes[id: c.klass] != nil, f.subjects[id: c.subject] != nil, f.countings[id: c.counting] != nil, c.works.isEmpty, c.homework.isEmpty, (0...Limits.weight).contains(c.weight) else { throw bad } }
        let yearOf = Dictionary(uniqueKeysWithValues: f.classes.map { ($0.id, y.id) })
        // The year may have got other dates since; the classes are what matters
        for p in f.pupils {
            guard d.pupils[id: p.id] != nil, p.stays.allSatisfy({ yearOf[$0.klass] != nil }), zip(p.stays, p.stays.dropFirst()).allSatisfy({ a, b in a.to.map { $0 < b.from } ?? false }) else { throw bad }
        }
    }
    private static func plan(_ p: Plan, _ d: Document, _ yearOf: [ID: ID]) throws(Refusal) {
        guard !p.name.isEmpty, p.name.count <= Limits.text, d.years[id: p.year] != nil else { throw Refusal("A timetable needs a name and a year.") }
        guard !p.days.isEmpty, p.days.allSatisfy({ (1...7).contains($0) }), zip(p.days, p.days.dropFirst()).allSatisfy({ $0 < $1 }), (1...4).contains(p.weeks) else { throw Refusal("“\(p.name)” needs school days and 1 to 4 weeks.") }
        guard (1...30).contains(p.periods.count), p.lessons.count <= Limits.lessons, p.wants.count <= Limits.wants else { throw Refusal("“\(p.name)” needs 1 to 30 lesson times, and at most \(Limits.lessons) lessons.") }
        for x in p.periods { guard !x.name.isEmpty, x.name.count <= Limits.text, 0 <= x.from, x.from < x.to, x.to <= 1440 else { throw Refusal("“\(p.name)”: a lesson time needs a name, and must end after it begins.") } }
        guard zip(p.periods, p.periods.dropFirst()).allSatisfy({ $0.to <= $1.from }) else { throw Refusal("“\(p.name)”: the lesson times overlap or are not in order.") }
        for l in p.lessons {
            guard let c = d.courses[id: l.course], yearOf[c.klass] == p.year else { throw Refusal("“\(p.name)”: the course of a lesson is not there.") }
            guard l.teacher == 0 || d.teachers[id: l.teacher] != nil, l.room == 0 || d.rooms[id: l.room] != nil else { throw Refusal("“\(p.name)”: the teacher or room of a lesson is not there.") }
            guard p.days.contains(l.day), l.weeks > 0, l.weeks & ~p.everyWeek == 0 else { throw Refusal("“\(p.name)”: a lesson would lie on a day or in a week that is not there.") }
            guard p.span(l) != nil else { throw Refusal("“\(p.name)”: a lesson would go over a break or the end of the day.") }
        }
        for w in p.wants {
            guard let c = d.courses[id: w.course], yearOf[c.klass] == p.year else { throw Refusal("“\(p.name)”: the course of a wanted lesson is not there.") }
            guard (1...Limits.perWeek).contains(w.count), (1...6).contains(w.length), w.weeks > 0, w.weeks & ~p.everyWeek == 0 else { throw Refusal("“\(p.name)”: a wanted lesson is wrong.") }
        }
    }
}
extension Plan {
    /// The places of the lesson in the list of periods; nil when it does not fit.
    public func span(_ l: Lesson) -> Range<Int>? { periods.firstIndex { $0.id == l.period }.flatMap { span(at: $0, length: l.length) } }
    public func span(at n: Int, length: Int) -> Range<Int>? {
        guard length >= 1, length <= 30, n + length <= periods.count, periods[n..<n + length].allSatisfy({ !$0.isBreak }) else { return nil }
        return n..<n + length
    }
}
