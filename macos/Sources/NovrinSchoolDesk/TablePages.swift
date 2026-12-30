import NovrinUI
import SchoolCore
import SwiftUI

// The three pages with a table: attendance, marks, homework.

struct AttendancePage: View {
    let model: DeskModel
    var body: some View {
        VStack(spacing: 12) {
            Bar(model: model, title: "Attendance", hasKlass: true) {
                HStack(spacing: 6) {
                    Button("‹") { step(-1) }.accessibilityLabel("Day before")
                    DayLine("Day", Binding { model.day } set: { model.dayChosen = $0 }).environment(\.skin, .dark)
                    Button("›") { step(1) }.accessibilityLabel("Day after")
                    Button("Today") { model.newDay(now: true); model.dayChosen = nil }
                }
                .buttonStyle(.chip)
            }
            if let k = model.klass, let t = model.term, let y = model.year {
                let day = model.day
                if t.from > model.today || t.to < model.today, model.dayChosen == nil { Banner(text: "Today is not in \(t.name). This is \(day.long).") }
                Pane(title: day.withWeekday + (t.isClosed ? ". \(t.name) is closed: a change needs a reason." : "")) {
                    if let h = y.holiday(on: day) { Note("\(h.name). No register is kept on a holiday.") } else {
                        BoardView(board: board(k, t, day), model: model).frame(maxHeight: .infinity)
                        Note(help)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
                .frame(maxHeight: .infinity, alignment: .top)
            } else { Nothing(text: "Registers belong to a class in a term. Make both first.", button: "Go to Classes") { model.section = .classes } }
        }
    }
    /// The next day on which this school teaches.
    private func step(_ n: Int) {
        guard let y = model.year, let t = model.term else { return }
        let days = Set(Timetable.plan(model.document, on: model.day)?.days ?? [1, 2, 3, 4, 5])
        var d = model.day.adding(days: n)
        while t.from <= d, d <= t.to, !days.contains(d.weekday) || y.holiday(on: d) != nil { d = d.adding(days: n) }
        if t.from <= d, d <= t.to { model.dayChosen = d } else { model.say("\(t.name) \(n < 0 ? "begins" : "ends") here.") }
    }
    private var reasons: [Reason] { Array(model.document.reasons.prefix(9)) }
    private var help: String {
        "P present · L late · A absent · " + reasons.enumerated().map { "\($0 + 1) absent, \($1.name.lowercased())" }.joined(separator: " · ") + " · ⌫ no entry. Click the heading of a column: everybody without an entry is present."
    }
    /// A column is the whole day (0) or one lesson: its period and course in one number.
    private struct Slot { var id: ID, period: ID, course: ID, title: String, sub: String }
    private func board(_ k: Klass, _ t: Term, _ day: Day) -> Board {
        let d = model.document, book = model.book
        var slots = [Slot(id: 0, period: 0, course: 0, title: "Day", sub: "whole day")]
        func add(_ period: ID, _ c: Course, _ name: String) {
            guard !slots.contains(where: { $0.period == period && $0.course == c.id }) else { return }
            slots.append(Slot(id: slots.count, period: period, course: c.id, title: name, sub: d.subjects[id: c.subject]?.brief ?? "?"))
        }
        let mine = Set(d.courses.filter { $0.klass == k.id }.map(\.id))
        if let (_, all) = Timetable.lessons(d, on: day) { for l in all where mine.contains(l.course) { if let c = d.courses[id: l.course] { add(l.period, c, periodName(l.period)) } } }
        // Registers of lessons that the timetable no longer has
        for r in k.registers where r.day == day && r.course != 0 { if let c = d.courses[id: r.course] { add(r.period, c, periodName(r.period)) } }
        let kept = Dictionary(k.registers.filter { $0.day == day }.map { ([$0.period, $0.course], $0) }) { a, _ in a }
        var pupils = d.pupils(of: k.id, on: day)
        // Entries of somebody who moved away since are still to be seen
        let here = Set(pupils.map(\.id)), left = Set(kept.values.flatMap { $0.entries.all.map { ID($0.pupil) } }).subtracting(here)
        pupils += Names.sorted(left.compactMap { d.pupils[id: $0] })
        let bySlot = Dictionary(uniqueKeysWithValues: slots.map { ($0.id, $0) }), names = Dictionary(uniqueKeysWithValues: pupils.map { ($0.id, d.name($0)) })
        let numbers = Dictionary(uniqueKeysWithValues: d.reasons.enumerated().map { ($1.id, $1) }), all = reasons, last = slots.count
        let columns = slots.map { s in Board.Column(id: s.id, title: s.title, sub: s.sub, width: s.id == 0 ? 86 : 78, kind: .keys, headWords: "Everybody else present: \(s.title), \(s.sub)") }
            + [Board.Column(id: last, title: "Absent", sub: "days in term", width: 82, kind: .fixed), .init(id: last + 1, title: "Not excused", sub: "days in term", width: 86, kind: .fixed), .init(id: last + 2, title: "Late", sub: "days, lessons", width: 82, kind: .fixed)]
        let klass = k.id
        func set(_ who: [(pupil: ID, presence: Presence?)], _ s: Slot, _ what: String) -> String? {
            do { try model.enter("Attendance", in: t, what) { try $0.set(who, klass: klass, day: day, period: s.period, course: s.course) }; return nil } catch { return error.localizedDescription }
        }
        func can(_ p: ID, _ s: Slot) -> Bool { s.course == 0 || d.courses[id: s.course]?.without.contains(p) != true }
        return Board(key: "attendance \(k.id) \(day.text)", name: "Attendance of \(k.name) on \(day.long)", rows: pupils.map { .init(id: $0.id, title: d.name($0), sub: here.contains($0.id) ? "" : "left") }, columns: columns, cell: { p, c in
            guard let s = bySlot[c] else {
                guard let a = book?.attendance(p) else { return .init(text: "", isFixed: true) }
                let n = c == last ? a.days.absent : c == last + 1 ? a.days.open : a.days.late
                return .init(text: c == last + 2 ? "\(n), \(a.lessons.late)" : "\(n)", tone: c == last + 1 && n > 0 ? .alarm : .soft, isFixed: true)
            }
            guard can(p, s) else { return .init(text: "·", tone: .faint, words: "does not take it", isFixed: true) }
            guard let e = kept[[s.period, s.course]]?.entries[p] else { return .init(text: "–", tone: .faint, words: "no entry") }
            switch e.state {
            case .present: return .init(text: "P", tone: .good, words: "present")
            case .late: return .init(text: "L", tone: .strong, words: "late")
            case .absent:
                let r = numbers[e.reason]
                return .init(text: r.map { "A " + $0.name } ?? "A", tone: r?.isExcused == true ? .soft : .alarm, words: "absent" + (r.map { ", \($0.name)" } ?? ", no reason"))
            }
        }, enter: { p, c, text in
            guard let s = bySlot[c] else { return nil }
            let new: Presence?
            switch text.lowercased() {
            case "": new = nil
            case "p", " ": new = Presence(.present)
            case "l": new = Presence(.late)
            case "a": new = Presence(.absent)
            default:
                guard let n = Int(text), all.indices.contains(n - 1) else { return "“\(text)” is no entry here. P, L, A or a number for the reason." }
                new = Presence(.absent, reason: all[n - 1].id)
            }
            return set([(p, new)], s, "\(names[p] ?? "?"), \(day.short), \(s.title.lowercased())")
        }, head: { c in
            guard let s = bySlot[c] else { return }
            let who = pupils.filter { here.contains($0.id) && can($0.id, s) && kept[[s.period, s.course]]?.entries[$0.id] == nil }.map { (pupil: $0.id, presence: Presence?.some(Presence(.present))) }
            guard !who.isEmpty else { model.say("Everybody has an entry already."); return }
            if let why = set(who, s, "\(Numbers.count(who.count, "pupil")) present, \(day.short)") { model.say(why) } else if !t.isClosed { model.say("\(Numbers.count(who.count, "pupil")) marked present") }
        }, choose: { model.pupilID = $0; model.section = .pupils }, menu: { p, c in
            guard let s = bySlot[c] else { return [] }
            func one(_ t: String, _ x: Presence?) -> (String, @MainActor () -> Void) { (t, { if let why = set([(p, x)], s, "\(names[p] ?? "?"), \(day.short), \(s.title.lowercased())") { model.say(why) } }) }
            return [one("Present", Presence(.present)), one("Late", Presence(.late)), one("Absent, no reason", Presence(.absent))] + d.reasons.map { one("Absent, \($0.name)", Presence(.absent, reason: $0.id)) } + [one("No entry", nil)]
        })
    }
    private func periodName(_ id: ID) -> String {
        for p in model.document.plans { if let x = p.periods.first(where: { $0.id == id }) { return x.name.count < 3 ? "Lesson \(x.name)" : x.name } }
        return "Lesson"
    }
}

struct MarksPage: View {
    let model: DeskModel
    var body: some View {
        VStack(spacing: 12) {
            Bar(model: model, title: "Marks", hasKlass: true, hasCourse: true) { Button("New Work…") { model.newWork() }.buttonStyle(MainButton()) }
            if let k = model.klass, let c = model.course, let t = model.term, let b = model.book {
                Pane(title: t.isClosed ? "\(t.name) is closed: a change needs a reason, which is printed on the card." : counting(c)) {
                    BoardView(board: board(k, c, t, b), model: model).frame(maxHeight: .infinity)
                    Note("Type the points, then Return, Tab or an arrow. M missing · E excused · ⌫ not entered yet · 0 is a mark like any other. Click a heading to change the work, and a result to see how it comes about. * Not everything is there yet.")
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            } else { Nothing(text: "Marks belong to a subject of a class. Make both first.", button: "Go to Classes") { model.section = .classes } }
        }
    }
    private func counting(_ c: Course) -> String {
        guard let n = model.document.countings[id: c.counting] else { return "" }
        return n.name + ": " + n.parts.map { "\($0.name) \(Numbers.text($0.weight, comma: model.comma))" }.joined(separator: ", ") + (n.missingIsZero ? ". Missing counts as 0." : ". Missing is left out.")
    }
    private func board(_ k: Klass, _ c: Course, _ t: Term, _ b: Book) -> Board {
        let d = model.document, comma = d.settings.comma, frame = b.frame
        let parts = (frame.countings[id: frame.courses[id: c.id]?.counting ?? 0] ?? d.countings[id: c.counting])?.parts ?? []
        let order = Dictionary(uniqueKeysWithValues: parts.enumerated().map { ($1.id, $0) }), name = Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0.name) })
        let works = c.works.filter { $0.term == t.id }.sorted { (order[$0.part] ?? 99, $0.day.number, $0.id) < (order[$1.part] ?? 99, $1.day.number, $1.id) }
        let byID = Dictionary(uniqueKeysWithValues: works.map { ($0.id, $0) }), pupils = d.pupils(of: k.id, t.from, t.to, with: works), course = c.id, subject = c.subject
        let names = Dictionary(uniqueKeysWithValues: pupils.map { ($0.id, d.name($0)) }), without = Set(c.without)
        func wide(_ s: String) -> CGFloat { min(150, max(84, ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 14)) }
        func under(_ w: Work) -> String { "of \(Numbers.text(w.highest, comma: comma)) · \(name[w.part] ?? "?")" }
        let columns = works.map { w in Board.Column(id: w.id, title: w.title, sub: under(w), width: max(wide(w.title), min(150, wide(under(w)) - 10)), kind: .typed(alone: "me"), headWords: "Change \(w.title), \(under(w))") }
            + [Board.Column(id: 0, title: "Result", sub: "in percent", width: 96, kind: .fixed)]
        func set(_ m: Mark?, _ p: ID, _ w: Work) -> String? {
            do { try model.enter("Mark", in: t, "\(names[p] ?? "?"), \(w.title): \(m == nil ? "not entered" : Say.mark(m, comma: comma))") { try $0.set(m, pupil: p, work: w.id, course: course) }; return nil } catch { return error.localizedDescription }
        }
        return Board(key: "marks \(c.id) \(t.id)", name: "Marks of \(d.title(c)), \(t.name)", rows: pupils.map { p in .init(id: p.id, title: d.name(p), sub: b.home(p.id).flatMap { $0 == k.id ? nil : "now \(frame.classes[id: $0]?.name ?? "?")" } ?? (b.home(p.id) == nil ? "left" : without.contains(p.id) ? "not taking it" : "")) }, columns: columns, cell: { p, id in
            guard let w = byID[id] else {
                guard let r = b.result(p, subject: subject), r.klass == k.id else { return .init(text: "", isFixed: true) }
                return .init(text: Say.result(r, comma: comma), tone: .strong, words: Say.result(r, comma: comma) + (r.isFull ? "" : ", not complete"), isFixed: true)
            }
            switch w.marks[p] {
            case nil: return .init(text: "–", tone: .faint, words: "not entered yet")
            case .missing: return .init(text: "M", tone: .alarm, words: "missing")
            case .excused: return .init(text: "E", tone: .soft, words: "excused")
            case let m: return .init(text: Say.mark(m, comma: comma))
            }
        }, enter: { p, id, text in
            guard let w = byID[id] else { return nil }
            switch text.lowercased() {
            case "": return set(nil, p, w)
            case "m": return set(.missing, p, w)
            case "e": return set(.excused, p, w)
            default:
                guard let n = Numbers.read(text) else { return "“\(text)” cannot be read. Type points with at most two decimals, M or E." }
                guard n <= w.highest else { return "\(Numbers.text(n, comma: comma)) is more than the highest points, \(Numbers.text(w.highest, comma: comma))." }
                return set(.points(n), p, w)
            }
        }, click: { p, _ in if b.result(p, subject: subject) != nil { model.sheet = .explain(p, subject: subject) } }, head: { id in if let w = byID[id] { model.sheet = .work(w, course) } }, choose: { model.pupilID = $0; model.section = .pupils }, menu: { p, id in
            guard let w = byID[id] else { return [] }
            return [("Missing", Mark?.some(.missing)), ("Excused", .excused), ("Not entered yet", nil)].map { t, m in (t, { if let why = set(m, p, w) { model.say(why) } }) }
        })
    }
}

