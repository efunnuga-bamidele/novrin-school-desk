import Foundation

/// What is different in closed terms. docs/design.md, section 6.
enum Closed {
    struct Change: Equatable { var term: ID, pupil: ID, text: String, kind = Fact.Kind.mark }

    /// Every difference between two documents that touches a term which is closed in the first. Pupil 0: it cannot be a correction for one pupil.
    static func changes(_ a: Document, _ b: Document) -> [Change] {
        guard a.years.contains(where: { $0.terms.contains(where: \.isClosed) }) else { return [] }
        var out: [Change] = []
        for y in a.years where y.terms.contains(where: \.isClosed) {
            let closed = y.terms.filter(\.isClosed)
            guard let z = b.years[id: y.id] else { out += closed.map { Change(term: $0.id, pupil: 0, text: "the whole year") }; continue }
            for t in closed {
                guard let u = z.terms.first(where: { $0.id == t.id }) else { out.append(Change(term: t.id, pupil: 0, text: "the term itself")); continue }
                if u.name != t.name || u.from != t.from || u.to != t.to || u.closing != t.closing || u.log != t.log || u.before != t.before { out.append(Change(term: t.id, pupil: 0, text: "its name, its days or what was kept")) }
                // No new term may take over days or come before a closed one
                if z.terms.contains(where: { n in n.id != t.id && n.from < t.from && !y.terms.contains { $0.id == n.id } }) { out.append(Change(term: t.id, pupil: 0, text: "a term before it")) }
            }
            let isClosed = Set(closed.map(\.id))
            // Marks
            var here = Set(a.classes.filter { $0.year == y.id }.map(\.id))
            here.formUnion(b.classes.filter { $0.year == y.id }.map(\.id))
            var courses: Set<ID> = []
            for c in a.courses where here.contains(c.klass) && b.courses[id: c.id]?.works != c.works { courses.insert(c.id) }
            for c in b.courses where here.contains(c.klass) && a.courses[id: c.id] == nil && !c.works.isEmpty { courses.insert(c.id) }
            for id in courses.sorted() {
                let old = (a.courses[id: id]?.works ?? []).filter { isClosed.contains($0.term) }, new = (b.courses[id: id]?.works ?? []).filter { isClosed.contains($0.term) }
                if old == new { continue }
                let subject = a.courses[id: id].flatMap { a.subjects[id: $0.subject] }?.name ?? "A course"
                for w in old {
                    guard let v = new.first(where: { $0.id == w.id }) else { out.append(Change(term: w.term, pupil: 0, text: "“\(w.title)”")); continue }
                    var x = v
                    x.marks = w.marks
                    if x != w { out.append(Change(term: w.term, pupil: 0, text: "“\(w.title)”")) }
                    for p in Set(w.marks.all.map(\.pupil)).union(v.marks.all.map(\.pupil)).sorted() where w.marks[ID(p)] != v.marks[ID(p)] {
                        out.append(Change(term: w.term, pupil: ID(p), text: "\(subject), \(w.title): \(Say.mark(w.marks[ID(p)])) → \(Say.mark(v.marks[ID(p)]))"))
                    }
                }
                for w in new where !old.contains(where: { $0.id == w.id }) { out.append(Change(term: w.term, pupil: 0, text: "“\(w.title)”")) }
            }
            // Registers
            for k in here.sorted() {
                let old = a.classes[id: k]?.registers ?? [], new = b.classes[id: k]?.registers ?? []
                if old == new { continue }
                func key(_ r: Register) -> [Int] { [r.day.number, r.period, r.course] }
                func text(_ p: Presence?) -> String { p.map { $0.state == .absent ? "absent" + ($0.reason == 0 ? "" : ", " + (a.reasons[id: $0.reason] ?? b.reasons[id: $0.reason]).map(\.name).orEmpty) : $0.state == .late ? "late" : "present" } ?? "no entry" }
                let was = Dictionary(old.map { (key($0), $0) }) { x, _ in x }, now = Dictionary(new.map { (key($0), $0) }) { x, _ in x }
                for i in Set(was.keys).union(now.keys).sorted(by: { $0.lexicographicallyPrecedes($1) }) where was[i] != now[i] {
                    guard let day = Day(number: i[0]), let t = closed.first(where: { $0.from <= day && day <= $0.to }) else { continue }
                    let pupils = Set((was[i]?.entries.all ?? []).map(\.pupil)).union((now[i]?.entries.all ?? []).map(\.pupil))
                    if pupils.isEmpty { out.append(Change(term: t.id, pupil: 0, text: "a register")) }
                    for p in pupils.sorted() where was[i]?.entries[ID(p)] != now[i]?.entries[ID(p)] { out.append(Change(term: t.id, pupil: ID(p), text: "\(day.short): \(text(was[i]?.entries[ID(p)])) → \(text(now[i]?.entries[ID(p)]))", kind: .register)) }
                }
            }
            // Remarks
            if a.remarks != b.remarks {
                func all(_ d: Document) -> [[ID]: String] { Dictionary(d.remarks.filter { isClosed.contains($0.term) }.map { ([$0.term, $0.pupil, $0.slot], $0.text) }) { x, _ in x } }
                let was = all(a), now = all(b)
                for i in Set(was.keys).union(now.keys).sorted(by: { $0.lexicographicallyPrecedes($1) }) where was[i] != now[i] { out.append(Change(term: i[0], pupil: i[1], text: "Remark (\(Remark.slots[i[2]])) changed", kind: .remark)) }
            }
        }
        return out
    }

    /// `Mathematics: 71 C → 74 B`, for each line that is not the same.
    static func difference(_ a: Facts?, _ b: Facts?) -> [Correction.Line] {
        let was = a?.lines ?? [], now = b?.lines ?? []
        var out: [Correction.Line] = []
        // What a remark said is not kept; only that it is another one
        func add(_ f: Fact, _ x: String, _ y: String) { out.append(Correction.Line(f.kind, f.kind == .remark ? "\(f.name) changed" : "\(f.name): \(x) → \(y)")) }
        for f in was { let n = now.first { $0.isSame(f) }?.text ?? "none"; if n != f.text { add(f, f.text, n) } }
        for f in now where !was.contains(where: { $0.isSame(f) }) { add(f, "none", f.text) }
        return out
    }
    /// Never more than fits; what is left out is said.
    static func cut(_ all: [Correction.Line]) -> [Correction.Line] { all.count > 60 ? all.prefix(60) + [Correction.Line(.more, "and \(all.count - 60) more")] : all }
    /// Only the order or the average of the class moved: the reason may be about another child.
    static func isElsewhere(_ all: [Correction.Line]) -> Bool { all.allSatisfy { $0.kind == .position || $0.kind == .classAverage } }
}
private extension String? { var orEmpty: String { self ?? "" } }
