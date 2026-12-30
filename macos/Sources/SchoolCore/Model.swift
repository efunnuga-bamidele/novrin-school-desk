import Foundation

// What is kept. docs/design.md, section 1.

public struct Document: Equatable, Sendable, Codable {
    /// The next free number. Numbers are never used again.
    public var next: ID = 1
    public var school = School(), settings = Settings()
    public var years = Rows<Year>(), subjects = Rows<Subject>(), teachers = Rows<Teacher>(), rooms = Rows<Room>(), reasons = Rows<Reason>()
    public var countings = Rows<Counting>(), scales = Rows<Scale>()
    public var pupils = Rows<Pupil>(), classes = Rows<Klass>(), courses = Rows<Course>()
    public var remarks = Rows<Remark>(), plans = Rows<Plan>(), cards = Rows<Card>()
    public init() {}
    public mutating func number() -> ID { defer { next += 1 }; return next }
}

public struct School: Equatable, Sendable, Codable {
    public var name = "", address = "", contact = ""
    /// A PNG.
    public var logo: Data?
    public init() {}
}
public struct Settings: Equatable, Sendable, Codable {
    public var comma = false, lastFirst = false, positions = false, letterPaper = false
    /// Minutes without use until the window is covered, with a password. 0 is never.
    public var coverAfter = 10
    public init() {}
}

// MARK: The year

public struct Year: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, from: Day, to: Day, terms: [Term] = [], holidays: [Holiday] = []
    public init(id: ID = 0, name: String, from: Day, to: Day) { (self.id, self.name, self.from, self.to) = (id, name, from, to) }
    public func term(on d: Day) -> Term? { terms.first { $0.from <= d && d <= $0.to } }
    public func holiday(on d: Day) -> Holiday? { holidays.first { $0.from <= d && d <= $0.to } }
}
public struct Term: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, from: Day, to: Day
    public var closing: Closing?, log: [Correction] = []
    /// The term was closed and is open again: what the cards said before.
    public var before: Before?
    public init(id: ID = 0, name: String, from: Day, to: Day) { (self.id, self.name, self.from, self.to) = (id, name, from, to) }
    public var isClosed: Bool { closing != nil }
}
public struct Holiday: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, from: Day, to: Day
    public init(id: ID = 0, name: String, from: Day, to: Day) { (self.id, self.name, self.from, self.to) = (id, name, from, to) }
}
public struct Closing: Equatable, Sendable, Codable { public var at: Int, frame: Frame }
public struct Correction: Equatable, Sendable, Codable {
    public var at: Int
    /// 0 when it is about the whole term.
    public var pupil: ID
    public var reason: String
    public var lines: [Line]
    /// `Mathematics: 71 C → 74 B`, and what it is about, so that a card says nothing about numbers it does not show.
    public struct Line: Equatable, Sendable, Codable { public var kind: Fact.Kind, text: String; public init(_ kind: Fact.Kind, _ text: String) { (self.kind, self.text) = (kind, text) } }
    /// For somebody whose own marks were not touched: the reason may be about another child.
    public static let elsewhere = "Another entry in the class was corrected."
}
public struct Before: Equatable, Sendable, Codable { public var at: Int, reason: String, facts: [Facts] }
/// What a card says about a pupil, as short lines.
public struct Facts: Equatable, Sendable, Codable { public var pupil: ID, lines: [Fact] }
public struct Fact: Equatable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable { case term, mark, register, result, part, year, classAverage, overall, position, attendance, remark, more }
    public var kind: Kind, name: String, text: String
    /// Two subjects may have the same name, so the numbers count: subject and place of the part, or which remark.
    public var subject: ID = 0, place = 0
    func isSame(_ f: Fact) -> Bool { kind == f.kind && subject == f.subject && place == f.place && (kind != .part || name == f.name) }
}

