import Foundation

/// One work on the way to an average.
public struct WorkLine: Equatable, Sendable {
    public enum Use: Equatable, Sendable { case counted, missingAsZero, missingLeftOut, excused, notEntered, noWeight }
    public var work: ID, course: ID, klass: ID, title: String, day: Day, highest: Int, weight: Int, mark: Mark?, use: Use
    /// Points that go into the sum; nil when the work is left out.
    var points: Int? { switch use { case .counted: if case .points(let n)? = mark { n } else { nil }; case .missingAsZero: 0; default: nil } }
}
public struct PartLine: Equatable, Sendable {
    public var part: Part, works: [WorkLine]
    /// From 0 to 1.
    public var value: Exact?
}
/// What a pupil has in a subject, with everything it was made of.
public struct Result: Equatable, Sendable {
    public var subject: ID, course: ID
    /// The class the course belongs to; not the home class when only the old class had this subject.
    public var klass: ID, weight: Int, parts: [PartLine]
    /// In percent.
    public var exact: Exact?, rounded: Int?, step: Step?
    /// What is left out, though it belongs in.
    public var gaps: [String] = []
    /// Why there can be no average.
    public var trouble: String?
    public var isFull: Bool { exact != nil && gaps.isEmpty && trouble == nil }
    /// Σ part weight over the parts with a value, and over all.
    public var weights: (used: Int, all: Int) { (parts.reduce(0) { $0 + ($1.value == nil ? 0 : $1.part.weight) }, parts.reduce(0) { $0 + $1.part.weight }) }
}
/// Several averages made into one.
public struct Mean: Equatable, Sendable {
    public var exact: Exact?, rounded: Int?, step: Step?, gaps: [String] = []
    public var isFull: Bool { exact != nil && gaps.isEmpty }
}
public struct Totals: Equatable, Sendable {
    public var taken = 0, late = 0, excused = 0, open = 0
    public var absent: Int { excused + open }
    public var present: Int { taken - absent }
}
public struct Attendance: Equatable, Sendable { public var days = Totals(), lessons = Totals(); public init() {} }

/// All results of one term. The rules are in docs/design.md, section 3. For one thread.
public final class Book {
    public let document: Document, year: Year, term: Term, frame: Frame
    private let works: [ID: [Work]]
    private let coursesOf: [ID: [Course]]
    private let homes: [ID: ID]
    /// Courses outside the home class in which a pupil has an entry.
    private let away: [ID: [ID]]
    private var found: [ID: [Result]] = [:]
    private var rolls: [ID: [Pupil]]?
    private var before: [Book]?
    private var averages: [[ID]: Mean] = [:]
    private var places: [ID: (positions: [ID: Int], of: Int)] = [:]

    /// Nil when there is no such term.
    public init?(_ d: Document, term id: ID) {
        guard let y = d.years.first(where: { $0.terms.contains { $0.id == id } }), let t = y.terms.first(where: { $0.id == id }) else { return nil }
        (document, year, term) = (d, y, t)
        let f = t.closing?.frame ?? Frame(d, year: y.id)
        frame = f
        var h: [ID: ID] = [:], w: [ID: [Work]] = [:], c: [ID: [Course]] = [:], a: [ID: [ID]] = [:]
        f.pupils.forEach { p in if let s = p.stays.last(where: { $0.touches(t.from, t.to) }) { h[p.id] = s.klass } }
        f.courses.forEach { x in
            c[x.klass, default: []].append(x)
            let all = (d.courses[id: x.id]?.works ?? []).filter { $0.term == id }
            guard !all.isEmpty else { return }
            w[x.id] = all
            for one in all { for m in one.marks.all where h[ID(m.pupil)] != x.klass { if a[ID(m.pupil)]?.contains(x.id) != true { a[ID(m.pupil), default: []].append(x.id) } } }
        }
        (homes, works, coursesOf, away) = (h, w, c, a)
    }

    public func home(_ pupil: ID) -> ID? { homes[pupil] }
    /// The pupils whose home class this is, by name.
    public func roll(_ klass: ID) -> [Pupil] {
        if rolls == nil {
            var r: [ID: [Pupil]] = [:]
            frame.pupils.forEach { if let h = homes[$0.id] { r[h, default: []].append($0) } }
            rolls = r.mapValues { Names.sorted($0) }
        }
        return rolls?[klass] ?? []
    }
    private func scale(_ pupil: ID, _ course: Course) -> Scale? { frame.classes[id: homes[pupil] ?? course.klass].flatMap { frame.scales[id: $0.scale] } }

    // MARK: Subjects

