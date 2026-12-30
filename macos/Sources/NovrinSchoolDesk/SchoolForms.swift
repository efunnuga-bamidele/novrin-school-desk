import NovrinUI
import SchoolCore
import SwiftUI

extension Limits {
    /// Weights and points of a form, in hundredths.
    static let someWeight = 1...Limits.weight, anyWeight = 0...Limits.weight
}
struct KlassForm: View {
    let model: DeskModel, old: Klass
    @State private var k: Klass
    init(model: DeskModel, old: Klass) { (self.model, self.old) = (model, old); _k = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New class" : "Change \(old.name)", button: old.id == 0 ? "Add Class" : "Save", isReady: { !k.name.isBlank }, go: {
            var x = k
            x.name = x.name.tidy
            try model.edit { try $0.change(old.id == 0 ? "New Class" : "Change Class") { d in
                if d.classes.contains(where: { $0.year == x.year && $0.id != x.id && Words.fold($0.name) == Words.fold(x.name) }) { throw Refusal("There is a class “\(x.name)” in this year already.") }
                if x.id == 0 { x.id = d.number() } else { x.registers = d.classes[id: x.id]?.registers ?? [] }
                d.classes.put(x)
            } }
            model.klassID = x.id
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) {
            Labelled("Name") { TextLine("Name", $k.name, example: "Such as JSS 2 or 4b") }
            FindOne(title: "Class teacher", all: model.teachers(), id: $k.teacher)
            FindOne(title: "Room", all: model.rooms(), id: $k.room)
            Labelled("Scale of grades") { Choice("Scale of grades", model.document.scales.map { ($0.id, $0.name) }, k.scale) { k.scale = $0 }.fixedSize() }
            Note("Teachers, rooms and scales are made under School.")
        }
    }
}
struct CourseForm: View {
    let model: DeskModel, old: Course
    @State private var c: Course
    @State private var weight: Int?
    init(model: DeskModel, old: Course) { (self.model, self.old) = (model, old); _c = State(initialValue: old); _weight = State(initialValue: old.weight) }
    var body: some View {
        let d = model.document, there = Set(d.courses.filter { $0.klass == old.klass && $0.id != old.id }.map(\.subject))
        let free = d.subjects.filter { !there.contains($0.id) }.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
        Form(model: model, title: old.id == 0 ? "A subject for \(d.classes[id: old.klass]?.name ?? "?")" : d.title(old), button: old.id == 0 ? "Add Subject" : "Save", isReady: { weight != nil }, go: {
            var x = c
            x.weight = weight ?? 100
            try model.edit { try $0.change(old.id == 0 ? "Add Subject" : "Change Subject") { d in
                if x.id == 0 { x.id = d.number(); d.courses.put(x); return }
                guard var now = d.courses[id: x.id] else { throw Refusal("This course is not there any more.") }
                (now.subject, now.teacher, now.room, now.weight) = (x.subject, x.teacher, x.room, x.weight)
                d.courses.put(now)
                if now.counting != x.counting { try d.count(course: x.id, by: x.counting) }
            } }
            model.courseID = x.id
            return old.id == 0 ? "Subject added" : "Saved"
        }) {
            if old.works.isEmpty { Labelled("Subject") { Choice("Subject", free.map { ($0.id, $0.name) }, c.subject) { c.subject = $0 }.fixedSize() } }
            FindOne(title: "Teacher", all: model.teachers(), id: $c.teacher)
            FindOne(title: "Room", all: model.rooms("The room of the class"), id: $c.room)
            Labelled("How marks count") { Choice("How marks count", d.countings.map { ($0.id, $0.name) }, c.counting) { c.counting = $0 }.fixedSize() }
            if let n = d.countings[id: c.counting] { Note(n.parts.map { "\($0.name) \(Numbers.text($0.weight, comma: model.comma))" }.joined(separator: ", ")) }
            Labelled("Weight in the overall result") { ValueLine.hundredths("Weight in the overall result", $weight, comma: model.comma, range: Limits.anyWeight, width: 90) }
            Note("1 is usual. 0 leaves the subject out of the overall result. Lessons that are in the timetable already keep their teacher and room.")
        }
    }
}
struct WithoutForm: View {
    let model: DeskModel, c: Course
    @State private var without: Set<ID>
    init(model: DeskModel, c: Course) { (self.model, self.c) = (model, c); _without = State(initialValue: Set(c.without)) }
    var body: some View {
        let d = model.document, y = d.classes[id: c.klass].flatMap { d.years[id: $0.year] }, all = y.map { d.pupils(of: c.klass, $0.from, $0.to) } ?? []
        Form(model: model, title: "Who takes \(d.title(c))", button: "Save", width: 420, go: {
            // Those who are not in the list stay as they are
            try model.edit { try $0.change("Who Takes It") { try $0.update(course: c.id) { $0.without = without.sorted() } } }
            return "Saved"
        }) {
            Note("Two subjects of a class that nobody takes both may lie at the same time. Somebody who has a mark in it still gets a result.")
            ScrollView { VStack(alignment: .leading, spacing: 5) { ForEach(all) { p in Switch(d.name(p), Binding { !without.contains(p.id) } set: { if $0 { without.remove(p.id) } else { without.insert(p.id) } }) } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 320)
        }
    }
}
struct WorkForm: View {
    let model: DeskModel, old: Work, course: ID
    @State private var w: Work
    @State private var highest: Int?
    @State private var weight: Int?
    init(model: DeskModel, old: Work, course: ID) { (self.model, self.old, self.course) = (model, old, course); _w = State(initialValue: old); _highest = State(initialValue: old.highest); _weight = State(initialValue: old.weight) }
    var body: some View {
        let d = model.document, c = d.courses[id: course], t = model.term, isNew = old.id == 0
        let kept = t?.closing.flatMap { f in f.frame.courses[id: course].flatMap { f.frame.countings[id: $0.counting] } }
        let own = kept ?? c.flatMap { d.countings[id: $0.counting] }, part = own?.parts.first { $0.id == w.part }
        Form(model: model, title: isNew ? "New work, \(c.map(d.title) ?? "?")" : old.title, button: isNew ? "Add Work" : "Save", isReady: { !w.title.isBlank && highest != nil && weight != nil }, go: save) {
            Labelled("Title") { TextLine("Title", $w.title, example: "Such as First test") }
            HStack(alignment: .bottom, spacing: 14) {
                Labelled("Counts as") { Choice("Counts as", (own?.parts ?? []).map { ($0.id, $0.name) }, w.part) { w.part = $0 }.fixedSize() }
                Labelled("Day") { DayLine("Day", $w.day) }
            }
            HStack(alignment: .bottom, spacing: 14) {
                Labelled("Highest points") { ValueLine.hundredths("Highest points", $highest, comma: model.comma, range: 1...Limits.points, width: 90) }
                if part?.byPoints != true { Labelled("Weight in its part") { ValueLine.hundredths("Weight in its part", $weight, comma: model.comma, range: Limits.anyWeight, width: 90) } }
                Spacer()
            }
            if part?.byPoints == true { Note("In “\(part!.name)” all points are added up, so a work with more points counts for more. A weight of its own is not used.") }
            if !isNew {
                Note(old.marks.count == 0 ? "No marks yet." : "\(Numbers.count(old.marks.count, "entry", "entries")). The points stay as they are when the highest points change.")
                Button("Remove This Work…") {
                    let id = old.id, course = course
                    if t?.isClosed == true { model.say("\(t!.name) is closed. Open it again to remove a work."); return }
                    model.ask("Remove “\(old.title)”?", old.marks.count == 0 ? "It has no marks." : "\(Numbers.count(old.marks.count, "entry", "entries")) of it go too.", "Remove Work") { try model.edit { try $0.change("Remove Work") { try $0.update(course: course) { $0.works.removeAll { $0.id == id } } } }; return "“\(old.title)” removed" }
                }
                .buttonStyle(PaperButton())
            }
        }
    }
    private func save() throws -> String? {
        var x = w
        (x.title, x.highest, x.weight) = (x.title.tidy, highest ?? w.highest, weight ?? w.weight)
        let isNew = old.id == 0, course = course
        try model.edit { try $0.change(isNew ? "New Work" : "Change Work") { d in
            if isNew { x.id = d.number(); try d.update(course: course) { $0.works.append(x) }; return }
            try d.update(course: course) { c in
                guard let n = c.works.firstIndex(where: { $0.id == x.id }) else { throw Refusal("This work is not there any more.") }
                // The marks are those of now
                x.marks = c.works[n].marks
                c.works[n] = x
            }
        } }
        return isNew ? "“\(x.title)” added" : "Saved"
    }
}
struct HomeworkForm: View {
    let model: DeskModel, old: Homework, course: ID
    @State private var h: Homework
    init(model: DeskModel, old: Homework, course: ID) { (self.model, self.old, self.course) = (model, old, course); _h = State(initialValue: old) }
    var body: some View {
        let d = model.document, isNew = old.id == 0
        Form(model: model, title: isNew ? "New homework, \(d.courses[id: course].map(d.title) ?? "?")" : old.title, button: isNew ? "Add Homework" : "Save", isReady: { !h.title.isBlank }, go: {
            var x = h
            (x.title, x.text) = (x.title.tidy, x.text.tidy)
            try model.edit { try $0.change(isNew ? "New Homework" : "Change Homework") { d in
                if isNew { x.id = d.number(); try d.update(course: course) { $0.homework.append(x) }; return }
                try d.update(course: course) { c in
                    guard let n = c.homework.firstIndex(where: { $0.id == x.id }) else { throw Refusal("This homework is not there any more.") }
                    x.done = c.homework[n].done
                    c.homework[n] = x
                }
            } }
            return isNew ? "“\(x.title)” added" : "Saved"
        }) {
            Labelled("Title") { TextLine("Title", $h.title, example: "Such as Exercise 4") }
            Labelled("What is to be done") { TextLine("What is to be done", $h.text, most: Limits.note, lines: 3...8) }
            HStack(spacing: 14) { Labelled("Set on") { DayLine("Set on", $h.set) }; Labelled("Due on") { DayLine("Due on", $h.due) }; Spacer() }
            if !isNew {
                Button("Remove This Homework…") {
                    let id = old.id, course = course
                    model.ask("Remove “\(old.title)”?", old.done.isEmpty ? "Nothing was written down for it." : "\(Numbers.count(old.done.count, "entry", "entries")) of it go too.", "Remove Homework") { try model.edit { try $0.change("Remove Homework") { try $0.update(course: course) { $0.homework.removeAll { $0.id == id } } } }; return "“\(old.title)” removed" }
                }
                .buttonStyle(PaperButton())
            }
        }
    }
}

// MARK: The year

struct YearForm: View {
    let model: DeskModel, old: Year
    @State private var y: Year
    init(model: DeskModel, old: Year) { (self.model, self.old) = (model, old); _y = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New school year" : "Change \(old.name)", button: old.id == 0 ? "Make Year" : "Save", width: 580, height: 460, isReady: { !y.name.isBlank }, go: {
            var x = y
            x.name = x.name.tidy
            x.terms.sort { $0.from < $1.from }
            x.holidays.sort { ($0.from, $0.id) < ($1.from, $1.id) }
            try model.edit { try $0.change(old.id == 0 ? "New Year" : "Change Year") { d in
                if x.id == 0 { x.id = d.number() }
                for n in x.terms.indices where x.terms[n].id == 0 { x.terms[n].id = d.number() }
                for n in x.holidays.indices where x.holidays[n].id == 0 { x.holidays[n].id = d.number() }
                d.years.put(x)
            } }
            if old.id == 0 { model.yearID = x.id }
            return old.id == 0 ? "\(x.name) is made" : "Saved"
        }) {
            HStack(alignment: .bottom, spacing: 14) { Labelled("Name") { TextLine("Name of the year", $y.name) }; Labelled("First day") { DayLine("First day", $y.from) }; Labelled("Last day") { DayLine("Last day", $y.to) } }
            Text("Terms").font(.system(size: 13, weight: .semibold))
            ForEach(y.terms.indices, id: \.self) { n in
                HStack(spacing: 8) {
                    TextLine("Name of term \(n + 1)", term(n, \.name, ""))
                    DayLine("Term \(n + 1) from", term(n, \.from, y.from)); DayLine("Term \(n + 1) to", term(n, \.to, y.to))
                    if y.terms.indices.contains(n), y.terms[n].isClosed { Image(systemName: "lock.fill").foregroundStyle(Tone.inkSecondary).frame(width: 24).help("Closed").accessibilityLabel("Closed") } else { IconButton("Remove term \(n + 1)", "trash") { settled { if y.terms.indices.contains(n) { y.terms.remove(at: n) } } } }
                }
            }
            Button("Add a Term") { let from = min(y.terms.last?.to.adding(days: 1) ?? y.from, y.to); y.terms.append(Term(name: "Term \(y.terms.count + 1)", from: from, to: y.to)) }.buttonStyle(PaperButton())
            Text("Holidays").font(.system(size: 13, weight: .semibold))
            ForEach(y.holidays.indices, id: \.self) { n in
                HStack(spacing: 8) {
                    TextLine("Name of holiday \(n + 1)", holiday(n, \.name, ""))
                    DayLine("Holiday \(n + 1) from", holiday(n, \.from, y.from)); DayLine("Holiday \(n + 1) to", holiday(n, \.to, y.to))
                    IconButton("Remove holiday \(n + 1)", "trash") { settled { if y.holidays.indices.contains(n) { y.holidays.remove(at: n) } } }
                }
            }
            Button("Add Holidays") { let day = min(max(model.today, y.from), y.to); y.holidays.append(Holiday(name: "Holiday", from: day, to: day)) }.buttonStyle(PaperButton())
        }
    }
    /// A day that is still being typed belongs to its own line, before the lines move up.
    private func settled(_ go: @escaping @MainActor () -> Void) { NSApp.keyWindow?.makeFirstResponder(nil); DispatchQueue.main.async { go() } }
    private func term<V>(_ n: Int, _ k: WritableKeyPath<Term, V>, _ none: V) -> Binding<V> { Binding { y.terms.indices.contains(n) ? y.terms[n][keyPath: k] : none } set: { if y.terms.indices.contains(n) { y.terms[n][keyPath: k] = $0 } } }
    private func holiday<V>(_ n: Int, _ k: WritableKeyPath<Holiday, V>, _ none: V) -> Binding<V> { Binding { y.holidays.indices.contains(n) ? y.holidays[n][keyPath: k] : none } set: { if y.holidays.indices.contains(n) { y.holidays[n][keyPath: k] = $0 } } }
}
/// The classes of another year, without pupils.
struct NextYearForm: View {
    let model: DeskModel, y: Year
    @State private var from: ID = 0
    var body: some View {
        let d = model.document, others = d.years.filter { $0.id != y.id && !d.classes(of: $0.id).isEmpty }
        Form(model: model, title: "Classes for \(y.name)", button: "Copy Classes", isReady: { from != 0 }, go: {
            try model.edit { try $0.change("Copy Classes") { $0.copyClasses(from: from, to: y.id) } }
            model.yearID = y.id
            return "Classes copied"
        }) {
            Labelled("Copy them from") { Choice("Copy them from", [(0, "Choose")] + others.map { ($0.id, $0.name) }, from) { from = $0 }.fixedSize() }
            Note("Classes with their subjects, teachers and rooms are copied, and the last timetable. Marks, registers and pupils are not: who goes up is for you to say. Afterwards open the old class on the page Classes and use “Move Pupils…”.")
        }
    }
}

