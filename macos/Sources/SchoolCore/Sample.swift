import CoreGraphics
import Foundation

/// An invented school for trials, pictures and measurements. Nobody in it is real.
public enum Sample {
    public static let today = Day(2027, 2, 10)!
    private struct Dice { var s: UInt64; mutating func roll(_ n: Int) -> Int { s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((s >> 33) % UInt64(n)) } }
    private static let first = ["Ṣọlá", "Adébáyọ̀", "Olúwaṣeun", "Ọmọ́táyọ̀", "Títílayọ̀", "Ifẹ́olúwa", "Kọ́ládé", "Ṣadé", "Chidinma", "Emeka", "Ngozi", "Ibrahim", "Amina", "Grace", "Daniel", "Miriam", "Samuel", "Esther", "Joshua", "Ruth", "Tunde", "Bisi", "Kemi", "Yusuf", "Zainab", "Peter", "Hannah", "Uche", "Femi", "Lọlá"]
    private static let last = ["Adéyẹmí", "Ọlátúnjí", "Ògúnlẹ́yẹ", "Akíndélé", "Balógun", "Ọ̀ṣúnkẹ́yẹ", "Fáṣọlá", "Okafor", "Eze", "Nwosu", "Bello", "Musa", "Danjuma", "Okoro", "Williams", "Johnson", "Àjàyí", "Ọdúnayọ̀", "Salami", "Ìdòwú", "Obi", "Lawal", "Coker", "Abíọ́dún"]
    private static let subjects = [("English", "Eng", 5), ("Mathematics", "Mat", 5), ("Basic Science", "Sci", 4), ("Yorùbá", "Yor", 3), ("Social Studies", "Soc", 3), ("Civic Education", "Civ", 2), ("Agriculture", "Agr", 2), ("Computer Studies", "Com", 2), ("Creative Arts", "Art", 2), ("Physical Education", "PE", 2), ("Home Economics", "Hom", 2), ("History", "His", 2)]
    private static let teachers = [("Mrs Adéọlá Ọ̀ṣúndáre", "Osu"), ("Mr Chike Obiora", "Obi"), ("Ms Halima Garba", "Gar"), ("Mr Táíwò Ọláìyá", "Ola"), ("Mrs Ngozi Umeh", "Ume"), ("Mr Paul Essien", "Ess"), ("Ms Fúnmi Adélékè", "Ade"), ("Mr Sani Abubakar", "Abu"), ("Mrs Joy Etim", "Eti"), ("Mr Dàpọ̀ Ṣónibárẹ́", "Son")]