    /// All subjects of a pupil, in the order of the report card.
    public func results(_ pupil: ID) -> [Result] {
        if let r = found[pupil] { return r }
        guard let p = frame.pupils[id: pupil] else { return [] }
        let home = homes[pupil], here = home.flatMap { coursesOf[$0] } ?? []
        var bySubject: [ID: Course] = [:], order: [ID] = []
        for c in here {
            // An entry counts also when the pupil is written down as not taking the course
            guard !c.without.contains(pupil) || (works[c.id] ?? []).contains(where: { $0.marks[pupil] != nil }) else { continue }
            bySubject[c.subject] = c
            order.append(c.subject)
        }
        // The latest class first
        let stays = p.stays.reversed().map(\.klass)
        for c in (away[pupil] ?? []).compactMap({ frame.courses[id: $0] }).sorted(by: { (stays.firstIndex(of: $0.klass) ?? 99, $0.id) < (stays.firstIndex(of: $1.klass) ?? 99, $1.id) }) where bySubject[c.subject] == nil {
            bySubject[c.subject] = c
            order.append(c.subject)
        }
        let all = order.compactMap { s in bySubject[s].map { result(p, $0) } }.sorted { rank($0.subject) < rank($1.subject) }
        found[pupil] = all
        return all
    }
    public func result(_ pupil: ID, subject: ID) -> Result? { results(pupil).first { $0.subject == subject } }
    private func rank(_ s: ID) -> (Int, ID) { (frame.subjects[id: s]?.rank ?? 0, s) }

    private func result(_ p: Pupil, _ course: Course) -> Result {
        var r = Result(subject: course.subject, course: course.id, klass: course.klass, weight: course.weight, parts: [])
        guard let counting = frame.countings[id: course.counting] else { r.trouble = "The counting of this course is not there."; return r }
        r.parts = counting.parts.map { PartLine(part: $0, works: []) }
        // The course itself, those of the other classes the pupil was in, and any other with an entry
        var from = [course.id]
        for k in p.stays.map(\.klass) + (away[p.id] ?? []).compactMap({ frame.courses[id: $0]?.klass }) {
            for c in coursesOf[k] ?? [] where c.subject == course.subject && !from.contains(c.id) { from.append(c.id) }
        }
        var lost: [String] = []
        for id in from {
            guard let c = frame.courses[id: id], let all = works[id] else { continue }
            let own = id == course.id ? counting : frame.countings[id: c.counting], place = c.klass == course.klass ? "" : " (\(frame.classes[id: c.klass]?.name ?? "another class"))"
            for w in all {
                let mark = w.marks[p.id]
                if mark == nil { guard !c.without.contains(p.id), p.stays.contains(where: { $0.klass == c.klass && $0.covers(w.day) }) else { continue } }
                let name = own?.parts.first { $0.id == w.part }.map { Words.fold($0.name) }
                guard let n = counting.parts.firstIndex(where: { $0.id == w.part }) ?? name.flatMap({ n in counting.parts.firstIndex { Words.fold($0.name) == n } }) else {
                    // An excused mark counts nowhere, so it needs no part
                    if mark != .excused, w.weight > 0 { lost.append(w.title + place) }
                    continue
                }
                var use: WorkLine.Use = switch mark { case .points: .counted; case .missing: counting.missingIsZero ? .missingAsZero : .missingLeftOut; case .excused: .excused; case nil: .notEntered }
                if w.weight == 0 { use = .noWeight }
                if use == .notEntered { r.gaps.append("\(w.title)\(place) is not entered yet") }
                r.parts[n].works.append(WorkLine(work: w.id, course: id, klass: c.klass, title: w.title + place, day: w.day, highest: w.highest, weight: w.weight, mark: mark, use: use))
            }
        }
        guard lost.isEmpty else { r.trouble = "No average: the counting “\(counting.name)” has no part for \(lost.prefix(5).joined(separator: ", "))\(lost.count > 5 ? " and \(lost.count - 5) more" : "")."; return r }
        var sum = Exact(0), weights = 0
        for n in r.parts.indices {
            r.parts[n].works.sort { ($0.day.number, $0.work) < ($1.day.number, $1.work) }
            r.parts[n].value = Self.value(r.parts[n].part, r.parts[n].works)
            guard let v = r.parts[n].value else {
                // Nothing in it at all, or nothing that counts
                let isExcused = r.parts[n].works.contains { $0.use == .excused } && r.parts[n].works.allSatisfy { $0.use == .excused || $0.use == .noWeight }
                r.gaps.append(isExcused ? "\(r.parts[n].part.name) is excused" : "\(r.parts[n].part.name) has no marks that count yet")
                continue
            }
            sum = sum + v * Exact(r.parts[n].part.weight)
            weights += r.parts[n].part.weight
        }
        guard weights > 0 else { return r }
        let e = sum * Exact(100) / weights, s = scale(p.id, course), q = e.rounded(places: s?.places ?? 0)
        (r.exact, r.rounded, r.step) = (e, q, s?.step(q))
        return r
    }
    /// The value of a part, from 0 to 1. Works with the same highest points are added up first: their sum is a whole number.
    static func value(_ part: Part, _ all: [WorkLine]) -> Exact? {
        var tops: [Int: Int] = [:], weight = 0, points = 0, highest = 0
        for l in all {
            guard let p = l.points else { continue }
            weight += l.weight
            points += p
            highest += l.highest
            tops[l.highest, default: 0] += l.weight * p
        }
        if part.byPoints { return highest > 0 ? Exact(points, highest) : nil }
        guard weight > 0 else { return nil }
        return tops.sorted { $0.key < $1.key }.reduce(Exact(0)) { $0 + Exact($1.value, $1.key) } / weight
    }