struct HomeworkPage: View {
    let model: DeskModel
    var body: some View {
        VStack(spacing: 12) {
            Bar(model: model, title: "Homework", hasKlass: true, hasCourse: true) { Button("New Homework…") { model.newHomework() }.buttonStyle(MainButton()) }
            if let k = model.klass, let c = model.course, let t = model.term {
                let all = c.homework.filter { $0.due >= t.from && $0.set <= t.to }.sorted { ($0.due.number, $0.id) > ($1.due.number, $1.id) }
                Pane(title: "\(model.document.title(c)), the latest first") {
                    if all.isEmpty { Note("No homework in \(t.name) yet."); Spacer(minLength: 0) } else {
                        BoardView(board: board(k, c, t, all), model: model).frame(maxHeight: .infinity)
                        Note("I handed in · L late · N not handed in · E excused · ⌫ no entry. Click a heading to change the homework or read its text. Homework is not a mark: for marks make a work on the page Marks.")
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            } else { Nothing(text: "Homework belongs to a subject of a class. Make both first.", button: "Go to Classes") { model.section = .classes } }
        }
    }
    private func board(_ k: Klass, _ c: Course, _ t: Term, _ all: [Homework]) -> Board {
        let d = model.document, byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }), without = Set(c.without), course = c.id
        var pupils = d.pupils(of: k.id, max(t.from, all.map(\.set).min() ?? t.from), t.to)
        let here = Set(pupils.map(\.id))
        pupils += Names.sorted(Set(all.flatMap { $0.done.all.map { ID($0.pupil) } }).subtracting(here).compactMap { d.pupils[id: $0] })
        let columns = [Board.Column(id: 0, title: "Not in", sub: "in this term", width: 80, kind: .fixed)] + all.map { h in Board.Column(id: h.id, title: h.title, sub: "due \(h.due.day) \(Day.months[h.due.month - 1].prefix(3)) · \(h.done.all.count { $0.value == .yes || $0.value == .late }) in", width: 128, kind: .keys, headWords: "Change \(h.title)") }
        func set(_ x: HandIn?, _ p: ID, _ h: ID) -> String? {
            do {
                try model.edit { try $0.change("Homework") { try $0.update(course: course) { c in
                    guard let n = c.homework.firstIndex(where: { $0.id == h }) else { throw Refusal("This homework is not there any more.") }
                    c.homework[n].done[p] = x
                } } }
                return nil
            } catch { return error.localizedDescription }
        }
        return Board(key: "homework \(c.id) \(t.id)", name: "Homework of \(d.title(c))", rows: pupils.map { .init(id: $0.id, title: d.name($0), sub: without.contains($0.id) ? "not taking it" : "") }, columns: columns, cell: { p, id in
            guard let h = byID[id] else { let n = all.count { $0.done[p] == .no }; return .init(text: n == 0 ? "" : "\(n)", tone: .alarm, isFixed: true) }
            switch h.done[p] {
            case .yes: return .init(text: "In", tone: .good, words: "handed in")
            case .late: return .init(text: "Late", tone: .strong, words: "handed in late")
            case .no: return .init(text: "Not in", tone: .alarm, words: "not handed in")
            case .excused: return .init(text: "Excused", tone: .soft)
            case nil: return .init(text: "–", tone: .faint, words: "no entry")
            }
        }, enter: { p, id, text in
            if text.isEmpty { return set(nil, p, id) }
            guard let x = HandIn(rawValue: text.lowercased()) else { return "“\(text)” is no entry here. I, L, N or E." }
            return set(x, p, id)
        }, head: { id in if let h = byID[id] { model.sheet = .homework(h, course) } }, choose: { model.pupilID = $0; model.section = .pupils }, menu: { p, id in
            [("Handed in", HandIn?.some(.yes)), ("Late", .late), ("Not handed in", .no), ("Excused", .excused), ("No entry", nil)].map { t, x in (t, { if let why = set(x, p, id) { model.say(why) } }) }
        })
    }
}
