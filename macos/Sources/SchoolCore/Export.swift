import Foundation

/// Tables for other programs.
public enum Export {
    private static let signs = Set("=+-@\t\r\n＝＋－＠".unicodeScalars)
    /// Would a table program take it for a formula? Marks in front that this app put there do not count.
    private static func isRisky(_ s: Substring) -> Bool {
        // Almost every cell: a plain letter or a digit in front
        if let b = s.utf8.first, (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) { return false }
        guard let c = s.drop(while: { $0 == "'" }).unicodeScalars.first(where: { !$0.properties.isWhitespace || signs.contains($0) }) else { return false }
        return signs.contains(c)
    }
    public static func safe(_ s: String) -> String { isRisky(s[...]) ? "'" + s : s }
    /// The other way, so that a text comes back as it was.
    static func unsafed(_ s: String) -> String { s.first == "'" && isRisky(s.dropFirst()) ? String(s.dropFirst()) : s }
    private static func cell(_ s: String) -> String { s.utf8.contains { $0 == 34 || $0 == 44 || $0 == 59 || $0 == 124 || $0 == 10 || $0 == 13 || $0 == 9 } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
    public static func file(_ rows: [[String]], comma: Bool) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data((rows.map { $0.map { cell(safe($0)) }.joined(separator: comma ? ";" : ",") }.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// Everything, a file for each kind of thing. `term` is for the results.
    public static func all(_ d: Document, term: ID?, today: Day) -> [(name: String, data: Data)] {
        let comma = d.settings.comma
        func n(_ x: Int) -> String { Numbers.text(x, comma: comma) }
        var pupils = [["Number", "First name", "Last name", "Birthday", "Class", "Guardian", "Relation", "Telephone", "Email", "Second guardian", "Second relation", "Second telephone", "Second email", "Note"]]
        var stays = [["Pupil", "Pupil name", "Class", "Year", "From", "To"]]
        var classOf: [ID: String] = [:], names: [ID: String] = [:], years: [ID: String] = [:]
        d.years.forEach { years[$0.id] = $0.name }
        var yearOf: [ID: String] = [:]
        d.classes.forEach { classOf[$0.id] = $0.name; yearOf[$0.id] = years[$0.year] }
        for p in Names.sorted(Array(d.pupils)) {
            names[p.id] = d.name(p)
            for s in p.stays { stays.append([p.number.isEmpty ? "#\(p.id)" : p.number, d.name(p), classOf[s.klass] ?? "", yearOf[s.klass] ?? "", s.from.text, s.to?.text ?? ""]) }
            if p.isErased { continue }
            let a = p.guardians.first ?? Guardian(), b = p.guardians.dropFirst().first ?? Guardian()
            pupils.append([p.number, p.first, p.last, p.born?.text ?? "", p.klass(on: today).flatMap { classOf[$0] } ?? "", a.name, a.relation, a.phone, a.email, b.name, b.relation, b.phone, b.email, p.note])
        }
        func key(_ id: ID) -> String { d.pupils[id: id].map { $0.number.isEmpty ? "#\(id)" : $0.number } ?? "" }
        var marks = [["Year", "Term", "Class", "Subject", "Part", "Work", "Day", "Highest points", "Weight", "Pupil", "Pupil name", "Mark", "What"]], homework = [["Year", "Class", "Subject", "Homework", "Set", "Due", "Pupil", "Pupil name", "Handed in"]]
        let terms = Dictionary(d.years.flatMap(\.terms).map { ($0.id, $0) }) { a, _ in a }
        d.courses.forEach { c in
            let own = Dictionary((d.countings.flatMap(\.parts) + terms.values.flatMap { $0.closing?.frame.countings.flatMap(\.parts) ?? [] }).map { ($0.id, $0.name) }) { a, _ in a }
            let s = d.subjects[id: c.subject]?.name ?? "", k = classOf[c.klass] ?? "", y = yearOf[c.klass] ?? ""
            for w in c.works { for m in w.marks.all {
                let what = switch m.value { case .points: ""; case .missing: "missing"; case .excused: "excused" }
                marks.append([y, terms[w.term]?.name ?? "", k, s, own[w.part] ?? "", w.title, w.day.text, n(w.highest), n(w.weight), key(ID(m.pupil)), names[ID(m.pupil)] ?? "", what.isEmpty ? Say.mark(m.value, comma: comma) : "", what])
            } }
            for h in c.homework { for x in h.done.all { homework.append([y, k, s, h.title, h.set.text, h.due.text, key(ID(x.pupil)), names[ID(x.pupil)] ?? "", ["i": "yes", "l": "late", "n": "no", "e": "excused"][x.value.rawValue] ?? ""]) } }
        }
        var registers = [["Year", "Class", "Day", "Lesson", "Subject", "Pupil", "Pupil name", "State", "Reason", "Excused"]]
        let periods = Dictionary(d.plans.flatMap(\.periods).map { ($0.id, $0.name) }) { a, _ in a }
        d.classes.forEach { k in for r in k.registers { for e in r.entries.all {
            let reason = d.reasons[id: e.value.reason]
            registers.append([yearOf[k.id] ?? "", k.name, r.day.text, periods[r.period] ?? "", d.courses[id: r.course].flatMap { d.subjects[id: $0.subject] }?.name ?? "", key(ID(e.pupil)), names[ID(e.pupil)] ?? "", ["present", "late", "absent"][Int(e.value.state.rawValue)], reason?.name ?? "", e.value.state == .absent ? (reason?.isExcused == true ? "yes" : "no") : ""])
        } } }
        var lessons = [["Year", "Timetable", "Day", "Lesson", "From", "To", "Weeks", "Class", "Subject", "Teacher", "Room"]]
        d.plans.forEach { p in for l in p.lessons {
            guard let s = p.span(l), let c = d.courses[id: l.course] else { continue }
            lessons.append([years[p.year] ?? "", p.name, Day.weekdays[l.day - 1], p.periods[s.lowerBound].name, Numbers.time(p.periods[s.lowerBound].from), Numbers.time(p.periods[s.upperBound - 1].to), p.weeksText(l.weeks), classOf[c.klass] ?? "", d.subjects[id: c.subject]?.name ?? "", d.teachers[id: l.teacher]?.name ?? "", d.rooms[id: l.room]?.name ?? ""])
        } }
        var out = [("Pupils", pupils), ("Classes of pupils", stays), ("Marks", marks), ("Homework", homework), ("Attendance", registers), ("Timetables", lessons)]
        if let term, let b = Book(d, term: term) { out.append(("Results " + b.term.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-"), results(b))) }
        return out.map { ($0.0 + ".csv", file($0.1, comma: comma)) }
    }
    public static func results(_ b: Book) -> [[String]] {
        let comma = b.document.settings.comma
        var out = [["Term", "Class", "Pupil", "Pupil name", "Subject", "Result", "Grade", "Complete", "What is left out"]]
        for k in b.frame.classes.sorted(by: { Names.isBefore($0.name, $1.name) }) {
            for p in b.roll(k.id) {
                func row(_ s: String, _ r: Int?, _ g: Step?, _ full: Bool, _ gaps: [String]) { out.append([b.term.name, k.name, p.number.isEmpty ? "#\(p.id)" : p.number, p.name(lastFirst: b.frame.lastFirst), s, r.map { Say.percent($0, comma: comma) } ?? "", g?.grade ?? "", full ? "yes" : "no", gaps.joined(separator: "; ")]) }
                for r in b.results(p.id) { row(b.frame.subjects[id: r.subject]?.name ?? "", r.rounded, r.step, r.isFull, r.gaps + [r.trouble].compactMap(\.self)) }
                let m = b.overall(p.id)
                row("Overall", m.rounded, m.step, m.isFull, m.gaps)
            }
        }
        return out
    }
}