/// Everything the results of a term depend on, except marks, registers and remarks.
public struct Frame: Equatable, Sendable, Codable {
    public var countings: Rows<Counting>, scales: Rows<Scale>, reasons: Rows<Reason>, subjects: Rows<Subject>, teachers: Rows<Teacher>
    /// Without registers.
    public var classes: Rows<Klass>
    /// Without works and homework.
    public var courses: Rows<Course>
    /// Only names, number, birthday and stays.
    public var pupils: Rows<Pupil>
    public var positions: Bool, lastFirst: Bool
    public init(_ d: Document, year: ID) {
        (countings, scales, reasons, subjects, teachers, positions, lastFirst) = (d.countings, d.scales, d.reasons, d.subjects, d.teachers, d.settings.positions, d.settings.lastFirst)
        var k: [Klass] = [], c: [Course] = [], p: [Pupil] = [], here: Set<ID> = []
        d.classes.forEach { if $0.year == year { var x = $0; x.registers = []; k.append(x); here.insert(x.id) } }
        d.courses.forEach { if here.contains($0.klass) { var x = $0; (x.works, x.homework) = ([], []); c.append(x) } }
        d.pupils.forEach { q in
            let s = q.stays.filter { here.contains($0.klass) }
            if !s.isEmpty { var x = Pupil(id: q.id, first: q.first, last: q.last); (x.number, x.born, x.stays) = (q.number, q.born, s); p.append(x) }
        }
        (classes, courses, pupils) = (Rows(k) ?? Rows(), Rows(c) ?? Rows(), Rows(p) ?? Rows())
    }
}

// MARK: Lists

public struct Subject: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, short: String
    /// The order on report cards.
    public var rank = 0
    public init(id: ID = 0, name: String, short: String = "", rank: Int = 0) { (self.id, self.name, self.short, self.rank) = (id, name, short, rank) }
    public var brief: String { short.isEmpty ? name : short }
}
/// When a teacher cannot teach. Minutes since midnight.
public struct Off: Equatable, Hashable, Sendable, Codable { public var day: Int, from: Int, to: Int; public init(day: Int, from: Int, to: Int) { (self.day, self.from, self.to) = (day, from, to) } }
public struct Teacher: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, short: String, off: [Off] = []
    public init(id: ID = 0, name: String, short: String = "") { (self.id, self.name, self.short) = (id, name, short) }
    public var brief: String { short.isEmpty ? name : short }
}
public struct Room: Equatable, Sendable, Codable, Identifiable { public var id: ID, name: String; public init(id: ID = 0, name: String) { (self.id, self.name) = (id, name) } }
public struct Reason: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, isExcused: Bool
    public init(id: ID = 0, name: String, isExcused: Bool) { (self.id, self.name, self.isExcused) = (id, name, isExcused) }
}
public struct Part: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, weight: Int, byPoints: Bool
    public init(id: ID = 0, name: String, weight: Int, byPoints: Bool = false) { (self.id, self.name, self.weight, self.byPoints) = (id, name, weight, byPoints) }
}
/// How the marks of a term become one average.
public struct Counting: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, parts: [Part], missingIsZero = true
    public init(id: ID = 0, name: String, parts: [Part], missingIsZero: Bool = true) { (self.id, self.name, self.parts, self.missingIsZero) = (id, name, parts, missingIsZero) }
}
public struct Step: Equatable, Sendable, Codable {
    public var from: Int, grade: String, remark: String
    public init(_ from: Int, _ grade: String, _ remark: String = "") { (self.from, self.grade, self.remark) = (from, grade, remark) }
}
public struct Scale: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, places: Int
    /// The highest first. Empty: only percent.
    public var steps: [Step]
    public init(id: ID = 0, name: String, places: Int, steps: [Step]) { (self.id, self.name, self.places, self.steps) = (id, name, places, steps) }
    /// For a rounded percent.
    public func step(_ rounded: Int) -> Step? { steps.first { $0.from <= rounded } }
}

// MARK: Pupils and classes