    // MARK: Overall

    public func overall(_ pupil: ID) -> Mean {
        let all = results(pupil)
        var m = Mean(), sum = Exact(0), weights = 0
        for r in all where r.weight > 0 {
            let name = frame.subjects[id: r.subject]?.name ?? "A subject"
            if !r.isFull { m.gaps.append(r.exact == nil ? "\(name) has no average" : "\(name) is incomplete") }
            if let e = r.exact { sum = sum + e * Exact(r.weight); weights += r.weight }
        }
        guard weights > 0 else { if m.gaps.isEmpty { m.gaps = ["There is no average yet"] }; return m }
        let e = sum / weights, s = homes[pupil].flatMap { frame.classes[id: $0] }.flatMap { frame.scales[id: $0.scale] }, q = e.rounded(places: s?.places ?? 0)
        (m.exact, m.rounded, m.step) = (e, q, s?.step(q))
        return m
    }
    /// Among those of the class whose overall average is complete.
    public func position(_ pupil: ID) -> (place: Int?, of: Int) {
        guard let k = homes[pupil] else { return (nil, 0) }
        if places[k] == nil {
            let all = roll(k).compactMap { p -> (ID, Int)? in let m = overall(p.id); return m.isFull ? m.rounded.map { (p.id, $0) } : nil }
            var out: [ID: Int] = [:]
            for (p, q) in all { out[p] = 1 + all.lazy.filter { $0.1 > q }.count }
            places[k] = (out, all.count)
        }
        return (places[k]!.positions[pupil], places[k]!.of)
    }
    /// The mean of the exact averages of a class in a subject.
    public func classAverage(_ klass: ID, subject: ID) -> Mean {
        if let known = averages[[klass, subject]] { return known }
        let a = findClassAverage(klass, subject)
        averages[[klass, subject]] = a
        return a
    }
    private func findClassAverage(_ klass: ID, _ subject: ID) -> Mean {
        let results = roll(klass).compactMap { result($0.id, subject: subject) }, all = results.compactMap(\.exact)
        var m = Mean()
        if results.contains(where: { !$0.isFull }) { m.gaps = ["not all results of the class are complete"] }
        guard !all.isEmpty else { return m }
        let e = all.reduce(Exact(0), +) / all.count
        (m.exact, m.rounded) = (e, e.rounded(places: frame.classes[id: klass].flatMap { frame.scales[id: $0.scale] }?.places ?? 0))
        return m
    }
    /// This term and those before it in the year.
    private var books: [Book] {
        if let before { return before + [self] }
        let b = year.terms.filter { $0.from < term.from }.sorted { $0.from < $1.from }.compactMap { Book(document, term: $0.id) }
        before = b
        return b + [self]
    }
    /// The mean of the terms up to this one.
    public func yearSoFar(_ pupil: ID, subject: ID) -> Mean {
        var m = Mean(), all: [Exact] = []
        for b in books {
            let r = b.result(pupil, subject: subject)
            if let e = r?.exact { all.append(e) }
            if r?.isFull != true { m.gaps.append(r?.exact == nil ? "\(b.term.name) has no average" : "\(b.term.name) is incomplete") }
        }
        guard !all.isEmpty else { return m }
        let e = all.reduce(Exact(0), +) / all.count, s = homes[pupil].flatMap { frame.classes[id: $0] }.flatMap { frame.scales[id: $0.scale] }, q = e.rounded(places: s?.places ?? 0)
        (m.exact, m.rounded, m.step) = (e, q, s?.step(q))
        return m
    }

    // MARK: Attendance

    private lazy var totals: [ID: Attendance] = {
        var out: [ID: Attendance] = [:]
        document.classes.forEach { k in
            guard k.year == year.id else { return }
            for r in k.registers where term.from <= r.day && r.day <= term.to { Self.add(r, frame.reasons, to: &out) }
        }
        return out
    }()
    public static func add(_ r: Register, _ reasons: Rows<Reason>, to out: inout [ID: Attendance]) {
        let path: WritableKeyPath<Attendance, Totals> = r.period == 0 ? \.days : \.lessons
        for e in r.entries.all {
            out[ID(e.pupil), default: Attendance()][keyPath: path].taken += 1
            switch e.value.state {
            case .present: break
            case .late: out[ID(e.pupil)]![keyPath: path].late += 1
            case .absent: if reasons[id: e.value.reason]?.isExcused == true { out[ID(e.pupil)]![keyPath: path].excused += 1 } else { out[ID(e.pupil)]![keyPath: path].open += 1 }
            }
        }
    }
    public func attendance(_ pupil: ID) -> Attendance { totals[pupil] ?? Attendance() }

