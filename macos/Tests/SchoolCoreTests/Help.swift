import Foundation
@testable import SchoolCore
import Testing

/// A small school: one year from 1 September, terms T1 to T3 of 91 days each, a counting, a percent scale without places.
struct Small {
    var d = Document(), year = 0, terms: [ID] = [], counting = 0, scale = 0
    static let first = Day(2026, 9, 1)!
    init(parts: [(String, Int, Bool)] = [("Tests", 4000, false), ("Exam", 6000, false)], zero: Bool = true, places: Int = 0, steps: [Step] = []) {
        var y = Year(id: d.number(), name: "26/27", from: Self.first, to: Self.first.adding(days: 299))
        for n in 0..<3 { y.terms.append(Term(id: d.number(), name: "T\(n + 1)", from: Self.first.adding(days: n * 100), to: Self.first.adding(days: n * 100 + 90))) }
        (year, terms) = (y.id, y.terms.map(\.id))
        d.years.put(y)
        counting = addCounting(parts, zero: zero)
        scale = d.number()
        d.scales.put(Scale(id: scale, name: "S", places: places, steps: steps))
    }
    func day(_ n: Int) -> Day { Self.first.adding(days: n) }
    mutating func addCounting(_ parts: [(String, Int, Bool)], zero: Bool = true) -> ID {
        let i = d.number()
        d.countings.put(Counting(id: i, name: "C\(i)", parts: parts.map { Part(id: d.number(), name: $0.0, weight: $0.1, byPoints: $0.2) }, missingIsZero: zero))
        return i
    }
    mutating func subject(_ n: String) -> ID { let i = d.number(); d.subjects.put(Subject(id: i, name: n, rank: d.subjects.count)); return i }
    mutating func klass(_ n: String, scale s: ID? = nil) -> ID { let i = d.number(); d.classes.put(Klass(id: i, year: year, name: n, scale: s ?? scale)); return i }
    mutating func teacher(_ n: String) -> ID { let i = d.number(); d.teachers.put(Teacher(id: i, name: n)); return i }
    mutating func room(_ n: String) -> ID { let i = d.number(); d.rooms.put(Room(id: i, name: n)); return i }
    mutating func pupil(_ n: String, _ k: ID) -> ID { let i = d.number(); var p = Pupil(id: i, first: n, last: "Test"); p.stays = [Stay(klass: k, from: Self.first)]; d.pupils.put(p); return i }
    mutating func course(_ k: ID, _ s: ID, teacher: ID = 0, room: ID = 0, counting c: ID? = nil) -> ID { let i = d.number(); d.courses.put(Course(id: i, klass: k, subject: s, teacher: teacher, room: room, counting: c ?? counting)); return i }
    /// Marks: hundredths, "m", "e".
    @discardableResult mutating func work(_ c: ID, part: Int = 0, term: Int = 0, day n: Int = 10, highest: Int = 1000, weight: Int = 100, title: String = "W", _ marks: [ID: Mark] = [:]) -> ID {
        let i = d.number()
        var x = d.courses[id: c]!, w = Work(id: i, term: terms[term], part: d.countings[id: x.counting]!.parts[part].id, title: title, day: day(term * 100 + n), highest: highest, weight: weight)
        for (p, m) in marks { w.marks[p] = m }
        x.works.append(w)
        d.courses.put(x)
        return i
    }
    func book(_ term: Int = 0) -> Book { Book(d, term: terms[term])! }
}
extension Editor { init(_ s: Small) throws { try self.init(s.d) } }
func refusal(_ body: () throws -> Void) -> String { do { try body(); return "" } catch { return error.localizedDescription } }
let utc = TimeZone(identifier: "UTC")!
final class Folder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("school-test-\(UUID().uuidString)")
    init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}