public struct Guardian: Equatable, Sendable, Codable {
    public var name: String, relation: String, phone: String, email: String
    public init(name: String = "", relation: String = "", phone: String = "", email: String = "") { (self.name, self.relation, self.phone, self.email) = (name, relation, phone, email) }
    public var isEmpty: Bool { name.isEmpty && relation.isEmpty && phone.isEmpty && email.isEmpty }
}
public struct Stay: Equatable, Sendable, Codable {
    public var klass: ID, from: Day, to: Day?
    public init(klass: ID, from: Day, to: Day? = nil) { (self.klass, self.from, self.to) = (klass, from, to) }
    public func covers(_ d: Day) -> Bool { from <= d && (to.map { d <= $0 } ?? true) }
    public func touches(_ a: Day, _ z: Day) -> Bool { from <= z && (to.map { a <= $0 } ?? true) }
}
public struct Pupil: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, first: String, last: String, number = "", born: Day?, guardians: [Guardian] = [], note = ""
    /// The earliest first; they never overlap.
    public var stays: [Stay] = []
    /// Personal data were removed; only marks without a name are left.
    public var isErased = false
    public init(id: ID = 0, first: String, last: String) { (self.id, self.first, self.last) = (id, first, last) }
    public func name(lastFirst: Bool) -> String {
        if isErased { return "Removed pupil \(id)" }
        if first.isEmpty || last.isEmpty { return first + last }
        return lastFirst ? last + ", " + first : first + " " + last
    }
    public func klass(on d: Day) -> ID? { stays.first { $0.covers(d) }?.klass }
}
public struct Klass: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, year: ID, name: String, teacher: ID = 0, room: ID = 0, scale: ID
    /// By day, period and course.
    public var registers: [Register] = []
    public init(id: ID = 0, year: ID, name: String, teacher: ID = 0, room: ID = 0, scale: ID) { (self.id, self.year, self.name, self.teacher, self.room, self.scale) = (id, year, name, teacher, room, scale) }
}

public struct Presence: Equatable, Hashable, Sendable {
    public enum State: UInt8, Sendable, CaseIterable { case present, late, absent
        var letter: String { ["p", "l", "a"][Int(rawValue)] }
    }
    public var state: State, reason: ID
    public init(_ s: State, reason: ID = 0) { (state, self.reason) = (s, reason) }
}
/// Entries for pupils, by the number of the pupil, in little room.
public struct Entries<V: Equatable & Sendable>: Equatable, Sendable {
    public struct One: Equatable, Sendable { public var pupil: Int32, value: V }
    public private(set) var all: [One] = []
    public init() {}
    /// Nil when they are not in order or one is there twice.
    init?(_ a: [One]) { guard zip(a, a.dropFirst()).allSatisfy({ $0.pupil < $1.pupil }) else { return nil }; all = a }
    private func place(_ p: ID) -> Int { var (l, r) = (0, all.count); while l < r { let m = (l + r) / 2; if all[m].pupil < p { l = m + 1 } else { r = m } }; return l }
    public subscript(p: ID) -> V? {
        get { let i = place(p); return i < all.count && all[i].pupil == p ? all[i].value : nil }
        set {
            let i = place(p), isThere = i < all.count && all[i].pupil == p
            if let newValue { if isThere { all[i].value = newValue } else { all.insert(One(pupil: Int32(p), value: newValue), at: i) } } else if isThere { all.remove(at: i) }
        }
    }
    public var count: Int { all.count }
    public var isEmpty: Bool { all.isEmpty }
}
public struct Register: Equatable, Sendable {
    public var day: Day
    /// 0 for the whole day; otherwise the period and the course.
    public var period: ID, course: ID
    public var entries = Entries<Presence>()
    public init(day: Day, period: ID = 0, course: ID = 0) { (self.day, self.period, self.course) = (day, period, course) }
    func isBefore(_ r: Register) -> Bool { (day.number, period, course) < (r.day.number, r.period, r.course) }
}

// MARK: Courses

