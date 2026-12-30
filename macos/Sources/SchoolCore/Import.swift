import Foundation

/// A list of pupils from another program, looked at before anything of it is used.
public struct PupilList: Sendable {
    public enum Column: String, CaseIterable, Sendable {
        case skip, first, last, firstLast, lastFirst, number, klass, born, note, guardian, relation, phone, email, guardian2, relation2, phone2, email2
        public var title: String {
            switch self {
            case .skip: "Leave out"; case .first: "First name"; case .last: "Last name"; case .firstLast: "Name, last name at the end"; case .lastFirst: "Name, last name in front"; case .number: "Number"; case .klass: "Class"; case .born: "Birthday"; case .note: "Note"
            case .guardian: "Guardian"; case .relation: "Relation"; case .phone: "Telephone"; case .email: "Email"; case .guardian2: "Second guardian"; case .relation2: "Second relation"; case .phone2: "Second telephone"; case .email2: "Second email"
            }
        }
    }
    public enum DayOrder: String, CaseIterable, Sendable { case dayMonth, monthDay
        public var title: String { self == .dayMonth ? "Day before month" : "Month before day" }
    }
    public struct Line: Equatable, Sendable, Identifiable {
        public var id: Int, pupil: Pupil, klass: String
        /// It cannot be added.
        public var problems: [String], hints: [String]
        /// Somebody like this is there already.
        public var isDouble: Bool
    }
    public private(set) var table: CSV
    public var columns: [Column], hasHead: Bool
    /// Nil until the user has said it, when the file can be read in both ways.
    public var order: DayOrder?
    private let data: Data

    public init(_ data: Data, letters: Letters? = nil, separator: String? = nil) throws(Refusal) {
        guard data.count <= Limits.bytes else { throw Refusal("The file is larger than 20 MB.") }
        table = try CSV(data, letters: letters, separator: separator)
        self.data = data
        guard let head = table.rows.first else { throw Refusal("There is nothing in this file.") }
        let guess = head.cells.map(Self.guess)
        hasHead = guess.contains { $0 != .skip }
        columns = Array(repeating: .skip, count: table.columns)
        for (n, c) in guess.enumerated() where c != .skip && !columns.contains(c) { columns[n] = c }
        // "Name" beside "First name" is the last name
        if let n = columns.firstIndex(of: .firstLast), columns.contains(.first), !columns.contains(.last) { columns[n] = .last }
        order = Self.order(days)
    }
    private static func guess(_ s: String) -> Column {
        switch Words.fold(s).filter({ $0.isLetter || $0.isNumber || $0 == " " }) {
        case "FIRST NAME", "FIRSTNAME", "GIVEN NAME", "FORENAME", "VORNAME", "FIRST", "OTHER NAMES", "PRENOM": .first
        case "LAST NAME", "LASTNAME", "SURNAME", "FAMILY NAME", "NACHNAME", "LAST", "NOM": .last
        case "NAME", "FULL NAME", "PUPIL", "STUDENT", "PUPIL NAME", "STUDENT NAME": .firstLast
        case "NUMBER", "NO", "ID", "PUPIL NUMBER", "STUDENT ID", "ADMISSION NUMBER", "ADMISSION NO", "REG NO", "NUMMER": .number
        case "CLASS", "FORM", "GRADE", "KLASSE", "CLASSE": .klass
        case "BORN", "BIRTHDAY", "DATE OF BIRTH", "DOB", "BIRTH DATE", "GEBURTSTAG", "GEBURTSDATUM": .born
        case "NOTE", "NOTES", "REMARK", "REMARKS": .note
        case "GUARDIAN", "PARENT", "GUARDIAN NAME", "PARENT NAME": .guardian
        case "RELATION", "RELATIONSHIP": .relation
        case "PHONE", "TELEPHONE", "MOBILE", "GUARDIAN PHONE", "PARENT PHONE", "TELEFON", "PHONE NUMBER": .phone
        case "EMAIL", "MAIL", "GUARDIAN EMAIL", "PARENT EMAIL": .email
        case "GUARDIAN 2", "SECOND GUARDIAN", "PARENT 2": .guardian2
        case "RELATION 2", "SECOND RELATION": .relation2
        case "PHONE 2", "SECOND TELEPHONE", "SECOND PHONE": .phone2
        case "EMAIL 2", "SECOND EMAIL": .email2
        default: .skip
        }
    }
    public var rows: ArraySlice<CSV.Row> { table.rows.dropFirst(hasHead ? 1 : 0) }
    private var days: [String] { columns.firstIndex(of: .born).map { n in rows.compactMap { $0.cells.indices.contains(n) ? $0.cells[n] : nil } } ?? [] }
    /// What the days in the file say about their order: nothing, when every day could be a month.
    static func order(_ all: [String]) -> DayOrder? {
        var first = false, second = false
        for s in all { if let (a, b, _) = pieces(s) { if a > 12 { first = true }; if b > 12 { second = true } } }
        return first == second ? nil : first ? .dayMonth : .monthDay
    }
    private static func pieces(_ s: String) -> (Int, Int, Int)? {
        let p = s.split(omittingEmptySubsequences: false) { "/.- ".contains($0) }
        guard p.count == 3, p[2].count == 4, p[0].count <= 2, p[1].count <= 2, let a = Day.digits(p[0]), let b = Day.digits(p[1]), let y = Day.digits(p[2]) else { return nil }
        return (a, b, y)
    }
    /// Some day can be read in two ways and nobody has said which.
    public var asksOrder: Bool { order == nil && days.contains { Self.pieces($0) != nil } }
    /// The column of days was chosen, or the user changed it.
    public mutating func lookAtDays() { order = Self.order(days) }

