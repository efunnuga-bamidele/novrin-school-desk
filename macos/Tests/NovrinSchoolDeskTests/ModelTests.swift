import AppKit
import PDFKit
import SchoolCore
import Testing
@testable import NovrinSchoolDesk

/// The app's side of the promises: nothing is lost on the way, and nothing is changed that was not seen.
@MainActor struct ModelTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-school-desk-model-\(UUID().uuidString)")
    private var world: World { World(now: { Sample.today.noon(in: .gmt) }, zone: { .gmt }) }
    private func model(_ d: SchoolCore.Document? = Sample.document()) throws -> DeskModel {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let k = Keeper(folder: folder)
        if let d, !FileManager.default.fileExists(atPath: k.file.path) { try FileFormat.encode(d).write(to: k.file) }
        let m = DeskModel(keeper: k, world: world)
        m.load()
        return m
    }
    private var file: URL { Keeper(folder: folder).file }
    private var other: URL { folder.appendingPathExtension("files") }
    private func disk() throws -> SchoolCore.Document { try FileFormat.decode(Data(contentsOf: file)) }
    private func lock(_ on: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: folder.path) }
    private func clean() { try? lock(false); try? FileManager.default.removeItem(at: folder); try? FileManager.default.removeItem(at: other) }
    private func wait(_ check: () -> Bool) async -> Bool { for _ in 0..<1_500 { if check() { return true }; try? await Task.sleep(for: .milliseconds(10)) }; return check() }
    private func note(_ m: DeskModel, _ s: String) { m.attempt { try $0.change("Note") { d in var p = d.pupils.first!; p.note = s; d.pupils.put(p) } } }

    @Test func changesAreSavedByThemselves() async throws {
        defer { clean() }
        let m = try model()
        note(m, "new")
        #expect(!m.isSaved)
        #expect(await wait { m.isSaved })
        #expect(try disk() == m.document && m.document.pupils.first?.note == "new")
    }
    @Test func aFailedSaveIsSaidAndTriedAgain() throws {
        defer { clean() }
        let m = try model()
        try lock(true)
        note(m, "new")
        #expect(!m.saveNow())
        #expect(m.saveProblem != nil && !m.isSaved)
        try lock(false)
        #expect(m.saveNow() && m.saveProblem == nil)
        #expect(try disk() == m.document)
    }
    @Test func aDamagedOrNewerFileIsNotTouched() throws {
        defer { clean() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (text, mayReplace) in [("{\"format\":", true), ("{\"format\":\"novrin-school-desk\",\"version\":999}", false)] {
            try Data(text.utf8).write(to: file)
            let m = try model(nil)
            #expect(m.fault?.mayReplace == mayReplace)
            note(m, "x")
            m.saveNow()
            #expect(try Data(contentsOf: file) == Data(text.utf8))
        }
    }
    @Test func aMarkInAClosedTermWaitsForItsReason() throws {
        defer { clean() }
        let m = try model()
        m.termID = m.year!.terms[0].id
        let t = m.term!, c = m.courses[0], w = c.works.first { $0.term == t.id }!, p = m.document.pupils(of: c.klass, on: t.to)[0].id, before = m.document
        #expect(t.isClosed)
        #expect(try m.enter("Mark", in: t, "x") { try $0.set(.points(100), pupil: p, work: w.id, course: c.id) } == false)
        #expect(m.document == before)
        guard case .correct = m.sheet else { Issue.record("no question"); return }
        // A second one does not push the first away
        #expect(throws: Refusal.self) { try m.enter("Mark", in: t, "y") { try $0.set(.points(200), pupil: p, work: w.id, course: c.id) } }
        #expect(m.document == before)
        // The same mark again is no change and needs no reason
        m.sheet = nil
        #expect(try m.enter("Mark", in: t, "z") { try $0.set(w.marks[p], pupil: p, work: w.id, course: c.id) })
        #expect(m.sheet == nil && m.document == before)
    }
    @Test func theBookFollowsEveryChange() throws {
        defer { clean() }
        let m = try model()
        let c = m.course!, t = m.term!, w = c.works.first { $0.term == t.id }!, p = m.document.pupils(of: c.klass, on: m.today)[0].id
        let old = m.book!.result(p, subject: c.subject)
        m.attempt { try $0.change("x") { try $0.set(.points(0), pupil: p, work: w.id, course: c.id) } }
        #expect(m.book!.result(p, subject: c.subject)?.exact != old?.exact)
        #expect(m.book!.result(p, subject: c.subject) == Book(m.document, term: t.id)?.result(p, subject: c.subject))
        m.undo()
        #expect(m.book!.result(p, subject: c.subject) == old)
    }
    @Test func theUndoButtonTakesBackOnlyItsOwnStep() throws {
        defer { clean() }
        let m = try model()
        m.attempt("one") { try $0.change("one") { d in var p = d.pupils.first!; p.note = "one"; d.pupils.put(p) } }
        let button = m.toast?.run
        note(m, "two")
        button?()
        #expect(m.document.pupils.first?.note == "two")
    }
    @Test func aCopyBringsEverythingBackAndNothingIsRestoredOverUnsavedWork() async throws {
        defer { clean() }
        let m = try model(), files = Files(m), kept = m.document
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let copy = other.appendingPathComponent("copy.novrinschool")
        files.saveCopy(to: copy)
        #expect(await wait { !m.isBusy && FileManager.default.fileExists(atPath: copy.path) })
        m.attempt { try $0.removeYear(m_year) }
        note(m, "later")
        try lock(true)
        #expect(throws: Refusal.self) { try m.restore(.init(name: "x", document: kept)) }
        #expect(m.document.pupils.first?.note == "later")
        try lock(false)
        try await m.ask(toRestore: copy, name: "copy")
        guard case .restore(let r)? = m.sheet else { Issue.record("no question"); return }
        _ = try m.restore(r)
        #expect(m.document == kept)
        #expect(try disk() == kept)
        m.undo()
        #expect(m.document.pupils.first?.note == "later")
    }
    private var m_year: ID { Sample.document().years.first!.id }
    @Test func aPasswordCoversAndOpensAndTheFileIsUnreadable() async throws {
        defer { clean() }
        let m = try model()
        let words = "five invented words here"
        await #expect(throws: (any Error).self) { try await m.protect(old: "", new: "short") }
        try await m.protect(old: "", new: words)
        #expect(m.isProtected)
        #expect(try Data(contentsOf: file).range(of: Data("Coker".utf8)) == nil)
        m.cover()
        #expect(m.isCovered && !m.isOpen)
        #expect(await m.unlock("wrong words") != nil && m.isCovered)
        #expect(await m.unlock(words) == nil && m.isOpen)
        // A second start: nothing is shown before the password
        let n = try model(nil)
        #expect(n.isLocked && n.document.pupils.isEmpty)
        note(n, "x"); n.saveNow()
        #expect(await n.unlock(words) == nil)
        #expect(n.document == m.document)
        await #expect(throws: Refusal.self) { try await n.protect(old: "wrong words", new: nil) }
        try await n.protect(old: words, new: nil)
        #expect(try disk() == n.document)
    }
    @Test func aListIsSeenBeforeItIsAdded() async throws {
        defer { clean() }
        let m = try model(), files = Files(m), before = m.document
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let u = other.appendingPathComponent("list.csv")
        try Data("Last name,First name,Class\nNew,Nia,JSS 1A\n".utf8).write(to: u)
        files.readList(u)
        #expect(await wait { m.sheet != nil })
        guard case .list? = m.sheet else { Issue.record("no list"); return }
        #expect(m.document == before)
    }
    @Test func strangeFilesAreRefused() async throws {
        defer { clean() }
        let m = try model(), files = Files(m), before = m.document
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let u = other.appendingPathComponent("x.png")
        try Data("no picture".utf8).write(to: u)
        files.readLogo(u)
        #expect(await wait { !m.messages.isEmpty || m.toast != nil })
        files.openCopy(u)
        #expect(await wait { !m.isBusy && m.messages.count > 1 })
        #expect(m.document == before && m.sheet == nil)
    }
    @Test func tablesGoIntoAFolderOfTheirOwn() async throws {
        defer { clean() }
        let m = try model(), files = Files(m)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        for n in 1...2 {
            files.saveTables(in: other)
            #expect(await wait { !m.isBusy && ((try? FileManager.default.contentsOfDirectory(atPath: other.path))?.count ?? 0) == n })
        }
    }
    @Test func theCardsAreThoseOfThePupilsShown() async throws {
        defer { clean() }
        let m = try model(), files = Files(m)
        m.termID = m.year!.terms[0].id
        let roll = m.book!.roll(m.klass!.id)
        m.pupilID = roll[2].id
        let one = await files.cards(whole: false), all = await files.cards(whole: true)
        let text = PDFDocument(data: one!.data)?.string ?? "", number = m.document.pupils[id: roll[2].id]!.number
        #expect(text.contains(number) && !text.contains(m.document.pupils[id: roll[1].id]!.number))
        #expect((PDFDocument(data: all!.data)?.pageCount ?? 0) >= roll.count)
        // Of a pupil who is not in this class: the card that the page shows then, the first of the class
        m.pupilID = m.document.pupils.first { p in !roll.contains { $0.id == p.id } }?.id
        let first = await files.cards(whole: false)
        #expect(PDFDocument(data: first!.data)?.string?.contains(m.document.pupils[id: roll[0].id]!.number) == true)
    }
}