// MARK: Lists

struct SubjectForm: View {
    let model: DeskModel, old: Subject
    @State private var x: Subject
    init(model: DeskModel, old: Subject) { (self.model, self.old) = (model, old); _x = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New subject" : old.name, button: old.id == 0 ? "Add Subject" : "Save", isReady: { !x.name.isBlank }, go: {
            var x = x
            (x.name, x.short) = (x.name.tidy, x.short.tidy)
            try model.edit { try $0.change(old.id == 0 ? "New Subject" : "Change Subject") { d in if x.id == 0 { x.id = d.number(); x.rank = (d.subjects.map(\.rank).max() ?? 0) + 1 }; d.subjects.put(x) } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) { Labelled("Name") { TextLine("Name", $x.name) }; Labelled("Short, for the timetable") { TextLine("Short, for the timetable", $x.short) } }
    }
}
struct RoomForm: View {
    let model: DeskModel, old: Room
    @State private var x: Room
    init(model: DeskModel, old: Room) { (self.model, self.old) = (model, old); _x = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New room" : old.name, button: old.id == 0 ? "Add Room" : "Save", isReady: { !x.name.isBlank }, go: {
            var x = x
            x.name = x.name.tidy
            try model.edit { try $0.change(old.id == 0 ? "New Room" : "Change Room") { d in if x.id == 0 { x.id = d.number() }; d.rooms.put(x) } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) { Labelled("Name") { TextLine("Name", $x.name) } }
    }
}
struct ReasonForm: View {
    let model: DeskModel, old: Reason
    @State private var x: Reason
    init(model: DeskModel, old: Reason) { (self.model, self.old) = (model, old); _x = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New reason for being absent" : old.name, button: old.id == 0 ? "Add Reason" : "Save", isReady: { !x.name.isBlank }, go: {
            var x = x
            x.name = x.name.tidy
            try model.edit { try $0.change(old.id == 0 ? "New Reason" : "Change Reason") { d in if x.id == 0 { x.id = d.number() }; d.reasons.put(x) } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) { Labelled("Name") { TextLine("Name", $x.name) }; Switch("Counts as excused", $x.isExcused); if old.id != 0 { Note("This also changes how days in open terms are counted. Closed terms stay.") } }
    }
}
struct TeacherForm: View {
    let model: DeskModel, old: Teacher
    @State private var x: Teacher
    @State private var off: [Line]
    private struct Line: Identifiable { let id = UUID(); var day: Int, from: Int?, to: Int? }
    init(model: DeskModel, old: Teacher) { (self.model, self.old) = (model, old); _x = State(initialValue: old); _off = State(initialValue: old.off.map { Line(day: $0.day, from: $0.from, to: $0.to) }) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New teacher" : old.name, button: old.id == 0 ? "Add Teacher" : "Save", isReady: { !x.name.isBlank && off.allSatisfy { $0.from != nil && $0.to != nil } }, go: {
            var x = x
            (x.name, x.short) = (x.name.tidy, x.short.tidy)
            x.off = off.map { Off(day: $0.day, from: $0.from ?? 0, to: $0.to ?? 0) }
            try model.edit { try $0.change(old.id == 0 ? "New Teacher" : "Change Teacher") { d in if x.id == 0 { x.id = d.number() }; d.teachers.put(x) } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) {
            Labelled("Name") { TextLine("Name", $x.name) }; Labelled("Short, for the timetable") { TextLine("Short, for the timetable", $x.short) }
            Text("Cannot teach").font(.system(size: 13, weight: .semibold))
            ForEach($off) { $l in
                HStack(spacing: 8) {
                    Choice("Day", (1...7).map { ($0, Day.weekdays[$0 - 1]) }, l.day) { l.day = $0 }.fixedSize()
                    ValueLine.time("From", $l.from); Text("to"); ValueLine.time("To", $l.to)
                    Spacer()
                    IconButton("Remove this time", "trash") { off.removeAll { $0.id == l.id } }
                }
            }
            Button("Add a Time") { off.append(Line(day: 1, from: 480, to: 960)) }.buttonStyle(PaperButton())
        }
    }
}
struct CountingForm: View {
    let model: DeskModel, old: Counting
    @State private var name: String
    @State private var parts: [Line]
    @State private var missingIsZero: Bool
    private struct Line: Identifiable { let id = UUID(); var part: Part, weight: Int? }
    init(model: DeskModel, old: Counting) {
        (self.model, self.old) = (model, old)
        _name = State(initialValue: old.name); _missingIsZero = State(initialValue: old.missingIsZero)
        _parts = State(initialValue: old.parts.map { Line(part: $0, weight: $0.weight) })
    }
    var body: some View {
        let used = model.document.courses.count { $0.counting == old.id && old.id != 0 }
        Form(model: model, title: old.id == 0 ? "New way of counting" : old.name, button: old.id == 0 ? "Add" : "Save", width: 600, isReady: { !name.isBlank && !parts.isEmpty && parts.allSatisfy { $0.weight != nil && !$0.part.name.isBlank } }, go: {
            var x = Counting(id: old.id, name: name.tidy, parts: parts.map { var p = $0.part; (p.name, p.weight) = (p.name.tidy, $0.weight ?? 0); return p }, missingIsZero: missingIsZero)
            try model.edit { try $0.change(old.id == 0 ? "New Counting" : "Change Counting") { d in
                if x.id == 0 { x.id = d.number() }
                for n in x.parts.indices where x.parts[n].id == 0 { x.parts[n].id = d.number() }
                d.countings.put(x)
            } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) {
            Labelled("Name") { TextLine("Name", $name) }
            ForEach($parts) { $l in
                let n = parts.firstIndex { $0.id == l.id } ?? 0
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        TextLine("Name of part \(n + 1)", $l.part.name, example: "Such as Tests")
                        ValueLine.hundredths("Weight of part \(n + 1)", $l.weight, comma: model.comma, range: Limits.someWeight, unit: "weight", width: 76)
                        LineButtons(name: "part \(n + 1)", n: n, count: parts.count, move: { parts.swap(n, by: $0) }, delete: { parts.removeAll { $0.id == l.id } })
                    }
                    Choice("How the works of part \(n + 1) count", [(false, "Each work in percent, then the average"), (true, "All points together")], l.part.byPoints) { l.part.byPoints = $0 }.fixedSize()
                }
            }
            if parts.count < Limits.parts { Button("Add a Part") { parts.append(Line(part: Part(name: "", weight: 0), weight: nil)) }.buttonStyle(PaperButton()) }
            Switch("A missing work counts as 0", $missingIsZero)
            Note("Otherwise it is left out, like an excused one. Works that are not entered yet never count.")
            if used > 0 { Hint(text: "\(Numbers.count(used, "subject")) of a class \(used == 1 ? "uses" : "use") this. Results in open terms change at once; closed terms keep theirs.", isBad: false) }
        }
    }
}
struct ScaleForm: View {
    let model: DeskModel, old: Scale
    @State private var name: String
    @State private var places: Int
    @State private var steps: [Line]
    private struct Line: Identifiable { let id = UUID(); var from: Int?, grade: String, remark: String }
    init(model: DeskModel, old: Scale) { (self.model, self.old) = (model, old); _name = State(initialValue: old.name); _places = State(initialValue: old.places); _steps = State(initialValue: old.steps.map { Line(from: $0.from, grade: $0.grade, remark: $0.remark) }) }
    var body: some View {
        let used = model.document.classes.count { $0.scale == old.id && old.id != 0 }
        Form(model: model, title: old.id == 0 ? "New scale of grades" : old.name, button: old.id == 0 ? "Add Scale" : "Save", width: 560, height: 420, isReady: { !name.isBlank && steps.allSatisfy { $0.from != nil && !$0.grade.isBlank } }, go: {
            // The highest first, in whatever order they were written
            var x = Scale(id: old.id, name: name.tidy, places: places, steps: steps.map { Step($0.from ?? 0, $0.grade.tidy, $0.remark.tidy) }.sorted { $0.from > $1.from })
            try model.edit { try $0.change(old.id == 0 ? "New Scale" : "Change Scale") { d in if x.id == 0 { x.id = d.number() }; d.scales.put(x) } }
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) {
            Labelled("Name") { TextLine("Name", $name) }
            Labelled("Results are rounded to") { Choice("Results are rounded to", [(0, "whole percent"), (1, "1 decimal"), (2, "2 decimals")], places) { places = $0 }.fixedSize() }
            Note("Rounded once at the end; exactly in the middle goes up. The grade comes from the rounded number." + (steps.isEmpty ? " Without grades only the percent is shown." : ""))
            ForEach($steps) { $l in
                let n = steps.firstIndex { $0.id == l.id } ?? 0
                HStack(spacing: 8) {
                    Text("from").font(.system(size: 13))
                    ValueLine.hundredths("Lowest percent of grade \(n + 1)", $l.from, comma: model.comma, range: 0...10_000, unit: "%", width: 70)
                    TextLine("Grade \(n + 1)", $l.grade, example: "Grade", most: 20).frame(width: 90)
                    TextLine("What grade \(n + 1) means", $l.remark, example: "What it means")
                    IconButton("Remove grade \(n + 1)", "trash") { steps.removeAll { $0.id == l.id } }
                }
            }
            if steps.count < Limits.steps { Button("Add a Grade") { steps.append(Line(from: steps.isEmpty ? 0 : nil, grade: "", remark: "")) }.buttonStyle(PaperButton()) }
            if used > 0 { Hint(text: "\(Numbers.count(used, "class", "classes")) \(used == 1 ? "uses" : "use") this. Grades in open terms change at once; closed terms keep theirs.", isBad: false) }
        }
    }
}
struct CardForm: View {
    let model: DeskModel, old: Card
    @State private var c: Card
    @State private var count = -1
    init(model: DeskModel, old: Card) { (self.model, self.old) = (model, old); _c = State(initialValue: old) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New report card" : "Change “\(old.name)”", button: old.id == 0 ? "Add Card" : "Save", width: 640, height: 480, loss: { c == old || old.id == 0 ? nil : "The changes of the card are not saved" }, isReady: { !c.name.isBlank && !c.blocks.isEmpty }, go: {
            var x = c
            x.name = x.name.tidy
            try model.edit { try $0.change(old.id == 0 ? "New Card" : "Change Card") { d in
                if x.id == 0 { x.id = d.number() }
                for n in x.blocks.indices where x.blocks[n].id <= 0 { x.blocks[n].id = d.number() }
                d.cards.put(x)
            } }
            model.cardID = x.id
            return old.id == 0 ? "\(x.name) added" : "Saved"
        }) {
            Labelled("Name") { TextLine("Name", $c.name) }
            Note("The blocks stand on the card from top to bottom. Corrections of a closed term are always added at the end.")
            ForEach($c.blocks) { $b in
                let n = c.blocks.firstIndex { $0.id == b.id } ?? 0
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(verbatim: "\(n + 1). \(b.kind.title)").font(.system(size: 13.5, weight: .semibold)); Spacer(); LineButtons(name: "block \(n + 1)", n: n, count: c.blocks.count, move: { c.blocks.swap(n, by: $0) }, delete: { let id = b.id; c.blocks.removeAll { $0.id == id } }) }
                    switch b.kind {
                    case .title: TextLine("Text of the title", $b.text)
                    case .text: TextLine("Own text", $b.text, most: Limits.note, lines: 2...6)
                    case .remark: HStack { Choice("Which remark", Remark.slots.enumerated().map { ($0, $1) }, b.slot) { b.slot = $0 }.fixedSize(); TextLine("Heading of block \(n + 1)", $b.text, example: "Heading") }
                    case .signatures: TextLine("Who signs, one in each line", $b.text, most: Limits.note, lines: 2...5)
                    case .marks: Flow(gap: 14) { ForEach(Block.Extra.allCases, id: \.self) { e in Switch(e.title, Binding { b.extras.contains(e) } set: { v in b.extras = Block.Extra.allCases.filter { $0 == e ? v : b.extras.contains($0) } }) } }
                    default: EmptyView()
                    }
                }
                .padding(10).background(Tone.ink.opacity(0.04), in: .rect(cornerRadius: 9))
            }
            Menu("Add a Block") { ForEach(Block.Kind.allCases, id: \.self) { k in Button(k.title) { c.blocks.append(Block(id: count, k, text: k == .signatures ? "Class teacher" : k == .title ? "Report card" : "", extras: k == .marks ? [.parts, .grade] : [])); count -= 1 } } }.fixedSize()
        }
    }
}
/// Many pupils of a class into another one, such as into the next year.
struct PromoteForm: View {
    let model: DeskModel, k: Klass
    @State private var to: ID = 0
    @State private var day: Day
    @State private var not: Set<ID> = []
    init(model: DeskModel, k: Klass) {
        (self.model, self.k) = (model, k)
        let y = model.document.years[id: k.year], next = y.flatMap { y in model.document.years.filter { $0.from > y.from }.min { $0.from < $1.from } }
        _day = State(initialValue: next?.from ?? y.map { min(max(model.today, $0.from), $0.to) } ?? model.today)
    }
    /// Who is in the class on the day before, or at its end.
    private var all: [Pupil] { let y = model.document.years[id: k.year]; return model.document.pupils(of: k.id, on: min(day.adding(days: -1), y?.to ?? day)) }
    var body: some View {
        let d = model.document, all = all, some = all.filter { !not.contains($0.id) }
        let classes = d.years.sorted { $0.from > $1.from }.flatMap { y in d.classes(of: y.id).filter { $0.id != k.id }.map { ($0.id, "\($0.name), \(y.name)") } }
        Form(model: model, title: "Move pupils of \(k.name)", button: some.count == 1 ? "Move 1 Pupil" : "Move \(some.count) Pupils", isReady: { to != 0 && !some.isEmpty }, go: {
            guard self.all.map(\.id) == all.map(\.id) else { throw Refusal("With the new day the list is another one. Look at it, then press the button again.") }
            try model.edit { try $0.change("Move Pupils") { d in for p in some { try d.move(p.id, to: to, from: day) } } }
            return "\(Numbers.count(some.count, "pupil")) moved"
        }) {
            HStack(spacing: 14) { Labelled("To") { Choice("To", [(0, "Choose")] + classes, to) { to = $0; if let y = d.classes[id: $0].flatMap({ d.years[id: $0.year] }), day < y.from || day > y.to { day = y.from } }.fixedSize() }; Labelled("First day there") { DayLine("First day there", $day) }; Spacer() }
            Note("Whoever stays behind: take the tick away.")
            ScrollView { VStack(alignment: .leading, spacing: 5) { ForEach(all) { p in Switch(d.name(p), Binding { !not.contains(p.id) } set: { if $0 { not.remove(p.id) } else { not.insert(p.id) } }) } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 280)
        }
    }
}
