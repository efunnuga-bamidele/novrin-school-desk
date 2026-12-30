import Foundation

/// Looks for a complete timetable. docs/design.md, section 5. At most two threads: the one that calls `run`, and one more.
public final class Helper: @unchecked Sendable {
    public enum Outcome: Equatable, Sendable {
        /// The new lessons, beside those that stay.
        case found([Lesson])
        /// Proved: there is none.
        case impossible([String])
        /// None was found in this time; that proves nothing. The best attempt, what is left over, and what was most in the way.
        case notFound(best: [Lesson], left: [ID: Int], inTheWay: [String])
        case stopped
    }
    fileprivate struct Item: Sendable { var want: Int, course: ID, teacher: Int, room: Int, klass: Int, length: Int, weeks: Int }
    fileprivate struct Spot: Sendable { var day: Int, first: Int }

    private let plan: Plan, document: Document, keep: [Lesson], seconds: Double, seed: UInt64
    private let flag = NSLock()
    private var isStopped = false, isDone = false, bestCount = 0
    /// How many of how many lessons have a place in the best attempt so far.
    public private(set) var total = 0
    public var placed: Int { flag.withLock { bestCount } }

    fileprivate var items: [Item] = [], domains: [[Spot]] = [], wants: [Want] = []
    fileprivate var teachers: [ID] = [], rooms: [ID] = [], classes: [ID] = [], side: Set<[ID]> = []
    /// For each item those of its class that may lie beside it. Empty for almost all.
    fileprivate var hasSide = false
    private let today: Day

    public init(_ p: Plan, _ d: Document, keep: [Lesson], today: Day, seconds: Double, seed: UInt64 = 7) {
        (plan, document, self.keep, self.today, self.seconds, self.seed) = (p, d, keep, today, min(max(seconds, 0.05), 600), seed)
    }
    public func stop() { flag.withLock { isStopped = true } }
    fileprivate var mustEnd: Bool { flag.withLock { isStopped || isDone } }
    fileprivate func note(_ n: Int) { flag.withLock { bestCount = max(bestCount, n) } }

    public func run() -> Outcome {
        var alone = plan
        alone.lessons = keep
        let there = Timetable.clashes(alone, document, today: today)
        guard there.isEmpty else { return .impossible(["The lessons that stay do not go together already."] + there.prefix(5).map { Timetable.text($0, alone, document) }) }
        if let why = prepare() { return .impossible(why) }
        guard !items.isEmpty else { return .found([]) }
        let why = contradictions()
        guard why.isEmpty else { return .impossible(why) }

        let end = Date.now.addingTimeInterval(seconds), all = Box()
        let second = Thread { [self] in
            var c = Complete(self, until: end)
            let r = c.run()
            all.lock.withLock { all.result = r }
            if case .none = r {} else { flag.withLock { isDone = true } }
            all.done.signal()
        }
        second.stackSize = 256 << 20
        second.qualityOfService = .userInitiated
        second.start()
        var repair = Repair(self, until: end, seed: seed)
        let mine = repair.run()
        flag.withLock { isDone = true }
        all.done.wait()
        let theirs = all.lock.withLock { all.result }
        // What came out complete counts also when the user has just pressed Stop
        if let spots = mine ?? { if case .spots(let s) = theirs { s } else { nil } }() {
            let l = lessons(repair.improve(spots, for: min(2, seconds / 5)))
            var whole = plan
            whole.lessons = keep + l
            // The same check as for a plan made by hand. It has never failed; if it does, no wrong plan goes out
            if Timetable.clashes(whole, document, today: today).isEmpty { return .found(l) }
        }
        if case .nothing = theirs { return .impossible(["All possibilities were tried: the wanted lessons do not fit together beside what stays, though no single teacher, class or room has too many."]) }
        if flag.withLock({ isStopped }) { return .stopped }
        var left: [ID: Int] = [:]
        for (n, s) in repair.best.enumerated() where s == nil { left[items[n].course, default: 0] += 1 }
        return .notFound(best: lessons(repair.best), left: left, inTheWay: repair.troubles())
    }
    private final class Box: @unchecked Sendable { let lock = NSLock(), done = DispatchSemaphore(value: 0); var result = Complete.Answer.none }

