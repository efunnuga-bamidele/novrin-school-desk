import Foundation

/// What stands on a report card, before it is drawn.
public struct CardPage: Equatable, Sendable {
    public enum Element: Equatable, Sendable {
        case head(name: String, address: String, contact: String, logo: Data?)
        case title(String, String)
        /// Names with a text behind each.
        case facts([[String]])
        /// The first row is the heading. Columns after the first one are centred, except those in `left`.
        case table([[String]], left: [Int])
        /// Text with a heading over it, in a box when it is a remark.
        case text(heading: String, String, isBoxed: Bool)
        case small([String])
        case signatures([String])
        case space
    }
    public var pupil: ID, name: String, elements: [Element]
}

public enum CardMaker {
    /// `today` is the day of printing. `zone` is for the days on which something was closed or corrected.
    public static func page(_ b: Book, _ pupil: ID, _ card: Card, today: Day, zone: TimeZone) -> CardPage? {
        guard let p = b.frame.pupils[id: pupil], let k = b.home(pupil).flatMap({ b.frame.classes[id: $0] }) else { return nil }
        let d = b.document, f = b.frame, comma = d.settings.comma, s = f.scales[id: k.scale], all = b.results(pupil), name = p.name(lastFirst: f.lastFirst)
        func day(_ at: Int) -> String { Day(Date(timeIntervalSince1970: Double(at)), in: zone).long }
        func subject(_ r: Result) -> String { (f.subjects[id: r.subject]?.name ?? "?") + (r.klass == k.id ? "" : " (\(f.classes[id: r.klass]?.name ?? "?"))") }
        var out: [CardPage.Element] = [], notes: [String] = []
        // The same gap in many subjects is said once
        var gaps: [(sign: String, what: String, who: [String])] = []
        func gap(_ sign: String, _ what: String, _ who: String) { if let n = gaps.firstIndex(where: { $0.sign == sign && $0.what == what }) { if !gaps[n].who.contains(who) { gaps[n].who.append(who) } } else { gaps.append((sign, what, [who])) } }
        for x in card.blocks {
            switch x.kind {
            case .head: out.append(.head(name: d.school.name, address: d.school.address, contact: d.school.contact, logo: d.school.logo))
            case .title: out.append(.title(x.text, "\(b.term.name), \(b.year.name)"))
            case .pupil:
                var rows = [["Name", name], ["Class", k.name]]
                if !p.number.isEmpty { rows.append(["Number", p.number]) }
                if let n = p.born { rows.append(["Born", n.long]) }
                if let t = f.teachers[id: k.teacher] { rows.append(["Class teacher", t.name]) }
                out.append(.facts(rows))
            case .marks:
                guard !all.isEmpty else { out.append(.text(heading: "", "No subjects.", isBoxed: false)); continue }
                let has = Set(x.extras)
                // One column for each part, by its name; courses can be counted in different ways
                var parts: [(key: String, name: String, weights: Set<Int>)] = []
                if has.contains(.parts) { for r in all { for q in r.parts { let key = Words.fold(q.part.name); if let n = parts.firstIndex(where: { $0.key == key }) { parts[n].weights.insert(q.part.weight) } else { parts.append((key, q.part.name, [q.part.weight])) } } } }
                var head = ["Subject"], left: [Int] = [0]
                for q in parts { head.append(q.name + (q.weights.count == 1 ? " (\(Numbers.text(q.weights.first!, comma: comma)))" : "")) }
                head.append("Result")
                if has.contains(.grade) { head.append("Grade") }
                if has.contains(.words) { left.append(head.count); head.append("Meaning") }
                if has.contains(.classAverage) { head.append("Class average") }
                if has.contains(.year) { head.append("Year so far") }
                if has.contains(.teacher) { left.append(head.count); head.append("Teacher") }
                var rows = [head]
                for r in all {
                    var row = [subject(r)]
                    for q in parts {
                        guard let l = r.parts.first(where: { Words.fold($0.part.name) == q.key }) else { row.append(""); continue }
                        row.append(r.trouble != nil ? "?" : Say.part(l, places: 1, comma: comma) + (q.weights.count == 1 || l.value == nil ? "" : " of " + Numbers.text(l.part.weight, comma: comma)))
                    }
                    row.append(r.rounded.map { Say.percent($0, s, comma: comma) + (r.isFull ? "" : Say.star) } ?? (r.trouble == nil ? "–" : "?"))
                    if has.contains(.grade) { row.append(r.step?.grade ?? "") }
                    if has.contains(.words) { row.append(r.step?.remark ?? "") }
                    if has.contains(.classAverage) { let a = b.classAverage(k.id, subject: r.subject); row.append(a.rounded.map { Say.percent($0, s, comma: comma) + (a.isFull ? "" : Say.star) } ?? "–"); if a.rounded != nil, !a.isFull { gap(Say.star, a.gaps[0], "Class average") } }
                    if has.contains(.year) {
                        let y = b.yearSoFar(pupil, subject: r.subject)
                        row.append(y.rounded.map { Say.percent($0, s, comma: comma) + (y.isFull ? "" : Say.star) + (y.step.map { " " + $0.grade } ?? "") } ?? "–")
                        if !y.isFull { gap(y.exact == nil ? "–" : Say.star, y.gaps.joined(separator: "; "), "Year so far, " + subject(r)) }
                    }
                    if has.contains(.teacher) { row.append(f.courses[id: r.course].flatMap { f.teachers[id: $0.teacher] }?.name ?? "") }
                    rows.append(row)
                    if let t = r.trouble { notes.append("? \(subject(r)): \(t)") } else if !r.gaps.isEmpty { gap(r.exact == nil ? "–" : Say.star, r.gaps.joined(separator: "; "), subject(r)) }
                }
                out.append(.table(rows, left: left))
                if has.contains(.parts), parts.count > 1 { notes.append("The numbers of the parts are rounded for printing. The result is counted from the exact marks.") }
            case .overall:
                let m = b.overall(pupil)
                var rows = [["Overall average", m.rounded.map { Say.percent($0, s, comma: comma) + (m.isFull ? "" : Say.star) } ?? "–"]]
                if let g = m.step { rows.append(["Grade", g.grade + (g.remark.isEmpty ? "" : ", " + g.remark)]) }
                if f.positions { let q = b.position(pupil); rows.append(["Position in class", q.place.map { "\(Numbers.ordinal($0)) of \(q.of)" } ?? "none, because the results are not complete"]) }
                out.append(.facts(rows))
                if m.exact != nil { notes.append("The overall average is counted from the exact results of the subjects, not from the rounded ones above, and rounded once.") }
                if !m.isFull {
                    let half = " is incomplete", part = m.gaps.filter { $0.hasSuffix(half) }.map { String($0.dropLast(half.count)) }, rest = m.gaps.filter { !$0.hasSuffix(half) }
                    gap(m.exact == nil ? "–" : Say.star, ((part.isEmpty ? [] : ["incomplete in " + part.joined(separator: ", ")]) + rest).joined(separator: "; "), "Overall average")
                }
            case .attendance:
                let a = b.attendance(pupil)
                var rows: [[String]] = []
                for (n, one, t) in [("Days", "day", a.days), ("Lessons", "lesson", a.lessons)] where t.taken > 0 {
                    rows.append([n, "present at \(t.present) of \(Numbers.count(t.taken, one))" + (t.late > 0 ? " (\(t.late) late)" : "") + ", absent \(t.absent)" + (t.absent > 0 ? " (\(t.excused) excused, \(t.open) not)" : "")])
                }
                out.append(.facts(rows.isEmpty ? [["Attendance", "no register was taken"]] : rows))
            case .remark: out.append(.text(heading: x.text, d.remark(x.slot, pupil: pupil, term: b.term.id), isBoxed: true))
            case .text: out.append(.text(heading: "", x.text, isBoxed: false))
            case .signatures: out.append(.signatures(x.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))
            case .key:
                if let s, !s.steps.isEmpty { out.append(.small(["Grades: " + s.steps.map { "\($0.grade) from \(Numbers.text($0.from, comma: comma))" + ($0.remark.isEmpty ? "" : " (\($0.remark))") }.joined(separator: ", ") + ". The grade is taken from the rounded result."])) }
            case .space: out.append(.space)
            }
        }
        // What is always said, whatever the blocks are
        notes = gaps.map { "\($0.sign) \($0.who.joined(separator: ", ")): \($0.what)." } + notes
        let own = b.term.log.filter { $0.pupil == pupil }
        let has = Set(card.blocks.map(\.kind)), extras = Set(card.blocks.filter { $0.kind == .marks }.flatMap(\.extras))
        // Nothing about numbers that this card does not show
        func isShown(_ l: Correction.Line) -> Bool {
            switch l.kind {
            case .term, .more: true
            case .mark, .result: has.contains(.marks)
            case .part: extras.contains(.parts)
            case .year: extras.contains(.year)
            case .classAverage: extras.contains(.classAverage)
            case .overall, .position: has.contains(.overall)
            case .register, .attendance: has.contains(.attendance)
            case .remark: card.blocks.contains { $0.kind == .remark && Remark.slots.indices.contains($0.slot) && l.text.contains("(\(Remark.slots[$0.slot]))") }
            }
        }
        for c in own {
            var lines = c.lines.filter(isShown).map(\.text)
            if c.lines.last?.kind == .more, lines.count == 1 { lines = [] }
            if !lines.isEmpty { notes.append("Corrected on \(day(c.at)): \(lines.joined(separator: "; ")). Reason: \(c.reason)") }
        }
        if let c = b.term.closing { notes.append("\(b.term.name) was closed on \(day(c.at)). Printed on \(today.long).") } else if let o = b.term.before { notes.append("Printed on \(today.long). \(b.term.name) was opened again on \(day(o.at)) and is not closed: this can still change.") } else { notes.append("Printed on \(today.long), before \(b.term.name) was closed: this can still change.") }
        out.append(.small(notes))
        return CardPage(pupil: pupil, name: name, elements: out)
    }
}