    // MARK: Facts

    private lazy var remarks = Dictionary(grouping: document.remarks.filter { $0.term == term.id }) { $0.pupil }
    /// Everything a card can say about a pupil, to see later whether it has changed.
    public func facts(_ pupil: ID) -> Facts {
        var out: [Fact] = []
        for r in results(pupil) {
            let name = frame.subjects[id: r.subject]?.name ?? ""
            out.append(Fact(kind: .result, name: name, text: Say.result(r), subject: r.subject))
            for (n, p) in r.parts.enumerated() { out.append(Fact(kind: .part, name: "\(name), \(p.part.name)", text: Say.part(p, places: 2), subject: r.subject, place: r.parts[..<n].count { $0.part.name == p.part.name })) }
            out.append(Fact(kind: .year, name: "\(name), year so far", text: Say.mean(yearSoFar(pupil, subject: r.subject)), subject: r.subject))
            if let k = homes[pupil] { out.append(Fact(kind: .classAverage, name: "\(name), average of the class", text: Say.mean(classAverage(k, subject: r.subject)), subject: r.subject)) }
        }
        out.append(Fact(kind: .overall, name: "Overall", text: Say.mean(overall(pupil))))
        if frame.positions { let p = position(pupil); out.append(Fact(kind: .position, name: "Position", text: p.place.map { "\($0) of \(p.of)" } ?? "none")) }
        let a = attendance(pupil)
        for (i, n, t) in [(0, "Days", a.days), (1, "Lessons", a.lessons)] where t.taken > 0 { out.append(Fact(kind: .attendance, name: "\(n) of attendance", text: "\(t.taken), late \(t.late), absent \(t.absent), of these excused \(t.excused)", place: i)) }
        for r in remarks[pupil] ?? [] where Remark.slots.indices.contains(r.slot) { out.append(Fact(kind: .remark, name: "Remark (\(Remark.slots[r.slot]))", text: r.text, place: r.slot)) }
        return Facts(pupil: pupil, lines: out)
    }
    /// The pupils who have a home class in this term.
    public var pupils: [ID] { frame.pupils.map(\.id).filter { homes[$0] != nil } }
}

/// Results in short words.
public enum Say {
    public static let star = "*"
    public static func percent(_ rounded: Int, comma: Bool = false) -> String { Numbers.text(rounded, comma: comma) }
    /// With as many places as the scale has, so that a column of numbers looks even.
    public static func percent(_ rounded: Int, _ s: Scale?, comma: Bool = false) -> String { Numbers.text(rounded, least: s?.places ?? 0, comma: comma) }
    public static func result(_ r: Result, comma: Bool = false) -> String {
        guard let q = r.rounded else { return r.trouble == nil ? "–" : "?" }
        return percent(q, comma: comma) + (r.isFull ? "" : star) + (r.step.map { " " + $0.grade } ?? "")
    }
    public static func mean(_ m: Mean, comma: Bool = false) -> String {
        guard let q = m.rounded else { return "–" }
        return percent(q, comma: comma) + (m.isFull ? "" : star) + (m.step.map { " " + $0.grade } ?? "")
    }
    /// So many of the points that the part has as its weight: 32.5 of 40.
    public static func part(_ p: PartLine, places: Int, comma: Bool = false) -> String {
        p.value.map { Numbers.text(($0 * Exact(p.part.weight) / 100).rounded(places: places), comma: comma) } ?? "–"
    }
    public static func mark(_ m: Mark?, comma: Bool = false) -> String {
        switch m { case .points(let n): Numbers.text(n, comma: comma); case .missing: "M"; case .excused: "E"; case nil: "–" }
    }
}

public enum Names {
    /// By last name, then first name, without regard to accents; the number decides at last.
    public static func sorted(_ all: [Pupil]) -> [Pupil] {
        all.map { (Words.fold($0.last.isEmpty ? $0.first : $0.last), Words.fold($0.first), $0) }.sorted { ($0.0, $0.1, $0.2.id) < ($1.0, $1.1, $1.2.id) }.map(\.2)
    }
    /// Numbers in names by their value: 2A before 10A.
    public static func isBefore(_ a: String, _ b: String) -> Bool { Words.fold(a).compare(Words.fold(b), options: [.numeric]) == .orderedAscending }
}