    private func lessons(_ s: [Int?]) -> [Lesson] {
        // Numbers of their own come when the user takes the plan; until then they only must differ
        var id = max(keep.map(\.id).max() ?? 0, plan.lessons.map(\.id).max() ?? 0)
        return s.enumerated().compactMap { n, v in
            guard let v else { return nil }
            let i = items[n], x = domains[i.want][v], c = document.courses[id: i.course]!
            id += 1
            return Lesson(id: id, course: i.course, teacher: c.teacher, room: Self.room(c, document), day: x.day, period: plan.periods[x.first].id, length: i.length, weeks: i.weeks)
        }
    }
    /// The room of the course, otherwise that of the class.
    public static func room(_ c: Course, _ d: Document) -> ID { c.room != 0 ? c.room : d.classes[id: c.klass]?.room ?? 0 }

    // MARK: Before the search

    /// Why it cannot work at all, or nil.
    private func prepare() -> [String]? {
        side = Timetable.parallel(document, year: plan.year, on: Timetable.day(plan, document, today: today))
        hasSide = !side.isEmpty
        var why: [String] = []
        func place(_ id: ID, _ all: inout [ID]) -> Int { if id == 0 { return -1 }; if let n = all.firstIndex(of: id) { return n }; all.append(id); return all.count - 1 }
        var have: [[Int]: Int] = [:]
        for l in keep { have[[l.course, l.length, l.weeks], default: 0] += 1 }
        for w in plan.wants {
            guard let c = document.courses[id: w.course] else { continue }
            let there = min(have[[w.course, w.length, w.weeks]] ?? 0, w.count)
            have[[w.course, w.length, w.weeks], default: 0] -= there
            guard w.count > there else { continue }
            let t = place(c.teacher, &teachers), r = place(Self.room(c, document), &rooms), k = place(c.klass, &classes)
            wants.append(w)
            for _ in 0..<(w.count - there) { items.append(Item(want: wants.count - 1, course: c.id, teacher: t, room: r, klass: k, length: w.length, weeks: w.weeks)) }
            if items.count > Limits.lessons { return ["More than \(Limits.lessons) lessons are wanted."] }
            // Where it can lie beside what stays
            let off = document.teachers[id: c.teacher]?.off ?? []
            var spots: [Spot] = []
            for d in plan.days {
                for n in plan.periods.indices {
                    guard let s = plan.span(at: n, length: w.length) else { continue }
                    let from = plan.periods[s.lowerBound].from, to = plan.periods[s.upperBound - 1].to
                    if off.contains(where: { $0.day == d && $0.from < to && from < $0.to }) { continue }
                    let isTaken = keep.contains { l in
                        guard l.day == d, l.weeks & w.weeks != 0, let o = plan.span(l), o.overlaps(s) else { return false }
                        return l.teacher != 0 && l.teacher == c.teacher || l.room != 0 && l.room == Self.room(c, document) || document.courses[id: l.course]?.klass == c.klass && !isSide(l.course, c.id)
                    }
                    if !isTaken { spots.append(Spot(day: d, first: n)) }
                }
            }
            domains.append(spots)
            if spots.isEmpty { why.append("\(document.title(c)): there is no \(w.length > 1 ? "place of \(w.length) periods" : "period") at which it could lie.") }
        }
        total = items.count
        return why.isEmpty ? nil : why
    }
    fileprivate func isSide(_ a: ID, _ b: ID) -> Bool { hasSide && a != b && side.contains([min(a, b), max(a, b)]) }