public enum Mark: Equatable, Hashable, Sendable { case points(Int), missing, excused }
public struct Work: Equatable, Sendable, Identifiable {
    public var id: ID, term: ID, part: ID, title: String, day: Day, highest: Int, weight: Int
    public var marks = Entries<Mark>()
    public init(id: ID = 0, term: ID, part: ID, title: String, day: Day, highest: Int, weight: Int = 100) { (self.id, self.term, self.part, self.title, self.day, self.highest, self.weight) = (id, term, part, title, day, highest, weight) }
}
public enum HandIn: String, Equatable, Sendable, CaseIterable { case yes = "i", late = "l", no = "n", excused = "e" }
public struct Homework: Equatable, Sendable, Identifiable {
    public var id: ID, title: String, text: String, set: Day, due: Day
    public var done = Entries<HandIn>()
    public init(id: ID = 0, title: String, text: String = "", set: Day, due: Day) { (self.id, self.title, self.text, self.set, self.due) = (id, title, text, set, due) }
}
public struct Course: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, klass: ID, subject: ID, teacher: ID = 0, room: ID = 0, counting: ID, weight = 100
    /// Pupils of the class who do not take it.
    public var without: [ID] = []
    public var works: [Work] = [], homework: [Homework] = []
    public init(id: ID = 0, klass: ID, subject: ID, teacher: ID = 0, room: ID = 0, counting: ID) { (self.id, self.klass, self.subject, self.teacher, self.room, self.counting) = (id, klass, subject, teacher, room, counting) }
}
public struct Remark: Equatable, Sendable, Codable, Identifiable {
    public static let slots = ["Class teacher", "Head", "Conduct", "Other"]
    public var id: ID, term: ID, pupil: ID, slot: Int, text: String
}

// MARK: Timetable

public struct Period: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, name: String, from: Int, to: Int, isBreak = false
    public init(id: ID = 0, name: String, from: Int, to: Int, isBreak: Bool = false) { (self.id, self.name, self.from, self.to, self.isBreak) = (id, name, from, to, isBreak) }
}
public struct Lesson: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, course: ID, teacher: ID, room: ID, day: Int, period: ID, length = 1
    /// A bit for each week: 1 is A, 2 is B.
    public var weeks: Int
    public init(id: ID = 0, course: ID, teacher: ID, room: ID, day: Int, period: ID, length: Int = 1, weeks: Int) { (self.id, self.course, self.teacher, self.room, self.day, self.period, self.length, self.weeks) = (id, course, teacher, room, day, period, length, weeks) }
}
public struct Want: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, course: ID, count: Int, length: Int, weeks: Int
    public init(id: ID = 0, course: ID, count: Int, length: Int = 1, weeks: Int) { (self.id, self.course, self.count, self.length, self.weeks) = (id, course, count, length, weeks) }
}
public struct Plan: Equatable, Sendable, Codable, Identifiable {
    public var id: ID, year: ID, name: String, from: Day, days: [Int], weeks: Int, periods: [Period], lessons: [Lesson] = [], wants: [Want] = []
    public init(id: ID = 0, year: ID, name: String, from: Day, days: [Int] = [1, 2, 3, 4, 5], weeks: Int = 1, periods: [Period]) { (self.id, self.year, self.name, self.from, self.days, self.weeks, self.periods) = (id, year, name, from, days, weeks, periods) }
    public var everyWeek: Int { (1 << weeks) - 1 }
    /// 0 is week A.
    public func week(on d: Day) -> Int { let n = (d.monday.number - from.monday.number) / 7; return ((n % weeks) + weeks) % weeks }
    public static func weekName(_ n: Int) -> String { ["A", "B", "C", "D"][min(max(n, 0), 3)] }
    public func weeksText(_ mask: Int) -> String { mask & everyWeek == everyWeek ? "" : (0..<weeks).filter { mask >> $0 & 1 == 1 }.map(Self.weekName).joined(separator: "+") }
}

// MARK: Report cards