    public func lines(for d: Document, year: ID) -> [Line] {
        var numbers: Set<String> = [], known: Set<String> = []
        func key(_ p: Pupil) -> String { Words.fold(p.last) + "|" + Words.fold(p.first) + "|" + (p.born?.text ?? "") }
        d.pupils.forEach { p in if !p.isErased { known.insert(key(p)); if !p.number.isEmpty { numbers.insert(Words.fold(p.number)) } } }
        return rows.enumerated().map { n, r in
            var p = Pupil(first: "", last: ""), klass = "", problems: [String] = [], hints: [String] = [], g = [Guardian(), Guardian()]
            for (c, raw) in zip(columns, r.cells) where c != .skip {
                let most = c == .note ? Limits.note : Limits.text, t = Words.clean(raw, most: most)
                if t.count == most, raw.count > most { hints.append("“\(c.title)” is cut after \(most) characters") }
                if t.isEmpty { continue }
                switch c {
                case .skip: break
                case .first: p.first = t
                case .last: p.last = t
                case .firstLast, .lastFirst:
                    let parts = t.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                    if parts.count == 2 { (p.last, p.first) = (parts[0], parts[1]) } else {
                        let w = t.split(separator: " ").map(String.init)
                        if w.count == 1 { p.last = t } else if c == .firstLast { (p.first, p.last) = (w.dropLast().joined(separator: " "), w.last!) } else { (p.last, p.first) = (w[0], w.dropFirst().joined(separator: " ")) }
                    }
                case .number: p.number = t
                case .klass: klass = t
                case .note: p.note = t
                case .born: if let x = day(t) { p.born = x } else { problems.append("“\(t.prefix(30))” is not a birthday that can be read") }
                case .guardian: g[0].name = t; case .relation: g[0].relation = t; case .phone: g[0].phone = t; case .email: g[0].email = t
                case .guardian2: g[1].name = t; case .relation2: g[1].relation = t; case .phone2: g[1].phone = t; case .email2: g[1].email = t
                }
            }
            p.guardians = g.filter { !$0.isEmpty }
            if p.first.isEmpty, p.last.isEmpty { problems.append("There is no name") }
            if r.isTorn { hints.append("Its quotation marks are not right") }
            if r.cells.count != table.columns { hints.append("It has \(Numbers.count(r.cells.count, "column")), not \(table.columns)") }
            var isDouble = false
            if !p.number.isEmpty, !numbers.insert(Words.fold(p.number)).inserted { isDouble = true; hints.append("The number \(p.number) is there already") }
            if !known.insert(key(p)).inserted, !(p.first + p.last).isEmpty { isDouble = true; hints.append("Somebody with this name\(p.born == nil ? "" : " and birthday") is there already") }
            return Line(id: n, pupil: p, klass: klass, problems: problems, hints: hints, isDouble: isDouble)
        }
    }
    private func day(_ s: String) -> Day? {
        if let d = Day(text: s) { return d }
        guard let (a, b, y) = Self.pieces(s), let order else { return nil }
        return order == .dayMonth ? Day(y, b, a) : Day(y, a, b)
    }
    /// Adds the lines as one step. Classes that are not there are made when `makes`; otherwise these pupils get no class. Gives back the numbers of the new pupils.
    @discardableResult public static func add(_ all: [Line], to d: inout Document, year: ID, from day: Day, makes: Bool) throws -> [ID] {
        guard let y = d.years[id: year] else { throw Refusal("There is no year to put them in.") }
        var classes = Dictionary(d.classes.filter { $0.year == year }.map { (Words.fold($0.name), $0.id) }) { a, _ in a }, out: [ID] = []
        for l in all where l.problems.isEmpty {
            var p = l.pupil
            p.id = d.number()
            if !l.klass.isEmpty {
                let key = Words.fold(l.klass)
                if classes[key] == nil, makes {
                    guard let s = d.scales.first else { throw Refusal("Make a scale first.") }
                    let k = Klass(id: d.number(), year: y.id, name: l.klass, scale: s.id)
                    d.classes.put(k)
                    classes[key] = k.id
                }
                if let k = classes[key] { p.stays = [Stay(klass: k, from: day)] }
            }
            d.pupils.put(p)
            out.append(p.id)
        }
        return out
    }
}