    /// Teachers, classes and rooms with more lessons than periods for them. Each lesson is matched with a period; when that fails, the lessons and periods that cannot be matched are the proof.
    private func contradictions() -> [String] {
        var out: [String] = [], full: Set<Int> = []
        let kinds: [([ID], KeyPath<Item, Int>, (ID) -> String)] = [
            (teachers, \.teacher, { [document] in document.teachers[id: $0]?.name ?? "A teacher" }), (classes, \.klass, { [document] in document.classes[id: $0]?.name ?? "A class" }), (rooms, \.room, { [document] in document.rooms[id: $0]?.name ?? "A room" }),
        ]
        for (all, path, name) in kinds {
            for r in all.indices {
                for w in 0..<plan.weeks {
                    if mustEnd { return out }
                    var mine = items.filter { $0[keyPath: path] == r && $0.weeks >> w & 1 == 1 }
                    // Courses that may lie beside another one need no period of their own
                    if path == \.klass, hasSide { mine = mine.filter { i in !side.contains { $0.contains(i.course) } } }
                    // The room of a class that has too many itself says nothing new
                    if path == \.room, let k = mine.first?.klass, full.contains(k), mine.allSatisfy({ $0.klass == k }) { continue }
                    if let (need, have) = tooMany(mine) {
                        if path == \.klass { full.insert(r) }
                        out.append("\(name(all[r])): \(Numbers.count(need, "period")) of lessons\(plan.weeks > 1 ? " in week \(Plan.weekName(w))" : ""), but only \(have) \(have == 1 ? "is" : "are") possible for them.")
                        break
                    }
                }
            }
        }
        return out
    }
    private func tooMany(_ mine: [Item]) -> (need: Int, have: Int)? {
        let days = 8, count = plan.periods.count
        var owner = [Int](repeating: -1, count: days * count), units: [[Int]] = []
        for i in mine {
            var s: Set<Int> = []
            for x in domains[i.want] { for n in x.first..<x.first + i.length { s.insert(x.day * count + n) } }
            for _ in 0..<i.length { units.append(s.sorted()) }
        }
        // More than all periods is plain without any matching
        for u in units.indices {
            var seen = Set<Int>(), who: Set<Int> = [u]
            func go(_ u: Int) -> Bool {
                for s in units[u] where seen.insert(s).inserted {
                    if owner[s] < 0 { owner[s] = u; return true }
                    who.insert(owner[s])
                    if go(owner[s]) { owner[s] = u; return true }
                }
                return false
            }
            if !go(u) { return (who.count, seen.count) }
        }
        return nil
    }

    // MARK: Who lies where

    fileprivate struct Board {
        let weeks: Int, count: Int
        private var teacher: [Int32], room: [Int32], klass: [[Int32]]
        init(_ h: Helper) {
            (weeks, count) = (h.plan.weeks, h.plan.periods.count)
            let n = weeks * 8 * count
            (teacher, room, klass) = (.init(repeating: -1, count: n * h.teachers.count), .init(repeating: -1, count: n * h.rooms.count), .init(repeating: [], count: n * h.classes.count))
        }
        private func at(_ r: Int, _ w: Int, _ day: Int, _ n: Int) -> Int { ((r * weeks + w) * 8 + day) * count + n }
        mutating func set(_ i: Item, _ n: Int, _ s: Spot, on: Bool) {
            for w in 0..<weeks where i.weeks >> w & 1 == 1 {
                for p in s.first..<s.first + i.length {
                    if i.teacher >= 0 { teacher[at(i.teacher, w, s.day, p)] = on ? Int32(n) : -1 }
                    if i.room >= 0 { room[at(i.room, w, s.day, p)] = on ? Int32(n) : -1 }
                    let k = at(i.klass, w, s.day, p)
                    if on { klass[k].append(Int32(n)) } else { klass[k].removeAll { $0 == Int32(n) } }
                }
            }
        }
        /// Those in the way of an item, without doubles, into `out`. With `first` it ends with the first one.
        func clashes(_ i: Item, _ s: Spot, _ h: Helper, into out: inout [Int], first: Bool = false) {
            out.removeAll(keepingCapacity: true)
            for w in 0..<weeks where i.weeks >> w & 1 == 1 {
                for p in s.first..<s.first + i.length {
                    if i.teacher >= 0 { let x = Int(teacher[at(i.teacher, w, s.day, p)]); if x >= 0, !out.contains(x) { out.append(x) } }
                    if i.room >= 0 { let x = Int(room[at(i.room, w, s.day, p)]); if x >= 0, !out.contains(x) { out.append(x) } }
                    for x in klass[at(i.klass, w, s.day, p)] where !out.contains(Int(x)) { if h.hasSide, h.isSide(h.items[Int(x)].course, i.course) { continue }; out.append(Int(x)) }
                    if first, !out.isEmpty { return }
                }
            }
        }
        func isUsed(_ k: Int, _ w: Int, _ day: Int, _ n: Int) -> Bool { !klass[at(k, w, day, n)].isEmpty }
    }