    /// `big` has 2,000 pupils, 60 classes and more than 500,000 marks.
    public static func document(big: Bool = false, plan withPlan: Bool = true) -> Document {
        var d = Start.document(), dice = Dice(s: 42)
        let classCount = big ? 60 : 3, size = big ? 34 : 18, pupilCount = big ? 2000 : 52
        d.school.name = "Ìmọ́lẹ̀ Community School"
        d.school.address = "12 Example Road, Ìlú Àpẹẹrẹ"
        d.school.contact = "Telephone 000 000 0000"
        d.school.logo = logo()
        d.settings.positions = true
        var y = Year(id: d.number(), name: "2026/2027", from: Day(2026, 9, 7)!, to: Day(2027, 7, 23)!)
        for (n, a, z) in [("First Term", Day(2026, 9, 7)!, Day(2026, 12, 11)!), ("Second Term", Day(2027, 1, 4)!, Day(2027, 4, 2)!), ("Third Term", Day(2027, 4, 19)!, Day(2027, 7, 23)!)] { y.terms.append(Term(id: d.number(), name: n, from: a, to: z)) }
        for (n, a, z) in [("Mid-term break", Day(2026, 10, 26)!, Day(2026, 10, 30)!), ("Mid-term break", Day(2027, 2, 15)!, Day(2027, 2, 19)!), ("Workers’ Day", Day(2027, 5, 1)!, Day(2027, 5, 1)!)] { y.holidays.append(Holiday(id: d.number(), name: n, from: a, to: z)) }
        d.years.put(y)
        let counting = d.countings.first { $0.name.contains("Nigeria") }!, scale = d.scales.first { $0.name.contains("Nigeria") }!
        var s: [ID] = [], t: [ID] = [], r: [ID] = []
        for (n, x) in subjects.enumerated() { let i = d.number(); d.subjects.put(Subject(id: i, name: x.0, short: x.1, rank: n)); s.append(i) }
        for n in 0..<(big ? 90 : teachers.count) { let i = d.number(), x = teachers[n % teachers.count]; d.teachers.put(Teacher(id: i, name: n < teachers.count ? x.0 : x.0 + " \(n / teachers.count + 1)", short: n < teachers.count ? x.1 : x.1 + "\(n / teachers.count + 1)")); t.append(i) }
        if !big, var x = d.teachers[id: t[2]] { x.off = [Off(day: 5, from: 0, to: 1440)]; d.teachers.put(x) }
        for n in 0..<classCount { let i = d.number(); d.rooms.put(Room(id: i, name: "Room \(n + 1)")); r.append(i) }
        let lab = d.number(); d.rooms.put(Room(id: lab, name: "Science room"))
        var k: [ID] = []
        for n in 0..<classCount { let i = d.number(); d.classes.put(Klass(id: i, year: y.id, name: big ? "JSS \(n / 20 + 1)\(["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T"][n % 20])" : ["JSS 1A", "JSS 1B", "JSS 2A"][n], teacher: t[n % t.count], room: r[n], scale: scale.id)); k.append(i) }

        // Pupils, one of whom changes class, one comes later, one has a very long name
        var rolls: [[ID]] = Array(repeating: [], count: classCount)
        for n in 0..<pupilCount {
            var p = Pupil(id: d.number(), first: first[(n * 7 + n / 30) % first.count], last: last[(n * 5 + n / 24) % last.count])
            if n == 4 { (p.first, p.last) = ("Olúwadámiláre Ìbùkúnolúwa Alexander-Maximilian", "Ọlọ́runfẹ́mi-Adéṣọjí Ògúnbánkẹ́-Fitzgerald") }
            p.number = "S" + Day.pad(n + 101, 4)
            p.born = Day(2014 - n % 3, n % 12 + 1, n % 28 + 1)
            p.guardians = [Guardian(name: "\(["Mrs", "Mr"][n % 2]) \(p.last)", relation: ["Mother", "Father"][n % 2], phone: "000 000 \(Day.pad(n + 1000, 4))", email: "guardian\(n + 1)@example.org")]
            if n % 5 == 0 { p.guardians.append(Guardian(name: "Aunt \(first[n % first.count])", relation: "Aunt", phone: "000 111 \(Day.pad(n + 1000, 4))")) }
            let c = min(n / size, classCount - 1)
            p.stays = [Stay(klass: k[c], from: y.from)]
            if n == 7 { p.stays = [Stay(klass: k[0], from: y.from, to: Day(2027, 1, 22)!), Stay(klass: k[1], from: Day(2027, 1, 23)!)] }
            if n == 9 { p.stays[0].from = Day(2027, 1, 11)! }
            if n == 11 { p.note = "Sits in front: does not see well." }
            rolls[c].append(p.id)
            d.pupils.put(p)
        }
        let all = Dictionary(uniqueKeysWithValues: d.pupils.map { ($0.id, $0) })

        // Courses with works
        for c in 0..<classCount {
            for n in s.indices.prefix(big ? 12 : 10) {
                var x = Course(id: d.number(), klass: k[c], subject: s[n], teacher: big ? t[(c * 12 + n) / 8 % t.count] : t[n % t.count], room: !big && n == 2 ? lab : 0, counting: counting.id)
                for (m, term) in y.terms.enumerated() where big || m < 2 {
                    var works = [("First test", 0, 1000, 21), ("Assignment", 0, 1000, 35), ("Second test", 0, 2000, 49)]
                    if big { works += [("Project", 0, 1000, 56), ("Quiz", 0, 1000, 60), ("Notebook", 0, 1000, 63)] }
                    if big || m == 0 { works.append(("Examination", 1, 6000, 88)) }
                    for w in works {
                        let day = min(term.from.adding(days: w.3 + n % 5), term.to)
                        // What lies ahead of the day of the pictures is not there yet
                        if !big, day > today.adding(days: 1) { continue }
                        var one = Work(id: d.number(), term: term.id, part: counting.parts[w.1].id, title: w.0, day: day, highest: w.2)
                        for (i, p) in rolls[c].enumerated() {
                            guard let q = all[p], q.stays.contains(where: { $0.klass == k[c] && $0.covers(day) }) else { continue }
                            let skill = 45 + (i * 13 + n * 5) % 45, got = min(100, max(5, skill + dice.roll(25) - 10))
                            let h = dice.roll(200)
                            one.marks[p] = h == 0 ? .missing : h == 1 ? .excused : .points(min(w.2, w.2 * got / 100 / 50 * 50))
                        }
                        if !big, m == 1, n == 1 { // In Mathematics every kind of entry can be seen
                            one.marks[rolls[c][0]] = .points(0); one.marks[rolls[c][1]] = .missing; one.marks[rolls[c][2]] = .excused; one.marks[rolls[c][3]] = nil
                        }
                        x.works.append(one)
                    }
                }
                if !big {
                    for (h, (title, text, day)) in [("Exercises 1 to 5", "Workbook, page 24", 25), ("Read chapter 3", "", 32), ("Write one page", "About a journey", 39)].enumerated() where (n + h) % 2 == 0 {
                        let set = y.terms[1].from.adding(days: day - 4)
                        var one = Homework(id: d.number(), title: title, text: text, set: set, due: set.adding(days: 5))
                        for p in rolls[c] where one.due <= today { one.done[p] = [HandIn.yes, .yes, .yes, .yes, .late, .no, .excused][dice.roll(7)] }
                        x.homework.append(one)
                    }
                }
                d.courses.put(x)
            }
        }
        // Registers of whole days
        let reasons = d.reasons.map(\.id)
        for c in 0..<classCount {
            guard var x = d.classes[id: k[c]] else { continue }
            for term in y.terms.prefix(big ? 3 : 2) {
                var day = term.from
                while day <= term.to, big || day < today {
                    if day.weekday < 6, y.holiday(on: day) == nil {
                        var one = Register(day: day)
                        for p in rolls[c] where all[p]!.stays.contains(where: { $0.klass == k[c] && $0.covers(day) }) {
                            let h = dice.roll(60)
                            one.entries[p] = h == 0 ? Presence(.absent) : h < 3 ? Presence(.absent, reason: reasons[h - 1]) : h == 3 ? Presence(.late) : Presence(.present)
                        }
                        x.registers.append(one)
                    }
                    day = day.adding(days: 1)
                }
            }
            d.classes.put(x)
        }
        for (i, p) in rolls[0].enumerated() {
            for (term, word) in zip(y.terms, ["A good start.", "Works with care."]) { let id = d.number(); d.remarks.put(Remark(id: id, term: term.id, pupil: p, slot: 0, text: ["\(word) Reads much.", "\(word) Should ask more often when something is not clear.", "\(word) Ó ṣe dáadáa: helps others."][i % 3])) }
        }
        // The timetable
        var plan = Plan(id: d.number(), year: y.id, name: "Timetable", from: y.from, periods: Start.periods(&d))
        d.courses.forEach { c in if let n = s.firstIndex(of: c.subject) { plan.wants.append(Want(id: d.next + plan.wants.count, course: c.id, count: subjects[n].2, weeks: 1)) } }
        d.next += plan.wants.count
        if withPlan, case .found(let l) = Helper(plan, d, keep: [], today: today, seconds: big ? 30 : 1).run() { plan.lessons = l.map { var x = $0; x.id = d.number(); return x } }
        d.plans.put(plan)
        // The first term is over
        if var e = try? Editor(d) { try? e.close(y.terms[0].id, at: Int(Day(2026, 12, 14)!.noon(in: TimeZone(identifier: "UTC")!).timeIntervalSince1970)); d = e.document }
        return d
    }
    /// An open book over a line, drawn here.
    static func logo() -> Data? {
        guard let c = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(CGColor(red: 0.13, green: 0.32, blue: 0.42, alpha: 1))
        c.fillEllipse(in: CGRect(x: 4, y: 4, width: 292, height: 292))
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        for x in [1.0, -1.0] { c.move(to: CGPoint(x: 150, y: 95)); c.addLine(to: CGPoint(x: 150 + x * 85, y: 115)); c.addLine(to: CGPoint(x: 150 + x * 85, y: 200)); c.addLine(to: CGPoint(x: 150, y: 180)); c.closePath() }
        c.fillPath()
        c.fill(CGRect(x: 90, y: 68, width: 120, height: 9))
        return c.makeImage().flatMap { try? Logo.png($0) }
    }
}
