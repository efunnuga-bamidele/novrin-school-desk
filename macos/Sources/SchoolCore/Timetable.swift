import Foundation

/// Two lessons, or a lesson and a teacher, that do not go together.
public struct Clash: Equatable, Sendable, Hashable {
    public enum Kind: String, Sendable { case teacher, room, klass, off }
    public var kind: Kind, who: ID, lessons: [ID]
}

public enum Timetable {
    /// Pairs of courses of one class that no present pupil takes both.
    public static func parallel(_ d: Document, year: ID, on day: Day) -> Set<[ID]> {
        var rolls: [ID: Set<ID>] = [:], out: Set<[ID]> = []
        let split = d.courses.filter { !$0.without.isEmpty }
        guard !split.isEmpty else { return [] }
        d.pupils.forEach { p in if let k = p.klass(on: day) { rolls[k, default: []].insert(p.id) } }
        for (k, all) in Dictionary(grouping: split, by: \.klass) where d.classes[id: k]?.year == year {
            guard let roll = rolls[k], !roll.isEmpty else { continue }
            for (i, a) in all.enumerated() { for b in all[(i + 1)...] where roll.isSubset(of: Set(a.without).union(b.without)) { out.insert([min(a.id, b.id), max(a.id, b.id)]) } }
        }
        return out
    }
    /// The day for which it is asked who is in a class: today when it is in the plan's time, otherwise its first day.
    public static func day(_ p: Plan, _ d: Document, today: Day) -> Day { d.years[id: p.year].map { today >= p.from && today <= $0.to ? today : max(p.from, $0.from) } ?? p.from }

    public static func clashes(_ p: Plan, _ d: Document, today: Day) -> [Clash] {
        let side = parallel(d, year: p.year, on: day(p, d, today: today))
        var at: [[Int]: [ID]] = [:], out: Set<Clash> = [], klass: [ID: ID] = [:]
        let byID = Dictionary(p.lessons.map { ($0.id, $0) }) { a, _ in a }
        for l in p.lessons {
            klass[l.id] = d.courses[id: l.course]?.klass
            guard let s = p.span(l) else { continue }
            for w in 0..<p.weeks where l.weeks >> w & 1 == 1 { for n in s { at[[w, l.day, n], default: []].append(l.id) } }
            if let t = d.teachers[id: l.teacher], t.off.contains(where: { $0.day == l.day && $0.from < p.periods[s.upperBound - 1].to && p.periods[s.lowerBound].from < $0.to }) { out.insert(Clash(kind: .off, who: t.id, lessons: [l.id])) }
        }
        for all in at.values where all.count > 1 {
            for (i, x) in all.enumerated() {
                for y in all[(i + 1)...] {
                    guard let a = byID[x], let b = byID[y] else { continue }
                    let two = [min(x, y), max(x, y)]
                    if a.teacher != 0, a.teacher == b.teacher { out.insert(Clash(kind: .teacher, who: a.teacher, lessons: two)) }
                    if a.room != 0, a.room == b.room { out.insert(Clash(kind: .room, who: a.room, lessons: two)) }
                    if let k = klass[x], k == klass[y], a.course == b.course || !side.contains([min(a.course, b.course), max(a.course, b.course)]) { out.insert(Clash(kind: .klass, who: k, lessons: two)) }
                }
            }
        }
        return out.sorted { ($0.lessons.first ?? 0, $0.lessons.last ?? 0, $0.kind.rawValue) < ($1.lessons.first ?? 0, $1.lessons.last ?? 0, $1.kind.rawValue) }
    }
    public static func text(_ c: Clash, _ p: Plan, _ d: Document) -> String {
        let l = c.lessons.compactMap { i in p.lessons.first { $0.id == i } }
        func one(_ l: Lesson) -> String { (d.courses[id: l.course].map(d.title) ?? "?") }
        guard let first = l.first else { return "" }
        let when = "\(Day.weekdays[first.day - 1])" + (l.compactMap { p.span($0)?.lowerBound }.max().map { ", \(p.periods[$0].name)" } ?? "")
        let who = switch c.kind {
        case .teacher: "\(d.teachers[id: c.who]?.name ?? "A teacher") would be in two places"
        case .room: "\(d.rooms[id: c.who]?.name ?? "A room") is used twice"
        case .klass: "\(d.classes[id: c.who]?.name ?? "A class") has two lessons at once"
        case .off: "\(d.teachers[id: c.who]?.name ?? "A teacher") cannot teach then"
        }
        return "\(when): \(who). \(l.map(one).joined(separator: " and "))."
    }
    /// The plan for a day.
    public static func plan(_ d: Document, on day: Day) -> Plan? {
        guard let y = d.years.last(where: { $0.from <= day && day <= $0.to }) else { return nil }
        return d.plans.filter { $0.year == y.id && $0.from <= day }.max { ($0.from.number, $0.id) < ($1.from.number, $1.id) }
    }
    /// The lessons of a day, the earliest first.
    public static func lessons(_ d: Document, on day: Day) -> (plan: Plan, lessons: [Lesson])? {
        guard let p = plan(d, on: day), d.years[id: p.year]?.holiday(on: day) == nil else { return nil }
        let w = p.week(on: day)
        return (p, p.lessons.filter { $0.day == day.weekday && $0.weeks >> w & 1 == 1 }.sorted { (p.span($0)?.lowerBound ?? 0, $0.id) < (p.span($1)?.lowerBound ?? 0, $1.id) })
    }
}