public struct Block: Equatable, Sendable, Codable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case head, title, pupil, marks, overall, attendance, remark, text, signatures, key, space
        public var title: String { switch self { case .head: "School and logo"; case .title: "Title"; case .pupil: "Pupil"; case .marks: "Marks"; case .overall: "Overall result"; case .attendance: "Attendance"; case .remark: "Remark"; case .text: "Own text"; case .signatures: "Signatures"; case .key: "Key to the grades"; case .space: "Space" } }
    }
    public enum Extra: String, Codable, Sendable, CaseIterable { case parts, grade, words, teacher, classAverage, year
        public var title: String { switch self { case .parts: "Each part"; case .grade: "Grade"; case .words: "What the grade means"; case .teacher: "Teacher"; case .classAverage: "Average of the class"; case .year: "Year so far" } }
    }
    public var id: ID, kind: Kind
    /// Heading or text; for signatures one line for each.
    public var text = ""
    public var extras: [Extra] = []
    /// Which remark.
    public var slot = 0
    public init(id: ID = 0, _ kind: Kind, text: String = "", extras: [Extra] = [], slot: Int = 0) { (self.id, self.kind, self.text, self.extras, self.slot) = (id, kind, text, extras, slot) }
}
public struct Card: Equatable, Sendable, Codable, Identifiable { public var id: ID, name: String, blocks: [Block]; public init(id: ID = 0, name: String, blocks: [Block]) { (self.id, self.name, self.blocks) = (id, name, blocks) } }

// MARK: Short texts in the file

private func numbers(_ s: String, _ body: (_ words: [Substring]) -> Bool) -> Bool {
    if s.isEmpty { return true }
    for x in s.split(separator: ",", omittingEmptySubsequences: false) { if !body(x.split(separator: " ")) { return false } }
    return true
}
private func id(_ s: Substring) -> Int32? { s.count < 11 ? Day.digits(s).flatMap { $0 > 0 && $0 <= Limits.id ? Int32($0) : nil } : nil }
extension Entries: Codable where V: Short {
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer(), s = try c.decode(String.self)
        var a: [One] = []
        let ok = numbers(s) { w in
            guard w.count >= 2, let p = id(w[0]), let v = V(short: w.dropFirst()) else { return false }
            a.append(One(pupil: p, value: v))
            return true
        }
        guard ok, let e = Entries(a) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "entries cannot be read") }
        self = e
    }
    public func encode(to e: any Encoder) throws {
        var s = ""
        s.reserveCapacity(all.count * 10)
        for x in all { if !s.isEmpty { s += ", " }; s += String(x.pupil); s += " "; s += x.value.short }
        var c = e.singleValueContainer()
        try c.encode(s)
    }
}
public protocol Short { init?(short: ArraySlice<Substring>); var short: String { get } }
extension Mark: Short {
    public init?(short w: ArraySlice<Substring>) {
        guard w.count == 1, let s = w.first else { return nil }
        if s == "m" { self = .missing } else if s == "e" { self = .excused } else if s.count < 9, let n = Day.digits(s) { self = .points(n) } else { return nil }
    }
    public var short: String { switch self { case .points(let n): String(n); case .missing: "m"; case .excused: "e" } }
}
extension Presence: Short {
    public init?(short w: ArraySlice<Substring>) {
        guard let s = w.first, w.count <= 2, let st = State.allCases.first(where: { $0.letter == s }) else { return nil }
        guard w.count == 2 else { self.init(st); return }
        guard let r = id(w[w.startIndex + 1]) else { return nil }
        self.init(st, reason: ID(r))
    }
    public var short: String { state.letter + (reason == 0 ? "" : " \(reason)") }
}
extension HandIn: Short {
    public init?(short w: ArraySlice<Substring>) { guard w.count == 1, let s = w.first, let h = HandIn(rawValue: String(s)) else { return nil }; self = h }
    public var short: String { rawValue }
}
extension Work: Codable {}
extension Homework: Codable {}
extension Register: Codable {}
