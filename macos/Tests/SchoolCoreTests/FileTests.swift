import CryptoKit
import Foundation
@testable import SchoolCore
import Testing

final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }

@Suite struct Files {
    let folder = Folder(), clock = Clock(), sample = Sample.document(plan: false)
    func keeper() -> Keeper { let c = clock; return Keeper(folder: folder.url, rounds: 10_000, now: { c.now }, zone: { utc }) }
    func names() -> [String] { (try? FileManager.default.subpathsOfDirectory(atPath: folder.url.path))?.sorted() ?? [] }

    @Test func roundTrip() throws {
        let d = try FileFormat.encode(sample), back = try FileFormat.decode(d)
        #expect(back == sample)
        #expect(try FileFormat.encode(back) == d)
        // Marks as the design says
        var s = Small(); let k = s.klass("1"), c = s.course(k, s.subject("M")), p = [s.pupil("A", k), s.pupil("B", k), s.pupil("C", k)]
        s.work(c, highest: 2000, [p[0]: .points(1750), p[1]: .missing, p[2]: .excused])
        #expect(String(decoding: try FileFormat.encode(s.d), as: UTF8.self).contains("\"marks\":\"\(p[0]) 1750, \(p[1]) m, \(p[2]) e\""))
    }
    @Test func damagedAndNewer() throws {
        let good = try FileFormat.encode(sample), text = String(decoding: good, as: UTF8.self)
        func trouble(_ d: Data) -> Trouble? { do { _ = try FileFormat.decode(d); return nil } catch { return error } }
        #expect(trouble(Data()) == .damaged("the file is empty."))
        #expect(trouble(Data(good.dropLast(5))) == .damaged("it is not complete, or something else was written into it."))
        #expect(trouble(Data("{\"format\":\"else\",\"version\":1}".utf8)) == .notOurs)
        #expect(trouble(Data(text.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8)) == .newer(2))
        // A number that is wrong is never quietly put right
        for (a, b) in [("\"highest\":1000", "\"highest\":-1"), (" m", " x"), ("\"next\":", "\"next\":1, \"next2\":"), ("2026-09-07", "2026-09-31"), ("\"weight\":4000", "\"weight\":0")] {
            #expect(text.contains(a), "\(a)")
            if case .damaged? = trouble(Data(text.replacingOccurrences(of: a, with: b).utf8)) {} else { Issue.record("\(a) → \(b) was taken") }
        }
        // Any one byte changed: an error or a file that is right in itself, never a crash
        var dice = Timetables.Dice(s: 3)
        for _ in 0..<150 { var x = good; x[dice.roll(x.count)] = UInt8(dice.roll(256)); _ = trouble(x) }
    }
    @Test func locked() throws {
        let plain = try FileFormat.encode(sample), l = try Lock(password: "Ọ̀rọ̀ aṣínà 77", rounds: 10_000), d = try l.seal(plain)
        #expect(Lock.isProtected(d) && !Lock.isProtected(plain) && d.range(of: Data("Adéyẹmí".utf8)) == nil)
        #expect(try Lock.open(d, password: "Ọ̀rọ̀ aṣínà 77".decomposedStringWithCanonicalMapping).0 == plain)
        #expect(throws: Trouble.password) { try Lock.open(d, password: "Ọ̀rọ̀ aṣínà 78") }
        #expect(try l.open(d) == plain && l.seal(plain) != d)
        for at in [0, 9, 13, 20, 50, 70, 100, 110, 125, 200, d.count - 40, d.count - 1] {
            var x = d; x[at] ^= 1
            #expect(throws: Trouble.self) { try Lock.open(x, password: "Ọ̀rọ̀ aṣínà 77") }
            // Also with a checksum that was made to fit
            if at < d.count - 32 { x = x.dropLast(32) + Data(SHA256.hash(data: x.dropLast(32))); #expect(throws: Trouble.self) { try Lock.open(Data(x), password: "Ọ̀rọ̀ aṣínà 77") } }
        }
        #expect(Lock.problem("short") != nil && Lock.problem("password123") != nil && Lock.problem("aaaaaaaaaaaaa") != nil && Lock.problem("Ọ̀rọ̀ aṣínà 77") == nil)
    }
    @Test func keeps() throws {
        let k = keeper()
        #expect(try k.claim()); #expect(k.load() == .fresh)
        _ = try k.save(sample, revision: 1)
        #expect(k.load() == .document(sample))
        #expect(try FileManager.default.attributesOfItem(atPath: k.file.path)[.posixPermissions] as? Int == 0o600)
        // A second app
        let other = keeper()
        #expect(try !other.claim())
        // A slow save of an old state never lands
        var d = sample; d.school.name = "New"
        _ = try k.save(d, revision: 5); _ = try k.save(sample, revision: 4)
        #expect(k.load() == .document(d))
        // Older copies: at most one in an hour, the newest 6 and one for each of 8 days
        for n in 0..<40 { clock.now += 7200; d.school.name = "N\(n)"; _ = try k.save(d, revision: 10 + n) }
        let copies = k.copies()
        #expect((6...13).contains(copies.count) && copies == copies.sorted { $0.stamp > $1.stamp })
        #expect(try k.read(copies[0].url).school.name == "N38")
        #expect(!names().contains { $0.contains(".half-") })
    }
    @Test func neverOverwritesWhatItCannotRead() throws {
        for bad in [Data("{\"format\":\"novrin-school-desk\",\"version\":9}".utf8), Data("rubbish".utf8), Data()] {
            let k = keeper()
            try bad.write(to: k.file)
            guard case .trouble(let t) = k.load() else { Issue.record("taken"); continue }
            #expect(throws: (any Error).self) { try k.save(sample, revision: 1) }
            #expect(try Data(contentsOf: k.file) == bad)
            if case .newer = t { #expect(throws: (any Error).self) { try k.setAside() } } else {
                let u = try #require(try k.setAside())
                #expect(try Data(contentsOf: u) == bad)
                _ = try k.save(sample, revision: 1)
                #expect(k.load() == .document(sample))
                try FileManager.default.removeItem(at: k.file)
                // The file is gone, but there was one
                #expect(k.load() == .missing)
            }
        }
    }
    @Test func changedByAnother() throws {
        let k = keeper()
        _ = k.load(); _ = try k.save(sample, revision: 1)
        var d = sample; d.school.name = "From elsewhere"
        let theirs = try FileFormat.encode(d)
        try theirs.write(to: k.file)
        let s = try k.save(sample, revision: 2)
        let kept = try #require(s.elsewhere)
        #expect(try Data(contentsOf: kept) == theirs)
    }
    @Test func password() throws {
        let k = keeper()
        _ = k.load(); var d = sample
        for n in 0..<3 { clock.now += 7200; d.school.name = "N\(n)"; _ = try k.save(d, revision: n) }
        #expect(k.copies().count == 2)
        let loose = try k.protect("a long secret 12", d, revision: 5).left
        #expect(loose.isEmpty)
        // Nothing on the disk can be read any more
        for n in names() where n.hasSuffix(Keeper.ending) { #expect(Lock.isProtected(try Data(contentsOf: folder.url.appendingPathComponent(n)))) }
        #expect(k.fits("a long secret 12") && !k.fits("another secret 1"))
        let j = keeper()
        #expect(j.load() == .locked)
        #expect(throws: (any Error).self) { try j.save(d, revision: 9) }
        #expect(j.unlock("wrong secret 123") == .trouble(.password))
        #expect(throws: (any Error).self) { try j.save(d, revision: 9) }
        #expect(j.unlock("a long secret 12") == .document(d))
        #expect(try j.read(j.copies()[0].url).school.name == "N1")
        // Another password: older copies open with the new one
        #expect(try j.protect("quite another 34", d, revision: 10).left.isEmpty)
        let i = keeper()
        #expect(i.unlock("quite another 34") == .document(d) && (try? i.read(i.copies()[0].url))?.school.name == "N1")
        // And without
        #expect(try i.protect(nil, d, revision: 11).left.isEmpty && keeper().load() == .document(d))
        for n in names() where n.hasSuffix(Keeper.ending) { #expect(!Lock.isProtected(try Data(contentsOf: folder.url.appendingPathComponent(n)))) }
    }
    /// Files that were kept beside the data are shut by the password too, also damaged ones, and come back as they were.
    @Test func nothingStaysOpen() throws {
        let k = keeper()
        _ = k.load(); _ = try k.save(sample, revision: 1)
        var d = sample; d.school.name = "Secret elsewhere"
        let theirs = try FileFormat.encode(d), broken = Data("{ Secret, broken".utf8)
        try theirs.write(to: k.file)
        let kept = try #require(try k.save(sample, revision: 2).elsewhere), damaged = folder.url.appendingPathComponent("school damaged 2026-01-01 10.00.00.\(Keeper.ending)")
        try broken.write(to: damaged)
        func open() throws -> [String] {
            try names().filter { n in
                guard n.hasSuffix(Keeper.ending) else { return false }
                return !Lock.isProtected(try Data(contentsOf: folder.url.appendingPathComponent(n)))
            }
        }
        // An older state would be left out, and the password with it
        #expect(throws: Refusal.self) { try k.protect("a long secret 12", sample, revision: 1) }
        #expect(!k.isProtected)
        #expect(try k.protect("a long secret 12", sample, revision: 3).left.isEmpty)
        #expect(try open().isEmpty)
        // Another program writes an open file over it
        try theirs.write(to: k.file)
        clock.now += 7200
        _ = try k.save(sample, revision: 4)
        #expect(try open().isEmpty)
        #expect(try k.read(kept).school.name == "Secret elsewhere")
        #expect(try k.protect(nil, sample, revision: 5).left.isEmpty)
        #expect(try Data(contentsOf: kept) == theirs && Data(contentsOf: damaged) == broken)
    }
    @Test func pipesAndFolders() throws {
        let k = keeper()
        mkfifo(k.file.path, 0o600)
        if case .unreadable = k.load() {} else { Issue.record("a pipe was read") }
        #expect(throws: (any Error).self) { try k.save(sample, revision: 1) }
    }
}

@Suite struct Tables {
    func list(_ s: String) throws -> PupilList { try PupilList(Data(s.utf8)) }

    @Test func readsColumns() throws {
        var s = Small(); let k = s.klass("1A")
        let l = try list("First name;Last name;Class;Date of birth;Parent;Phone\nṢọlá;Adé;1a;31.01.2015;Mrs Adé;0800\nTunde;Obi;2B;3.2.2014;;\n;;;;x;")
        #expect(l.columns == [.first, .last, .klass, .born, .guardian, .phone] && l.order == .dayMonth && !l.asksOrder && l.hasHead)
        let lines = l.lines(for: s.d, year: s.year)
        #expect(lines[0].pupil.first == "Ṣọlá" && lines[0].pupil.born == Day(2015, 1, 31) && lines[0].pupil.guardians == [Guardian(name: "Mrs Adé", phone: "0800")])
        #expect(lines[2].problems == ["There is no name"])
        var d = s.d
        let new = try PupilList.add(lines, to: &d, year: s.year, from: s.day(0), makes: false)
        #expect(new.count == 2 && d.pupils[id: new[0]]!.klass(on: s.day(5)) == k && d.pupils[id: new[1]]!.stays.isEmpty)
        d = s.d
        _ = try PupilList.add(lines, to: &d, year: s.year, from: s.day(0), makes: true)
        #expect(d.classes.map(\.name) == ["1A", "2B"])
        try Check.document(d)
    }
    @Test func dayOrderIsAsked() throws {
        var l = try list("Name,Born\nAda Obi,03/04/2015\nBen Eze,05/06/2015")
        let s = Small()
        #expect(l.asksOrder && l.lines(for: s.d, year: s.year)[0].problems.first?.contains("birthday") == true)
        l.order = .monthDay
        #expect(!l.asksOrder && l.lines(for: s.d, year: s.year)[0].pupil.born == Day(2015, 3, 4))
        #expect(l.lines(for: s.d, year: s.year)[0].pupil.last == "Obi")
        #expect(try !list("Name,Born\nAda Obi,03/14/2015").asksOrder)
        #expect(try list("Name,Born\nAda Obi,2015-04-03").lines(for: s.d, year: s.year)[0].pupil.born == Day(2015, 4, 3))
    }
    @Test func doubles() throws {
        var s = Small(); let k = s.klass("1"); _ = s.pupil("Ada", k)
        let l = try list("First name,Last name,Number\nada,TEST,\nBen,Obi,7\nCy,Obi,7\nBen,Obi,8")
        #expect(l.lines(for: s.d, year: s.year).map(\.isDouble) == [true, false, true, true])
    }
    @Test func evilFiles() throws {
        #expect(refusal { _ = try PupilList(Data(count: 21_000_000)) }.contains("20 MB"))
        #expect(refusal { _ = try list(String(repeating: "a\n", count: 100_010)) }.contains("100,000"))
        #expect(refusal { _ = try list(String(repeating: ",", count: 60)) }.contains("50 columns"))
        #expect(refusal { _ = try PupilList(Data([0, 1, 2, 0, 0, 0, 9])) }.contains("plain text"))
        let s = Small(), long = String(repeating: "x", count: 500)
        let line = try list("Name,Class\n\"\(long)\u{202E}\u{7}\",1").lines(for: s.d, year: s.year)[0]
        #expect(line.pupil.last.count == 200 && line.hints.count == 1)
        // One quotation mark that is never closed does not swallow the lines after it
        #expect(try list("Name\n\"Ada\nBen\nCy").lines(for: s.d, year: s.year).count == 3)
    }
    @Test func formulasAndBack() throws {
        #expect(["=1+1", "+49", "-5", "@x", " =2", "'=3", "Ada", "'n"].map(Export.safe) == ["'=1+1", "'+49", "'-5", "'@x", "' =2", "''=3", "Ada", "'n"])
        for s in ["=1+1", "'=1", "''x", "+49 1", "a;b", "say \"hi\"", "two\nlines", "Ọ̀ṣun"] {
            for comma in [true, false] {
                let t = try CSV(Export.file([["x", "y"], [s, "z"]], comma: comma), separator: comma ? ";" : ",")
                #expect(t.rows[1].cells == [s, "z"], "\(s)")
            }
        }
    }
    @Test func exportsAndReadsBack() throws {
        let d = Sample.document(plan: false), files = Export.all(d, term: d.years[0].terms[1].id, today: Sample.today)
        #expect(files.map(\.name) == ["Pupils.csv", "Classes of pupils.csv", "Marks.csv", "Homework.csv", "Attendance.csv", "Timetables.csv", "Results Second Term.csv"])
        // The pupils come back as they were
        let l = try PupilList(files[0].data)
        #expect(l.columns.allSatisfy { $0 != .skip })
        var e = Start.document(); let y = Year(id: e.number(), name: "Y", from: Day(2026, 9, 7)!, to: Day(2027, 7, 1)!); e.years.put(y)
        let new = try PupilList.add(l.lines(for: e, year: y.id), to: &e, year: y.id, from: y.from, makes: true)
        let was = Names.sorted(Array(d.pupils))
        #expect(new.count == was.count)
        for (a, i) in zip(was, new) {
            let b = e.pupils[id: i]!
            #expect(a.first == b.first && a.last == b.last && a.number == b.number && a.born == b.born && a.guardians == b.guardians && a.note == b.note)
            #expect(a.klass(on: Sample.today).flatMap { d.classes[id: $0]?.name } == b.klass(on: Sample.today).flatMap { e.classes[id: $0]?.name })
        }
        // Every mark is there once, with its kind
        let marks = try CSV(files[2].data).rows
        #expect(marks.count - 1 == d.courses.reduce(0) { $0 + $1.works.reduce(0) { $0 + $1.marks.count } })
        #expect(marks.contains { $0.cells[11] == "0" && $0.cells[12] == "" } && marks.contains { $0.cells[11] == "" && $0.cells[12] == "missing" } && marks.contains { $0.cells[12] == "excused" })
    }
}