    /// Puts lessons in, takes out what is in their way, and learns what is often in the way.
    fileprivate struct Repair {
        let h: Helper, end: Date
        var board: Board, now: [Int?], best: [Int?], pushed: [Int], random: UInt64
        init(_ h: Helper, until: Date, seed: UInt64) {
            (self.h, end, board, random) = (h, until, Board(h), seed | 1)
            now = .init(repeating: nil, count: h.items.count)
            (best, pushed) = (now, .init(repeating: 0, count: h.items.count))
        }
        mutating func next(_ n: Int) -> Int { random ^= random << 13; random ^= random >> 7; random ^= random << 17; return Int(random % UInt64(n)) }
        mutating func run() -> [Int?]? {
            // The one with the fewest places first
            var open = Array(h.items.indices).sorted { (h.domains[h.items[$0].want].count, $0) < (h.domains[h.items[$1].want].count, $1) }
            open.reverse()
            var hits: [Int] = [], round = 0, least = open.count
            while !open.isEmpty {
                round += 1
                if round & 63 == 0, h.mustEnd || Date.now > end { return nil }
                // Mostly the last one put out, sometimes any, so that it does not go round in circles
                let at = next(5) == 0 ? next(open.count) : open.count - 1, n = open.remove(at: at), i = h.items[n], spots = h.domains[i.want]
                var choice = 0, cost = Int.max, ties = 0
                if next(100) < 2 { choice = next(spots.count) } else {
                    for (v, s) in spots.enumerated() {
                        board.clashes(i, s, h, into: &hits)
                        var c = 0
                        for x in hits { c += 4 + pushed[x] * 4 }
                        // A second lesson of the course on this day is a little worse than none
                        if c < cost, isTwice(n, s) { c += 1 }
                        if c < cost { (choice, cost, ties) = (v, c, 1) } else if c == cost { ties += 1; if next(ties) == 0 { choice = v } }
                    }
                }
                board.clashes(i, spots[choice], h, into: &hits)
                for x in hits { board.set(h.items[x], x, h.domains[h.items[x].want][now[x]!], on: false); now[x] = nil; pushed[x] += 1; open.append(x) }
                board.set(i, n, spots[choice], on: true)
                now[n] = choice
                if open.count < least { least = open.count; best = now; h.note(now.count - least) }
                // What was long ago counts less
                if round % 20_000 == 0 { for x in pushed.indices { pushed[x] /= 2 } }
            }
            return now
        }
        private func isTwice(_ n: Int, _ s: Spot) -> Bool {
            let i = h.items[n]
            // Items of one course stand beside each other
            var a = n - 1
            while a >= 0, h.items[a].course == i.course { if let v = now[a], h.domains[h.items[a].want][v].day == s.day, h.items[a].weeks & i.weeks != 0 { return true }; a -= 1 }
            a = n + 1
            while a < h.items.count, h.items[a].course == i.course { if let v = now[a], h.domains[h.items[a].want][v].day == s.day, h.items[a].weeks & i.weeks != 0 { return true }; a += 1 }
            return false
        }
        /// Fewer doubles on one day and fewer holes in the day of a class, while nothing clashes.
        mutating func improve(_ s: [Int?], for seconds: Double) -> [Int?] {
            let until = Date.now.addingTimeInterval(seconds)
            board = Board(h)
            now = s
            for (n, v) in s.enumerated() { if let v { board.set(h.items[n], n, h.domains[h.items[n].want][v], on: true) } }
            var hits: [Int] = [], isBetter = true
            func holes(_ k: Int, _ day: Int) -> Int {
                var sum = 0
                for w in 0..<board.weeks {
                    let used = (0..<board.count).filter { board.isUsed(k, w, day, $0) }
                    if let a = used.first, let z = used.last { sum += (a...z).filter { !h.plan.periods[$0].isBreak }.count - used.count + (0..<a).filter { !h.plan.periods[$0].isBreak }.count }
                }
                return sum
            }
            while isBetter, Date.now < until {
                isBetter = false
                for n in now.indices {
                    guard let v = now[n], Date.now < until else { break }
                    let i = h.items[n], spots = h.domains[i.want]
                    func cost(_ s: Spot) -> Int { (isTwice(n, s) ? 10 : 0) + holes(i.klass, s.day) * 2 }
                    let old = spots[v]
                    for (u, x) in spots.enumerated() where u != v {
                        board.set(i, n, old, on: false)
                        board.clashes(i, x, h, into: &hits, first: true)
                        guard hits.isEmpty else { board.set(i, n, old, on: true); continue }
                        board.set(i, n, old, on: true)
                        let before = cost(old) + (x.day == old.day ? 0 : holes(i.klass, x.day) * 2)
                        board.set(i, n, old, on: false); board.set(i, n, x, on: true)
                        let after = cost(x) + (x.day == old.day ? 0 : holes(i.klass, old.day) * 2)
                        if after < before { now[n] = u; isBetter = true; break }
                        board.set(i, n, x, on: false); board.set(i, n, old, on: true)
                    }
                }
            }
            return now
        }
        /// Who has the most lessons that had to give way again and again.
        func troubles() -> [String] {
            var t: [Int: Int] = [:], r: [Int: Int] = [:], k: [Int: Int] = [:]
            for (n, i) in h.items.enumerated() { let p = pushed[n] + (best[n] == nil ? 5 : 0); if i.teacher >= 0 { t[i.teacher, default: 0] += p }; if i.room >= 0 { r[i.room, default: 0] += p }; k[i.klass, default: 0] += p }
            let d = h.document
            let all = t.map { (d.teachers[id: h.teachers[$0.key]]?.name ?? "", $0.value) } + r.map { ("room \(d.rooms[id: h.rooms[$0.key]]?.name ?? "")", $0.value) } + k.map { ("class \(d.classes[id: h.classes[$0.key]]?.name ?? "")", $0.value) }
            return all.filter { $0.1 > 0 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(3).map(\.0)
        }
    }

    /// Every possibility in order. Only this one can prove that there is none.
    fileprivate struct Complete {
        enum Answer { case none, nothing, spots([Int?]) }
        let h: Helper, end: Date
        var board: Board, now: [Int?], isOut = false
        init(_ h: Helper, until: Date) { (self.h, end, board, now) = (h, until, Board(h), .init(repeating: nil, count: h.items.count)) }
        mutating func run() -> Answer { go(h.items.count) ? .spots(now) : isOut ? .none : .nothing }
        /// Of lessons that are the same, the first lies first: other orders are the same timetable.
        private func bounds(_ n: Int) -> Range<Int> {
            let w = h.items[n].want
            var low = 0, high = h.domains[w].count, a = n - 1
            while a >= 0, h.items[a].want == w { if let v = now[a] { low = v + 1; break }; a -= 1 }
            a = n + 1
            while a < h.items.count, h.items[a].want == w { if let v = now[a] { high = v; break }; a += 1 }
            return low < high ? low..<high : 0..<0
        }
        private mutating func go(_ left: Int) -> Bool {
            if left == 0 { return true }
            var pick = -1, few = Int.max, hits: [Int] = []
            for n in now.indices where now[n] == nil {
                if n & 63 == 0, h.mustEnd || Date.now > end { isOut = true; return false }
                let i = h.items[n]
                var count = 0
                for v in bounds(n) { board.clashes(i, h.domains[i.want][v], h, into: &hits, first: true); if hits.isEmpty { count += 1; if count >= few { break } } }
                if count == 0 { return false }
                if count < few { (pick, few) = (n, count) }
                if few == 1 { break }
            }
            if h.mustEnd || Date.now > end { isOut = true; return false }
            let i = h.items[pick]
            for v in bounds(pick) {
                let s = h.domains[i.want][v]
                board.clashes(i, s, h, into: &hits, first: true)
                guard hits.isEmpty else { continue }
                board.set(i, pick, s, on: true)
                now[pick] = v
                if go(left - 1) { return true }
                board.set(i, pick, s, on: false)
                now[pick] = nil
                if isOut { return false }
            }
            return false
        }
    }
}
