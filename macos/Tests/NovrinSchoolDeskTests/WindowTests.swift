import AppKit
import SchoolCore
import SwiftUI
import Testing
@testable import NovrinSchoolDesk

@MainActor private final class Clock { var now = Sample.today.noon(in: .gmt) }
/// The real tables in a window that is never shown.
@MainActor struct WindowTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-school-desk-window-\(UUID().uuidString)")
    private func model(_ c: Clock) throws -> DeskModel {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let k = Keeper(folder: folder, rounds: 10_000)
        try FileFormat.encode(Sample.document()).write(to: k.file)
        return DeskModel(keeper: k, world: World(now: { MainActor.assumeIsolated { c.now } }, zone: { .gmt }))
    }
    func clean() { try? FileManager.default.removeItem(at: folder) }
    func body(_ v: NSView) -> BoardBody? { if let b = v as? BoardBody { return b }; for s in v.subviews { if let b = body(s) { return b } }; return nil }
    func host(_ v: some View) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1300, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: v); w.contentView?.layoutSubtreeIfNeeded(); return w
    }
    func settle(_ w: NSWindow) async { for _ in 0..<15 { try? await Task.sleep(for: .milliseconds(20)); w.contentView?.layoutSubtreeIfNeeded() } }
    func key(_ s: String, _ c: UInt16 = 0) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c)! }

    /// The app stays open over midnight: what is typed goes to the day that is shown, for the pupil that is shown.
    @Test func overnight() async throws {
        defer { clean() }
        let c = Clock(), m = try model(c)
        m.section = .attendance
        let w = host(AttendancePage(model: m).environment(m)); await settle(w)
        let b = try #require(body(w.contentView!)), d1 = m.day, k = m.klass!.id
        func reg(_ d: Day) -> [Int: String] { Dictionary(uniqueKeysWithValues: (m.document.classes[id: k]!.registers.first { $0.day == d && $0.course == 0 }?.entries.all ?? []).map { (Int($0.pupil), "\($0.value.state)") }) }
        c.now += 86_400
        // Somebody is typing just now: the page stays as it is
        m.used()
        #expect(!m.newDay() && m.day == d1)
        #expect(m.newDay(now: true) && m.day == d1.adding(days: 1) && m.toast?.text.contains("new day") == true)
        await settle(w)
        #expect(b.board.key.hasSuffix(m.day.text))
        let before = reg(d1), rows = b.board.rows.prefix(3).map(\.id)
        for s in ["l", "a", "l"] { b.keyDown(with: key(s)); await settle(w) }
        #expect(reg(d1) == before)
        #expect(rows.map { reg(m.day)[Int($0)] } == ["late", "absent", "late"])
    }
    @Test func clickOnResultInClosedTerm() async throws {
        defer { clean() }
        let c = Clock(), m = try model(c)
        m.section = .marks
        let t = m.year!.terms.first { t in !t.isClosed && m.document.courses.contains { c in c.works.contains { w in w.term == t.id } } } ?? m.term!
        for x in m.year!.terms where !x.isClosed && x.from <= t.from { try m.edit { try $0.close(x.id, at: m.moment) } }
        m.termID = t.id
        for co in m.courses where co.works.contains(where: { $0.term == t.id }) { m.courseID = co.id; break }
        #expect(m.term!.isClosed)
        let w = host(MarksPage(model: m).environment(m)); await settle(w)
        let b = try #require(body(w.contentView!))
        b.keyDown(with: key("1", 18))
        #expect(b.isTyping)
        let x = b.board.columns.dropLast().reduce(0) { $0 + $1.width } + 10
        b.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: b.convert(CGPoint(x: x, y: 5), to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        #expect(m.sheet?.id.hasPrefix("correct") == true && m.lossOnQuit != nil)
        // The same with the heading of a work
        m.sheet = nil
        b.keyDown(with: key("1", 18))
        #expect(b.isTyping)
        #expect(!m.mayLeave() && m.sheet?.id.hasPrefix("correct") == true)
    }
    @Test func quitWithRefused() async throws {
        defer { clean() }
        let c = Clock(), m = try model(c)
        m.section = .marks
        let w = host(MarksPage(model: m).environment(m)); await settle(w)
        let b = try #require(body(w.contentView!)), r = m.editor.revision
        for s in ["9", "9", "9", "9"] { b.keyDown(with: key(s)) }
        #expect(!m.mayLeave() && m.messages.count == 1 && m.editor.revision == r)
        // It was said; the next time nothing holds the app
        #expect(m.mayLeave())
    }
    @Test func covered() async throws {
        defer { clean() }
        let c = Clock(), m = try model(c)
        try await m.protect(old: "", new: "a long pass phrase here")
        m.section = .attendance
        let w = host(RootView(model: m, files: Files(m))); await settle(w)
        let b = try #require(body(w.contentView!))
        m.cover(); await settle(w)
        #expect(m.isCovered)
        w.recalculateKeyViewLoop()
        var reached = false
        for _ in 0..<40 { w.selectNextKeyView(nil); if w.firstResponder === b { reached = true; break } }
        let r = m.editor.revision
        b.keyDown(with: key("l")); b.keyDown(with: key("a"))
        #expect(!reached && !b.acceptsFirstResponder && m.editor.revision == r)
    }
}
