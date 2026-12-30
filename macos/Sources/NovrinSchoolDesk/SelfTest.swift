#if DEBUG
import AppKit
import PDFKit
import SchoolCore
import SwiftUI

/// `NOVRIN_SELFTEST=<empty folder>` drives the real window through its own fields, buttons, menus and keys with invented data, and quits. Exit code 0 when everything was right.
/// The windows are transparent, and nothing outside the folder is touched.
@MainActor enum SelfTest {
    nonisolated static let folder = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    /// `NOVRIN_PART` is 1, 2 or 3 to run the parts beside each other.
    private static let part = ProcessInfo.processInfo.environment["NOVRIN_PART"]
    private static var bad = 0, checks = 0, started = Date.now, mayEnd = false, asked = Date.now
    private static var awake: (any NSObjectProtocol)?

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        guard let folder else { return false }
        if ProcessInfo.processInfo.environment["NOVRIN_CRASH"] != nil { crash(app); return true }
        started = .now
        // Its windows cannot be seen: without this macOS may slow the whole app down
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Self-test")
        // Not on the main thread: it also ends an app that hangs
        let limit = part == nil ? 110.0 : 58
        DispatchQueue.global().asyncAfter(deadline: .now() + limit) { print("BAD  done within \(Int(limit)) s"); fflush(stdout); _exit(1) }
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didUpdateNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: nil) { n in
                let w = n.object as? NSWindow
                MainActor.assumeIsolated { if let w, w.alphaValue > 0 { w.alphaValue = 0; w.ignoresMouseEvents = true } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated {
                say("quitting saves the last key, in \(Int(Date.now.timeIntervalSince(asked) * 1000)) ms", mayEnd && disk(app)?.pupils.contains { $0.note == "The very last" } == true)
                sum()
            }
        }
        Task { await run(app, folder); say("the app ends by itself", false); sum() }
        return true
    }
    private static func sum() -> Never {
        print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong", String(format: "in %.1f s", Date.now.timeIntervalSince(started)))
        fflush(stdout)
        exit(bad == 0 ? 0 : 1)
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what, String(format: "(%.1f)", Date.now.timeIntervalSince(started))); fflush(stdout) }
    @discardableResult private static func wait(_ s: Double = 4, _ check: () -> Bool) async -> Bool {
        let end = Date.now + s
        while Date.now < end { if check() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return check()
    }
    private static func expect(_ what: String, _ check: () -> Bool) async { say(what, await wait(4, check)) }
    private static func disk(_ app: AppDelegate) -> Document? { try? FileFormat.decode(Data(contentsOf: app.model.keeper.file)) }

    // MARK: The window, as VoiceOver reads it

    private static func children(_ e: AnyObject) -> [AnyObject] { (e.accessibilityChildren?() ?? []).map { $0 as AnyObject } }
    private static func strings(_ e: AnyObject) -> [String] {
        ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { n in
            let s = NSSelectorFromString(n)
            return e.responds(to: s) ? e.perform(s)?.takeUnretainedValue() as? String : nil
        }.map { $0.replacingOccurrences(of: "\u{a0}", with: " ") }
    }
    private static func all(_ e: AnyObject) -> [AnyObject] { [e] + children(e).flatMap(all) }
    private static func shows(_ s: String, _ w: NSWindow) -> Bool { w.contentView.map { all($0).flatMap(strings).contains { $0.contains(s) } } ?? false }
    private static func control(_ name: String, _ w: NSWindow) -> AnyObject? {
        w.contentView.flatMap { all($0).first { let r = $0.accessibilityRole?() ?? nil; return (r == .button || r == .checkBox || r == .radioButton) && strings($0).contains(name) } }
    }
    private static func isOn(_ name: String, _ w: NSWindow) -> Bool { control(name, w)?.isAccessibilityEnabled?() == true }
    private static func press(_ name: String, _ w: NSWindow) async {
        guard await wait(4, { isOn(name, w) }) else { return say("there is “\(name)” to press", false) }
        // From the run loop, as a click comes
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { _ = control(name, w)?.accessibilityPerformPress?() } }
        try? await Task.sleep(for: .milliseconds(120))
    }
    private static func views<T: NSView>(_ v: NSView?, _ type: T.Type) -> [T] { v.map { [($0 as? T)].compactMap(\.self) + $0.subviews.flatMap { views($0, type) } } ?? [] }
    /// The window on top: a question, or the app.
    private static func top(_ w: NSWindow) -> NSWindow { w.attachedSheet ?? w }

    // MARK: Fields and keys

    private static func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) async {
        // Built as the keyboard's own, with the letters macOS makes of them; it is not sent to the system
        let c = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        c.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        if NSApp.mainMenu?.performKeyEquivalent(with: NSEvent(cgEvent: c)!) != true { say("the menu has the key \(code)", false) }
        try? await Task.sleep(for: .milliseconds(100))
    }
    /// Key by key into the field with this name for VoiceOver.
    private static func type(_ text: String, into field: String, _ w: NSWindow) async {
        func find() -> NSTextField? { views(w.contentView, NSTextField.self).first { f in f.isEditable && (f.accessibilityLabel() == field || f.accessibilityLabel()?.hasPrefix(field + ", ") == true || f.placeholderString == field || f.placeholderAttributedString?.string == field) } }
        // The fields get their names when the tree is read
        guard await wait(4, { _ = shows(field, w); return find() != nil }), let f = find() else { return say("there is a field “\(field)”", false) }
        w.makeFirstResponder(f)
        let e = f.currentEditor() as? NSTextView
        e?.selectAll(nil)
        if text.isEmpty { e?.deleteBackward(nil) }
        // A very long text is pasted
        for c in text.count > 100 ? [text] : text.map(String.init) { e?.insertText(c, replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(4)) }
        try? await Task.sleep(for: .milliseconds(100))
    }
    /// In a menu that shows what is chosen.
    private static func choose(_ title: String, _ w: NSWindow, of name: String = "", last: Bool = false) async {
        func find() -> (NSPopUpButton, Int)? {
            let l = views(w.contentView, NSPopUpButton.self).filter { name.isEmpty || $0.accessibilityLabel()?.hasPrefix(name) == true }.compactMap { p -> (NSPopUpButton, Int)? in p.menu?.update(); return p.menu?.items.firstIndex { $0.title == title }.map { (p, $0) } }
            return last ? l.last : l.first
        }
        guard await wait(4, { find() != nil }), let (p, n) = find() else { return say("a menu has “\(title)”", false) }
        p.menu?.performActionForItem(at: n)
        try? await Task.sleep(for: .milliseconds(150))
    }
    /// A day, typed into its field.
    private static func day(_ d: Day, into field: String, _ w: NSWindow) async {
        func find() -> NSDatePicker? { views(w.contentView, NSDatePicker.self).first { $0.accessibilityLabel() == field } ?? views(w.contentView, NSDatePicker.self).first }
        guard await wait(4, { _ = shows(field, w); return find() != nil }), let p = find() else { return say("there is a day “\(field)”", false) }
        p.dateValue = d.noon(in: .gmt)
        p.sendAction(p.action, to: p.target)
        try? await Task.sleep(for: .milliseconds(80))
    }
    private static func busy() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }

    /// A second app that is killed soon after a change.
    private static func crash(_ app: AppDelegate) {
        app.model.attempt { try $0.change("x") { d in var p = d.pupils.first!; p.note = "Before the crash"; d.pupils.put(p) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { kill(getpid(), SIGKILL) }
    }
    private static func second(_ folder: URL, _ more: [String: String]) -> Process {
        let p = Process()
        p.executableURL = Bundle.main.executableURL
        p.environment = ProcessInfo.processInfo.environment.merging(["NOVRIN_SELFTEST": folder.path].merging(more) { $1 }) { $1 }
        p.standardOutput = FileHandle.nullDevice
        try! p.run()
        return p
    }
    /// Opens a form from the window.
    private static func open(_ button: String, _ w: NSWindow) async { await press(button, w); if !(await wait(4, { w.attachedSheet != nil })) { say("“\(button)” opens its form", false) } }
    private static func closed(_ w: NSWindow) async -> Bool { await wait(4) { w.attachedSheet == nil } }

    /// Return, straight after the last key, as a quick typist does it.
    private static func enter(_ w: NSWindow) async {
        let c = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true)!
        c.flags = []
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        if !w.performKeyEquivalent(with: e) { w.firstResponder?.keyDown(with: e) }
        try? await Task.sleep(for: .milliseconds(60))
    }
    /// Opens the search of a field that asks for a place or a part, and takes the only one that fits.
    private static func find(_ title: String, now: String, _ query: String, _ name: String, _ w: NSWindow) async {
        await press("\(title), \(now)", w)
        await type(query, into: "Search for \(title.lowercased())", w)
        await press(name, w)
    }

    private static func run(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window
        say("nothing real is touched", m.keeper.folder.path.hasPrefix(root.path))
        w.setFrameAutosaveName("")
        // SwiftUI fills its tree for VoiceOver only when asked; this is for this app alone
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.makeKeyAndOrderFront(nil)
        await expect("the list shows the school", { shows("Chidinma Coker", w) && shows("52 pupils", w) })
        if part == nil || part == "1" { await use(app, root) }
        if part == nil || part == "2" { await sizes(app) }
        if part == nil || part == "3" { await endure(app, root) } else { sum() }
    }

    /// Keys straight into the table, as the keyboard sends them.
    private static func keys(_ text: String, _ w: NSWindow) async {
        guard await wait(4, { views(w.contentView, BoardBody.self).contains { $0.isCurrent } }), let b = views(w.contentView, BoardBody.self).first(where: \.isCurrent) else { return say("there is a table", false) }
        if w.firstResponder !== b { w.makeFirstResponder(b) }
        let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "<": 123, ">": 124, "v": 125, "^": 126, "#": 51, "!": 53]
        for c in text {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: String(c), charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: codes[c] ?? 0)!
            w.firstResponder?.keyDown(with: e)
        }
        try? await Task.sleep(for: .milliseconds(60))
    }
    private static func control(_ w: NSWindow, prefix: String) -> AnyObject? { w.contentView.flatMap { all($0).first { ($0.accessibilityRole?() ?? nil) == .button && strings($0).contains { $0.hasPrefix(prefix) } } } }
    /// A cell of the table: its first press chooses it, or opens what it shows.
    private static func cell(_ words: String, _ w: NSWindow) async {
        guard await wait(4, { control(w, prefix: words) != nil }) else { return say("there is a cell “\(words)”", false) }
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { _ = control(w, prefix: words)?.accessibilityPerformPress?() } }
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// Everything a teacher does, with a school of their own.
    private static func use(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window
        m.attempt { try $0.replaceAll(with: Start.document()) }
        await press("Show the Example", w)
        await expect("the example comes with one click", { m.document.pupils.count == 52 && shows("Chidinma Coker", w) })
        await key(6)
        await expect("⌘Z takes it away", { m.document.pupils.isEmpty && shows("To begin", w) })

        // A year, a teacher, a class with a subject
        await open("Make a Year…", w)
        await type("Year One", into: "Name of the year", top(w))
        await press("Make Year", top(w))
        await expect("a year with three terms", { m.document.years.first?.terms.count == 3 && m.document.years.first?.name == "Year One" && w.attachedSheet == nil })
        m.section = .school
        await open("New Teacher…", w)
        await type("Tola Test", into: "Name", top(w))
        await press("Add Teacher", top(w))
        _ = await closed(w)
        if m.document.subjects.isEmpty {
            await open("New Subject…", w); await type("Reading", into: "Name", top(w)); await press("Add Subject", top(w)); _ = await closed(w)
        }
        await key(45, [.command, .shift])
        await wait { w.attachedSheet != nil }
        await type("1a", into: "Name", top(w))
        await find("Class teacher", now: "Nobody", "tola", "Tola Test", top(w))
        await enter(top(w))
        await expect("a class", { m.document.classes.first?.name == "1a" && m.document.classes.first?.teacher != 0 && w.attachedSheet == nil })
        await open("Add a Subject…", w)
        await press("Add Subject", top(w))
        await expect("with a subject", { m.document.courses.count == 1 && w.attachedSheet == nil })

        // Pupils
        for (a, b) in [("Ayọ̀", "Ẹlẹ́yẹlé"), ("Bola", "Test"), ("Chi", "Zed")] {
            await open("New Pupil…", w)
            await type(a, into: "First name", top(w)); await type(b, into: "Last name", top(w))
            await enter(top(w))
            _ = await closed(w)
        }
        let y = m.year!, k = m.document.classes.first!.id
        await expect("three pupils are in the class", { m.document.pupils(of: k, on: m.today).map(\.last) == ["Ẹlẹ́yẹlé", "Test", "Zed"] })
        let ids = m.document.pupils(of: k, on: m.today).map(\.id)

        // Marks
        await key(17)
        await wait { w.attachedSheet != nil }
        await type("Quiz", into: "Title", top(w))
        await type("0", into: "Highest points", top(w))
        await expect("no work of 0 points", { !isOn("Add Work", top(w)) })
        await type("20", into: "Highest points", top(w))
        await enter(top(w))
        func works() -> [Work] { m.document.courses.first!.works }
        await expect("a work of 20 points", { works().first?.highest == 2000 && w.attachedSheet == nil })
        // Without a pause, and the last entry is not finished with Return
        await keys("17.5\r21\r", w)
        await expect("more than the highest is refused, and stays to be put right", { works()[0].marks[ids[0]] == .points(1750) && works()[0].marks[ids[1]] == nil && m.toast != nil })
        await keys("#\rme", w)
        await expect("2 is no 21; M and E at once", { works()[0].marks[ids[1]] == .points(200) && works()[0].marks[ids[2]] == .excused })
        await keys("^0\r^^4", w)
        await key(2)
        await expect("0 is 0, and what is being typed is taken when the page changes", { works()[0].marks[ids[1]] == .points(0) && works()[0].marks[ids[2]] == .excused && works()[0].marks[ids[0]] == .points(400) && m.section == .attendance })
        await expect("on the disk by themselves", { disk(app) == m.document })
        let b = m.book!, s = m.document.courses.first!.subject
        say("results: 20, 0 and none", b.result(ids[0], subject: s)?.rounded == 2000 && b.result(ids[1], subject: s)?.rounded == 0 && b.result(ids[2], subject: s)?.rounded == nil)
        m.section = .marks
        await cell("Ayọ̀ Ẹlẹ́yẹlé, Result", w)
        await expect("a click on a result explains it", { w.attachedSheet != nil && shows("Quiz", top(w)) && shows("4 of 20", top(w)) && shows("20 %", top(w)) })
        await press("Done", top(w))
        _ = await closed(w)

        // Attendance
        m.section = .attendance
        await expect("the register is there", { control(w, prefix: "Ayọ̀ Ẹlẹ́yẹlé, Day") != nil })
        await keys("a1", w)
        await cell("Everybody else present: Day", w)
        let day = m.today
        func here(_ p: ID) -> Presence? { m.document.classes.first!.registers.first { $0.day == day }?.entries[p] }
        await expect("absent, absent with a reason, the rest present", { here(ids[0]) == Presence(.absent) && here(ids[1]) == Presence(.absent, reason: m.document.reasons[0].id) && here(ids[2]) == Presence(.present) })

        // Homework
        await key(40)
        await wait { w.attachedSheet != nil }
        await type("Page 5", into: "Title", top(w))
        await enter(top(w))
        await expect("a homework", { m.document.courses.first!.homework.count == 1 && w.attachedSheet == nil })
        say("the new table has the keys by itself", (w.firstResponder as? BoardBody)?.isCurrent == true)
        await keys("iln", w)
        say("and nothing went into the register of the page before", here(ids[0]) == Presence(.absent) && here(ids[1]) == Presence(.absent, reason: m.document.reasons[0].id))
        await expect("handed in, late, not in", { ids.map { m.document.courses.first!.homework[0].done[$0] } == [.yes, .late, .no] })

        // A timetable
        m.section = .timetable
        await open("New Timetable…", w)
        await press("Make Timetable", top(w))
        await expect("a timetable", { m.plan != nil && w.attachedSheet == nil })
        await open("Wanted Lessons…", w)
        let subject = m.document.subjects[id: m.document.courses.first!.subject]!.name
        await press("Add wanted lessons of \(subject)", top(w))
        await type("5", into: "Lessons of \(subject)", top(w))
        await press("Save", top(w))
        _ = await closed(w)
        await open("Suggest…", w)
        await press("Look for One", top(w))
        await expect("one is found", { shows("all 5 lessons", top(w)) })
        say("and nothing is used without asking", m.plan?.lessons.isEmpty == true)
        await press("Use It", top(w))
        await expect("five lessons on five days", { Set(m.plan!.lessons.map(\.day)).count == 5 && w.attachedSheet == nil })
        let l = m.plan!.lessons[0]
        m.sheet = .lesson(Lesson(course: l.course, teacher: l.teacher, room: l.room, day: l.day, period: l.period, weeks: l.weeks), m.plan!.id)
        await wait { w.attachedSheet != nil }
        await expect("a clash is said before it is made", { shows("1a has two lessons at once", top(w)) })
        await press("Add Lesson", top(w))
        await expect("and afterwards too", { m.clashes(m.plan!).isEmpty == false && shows("clash", w) && w.attachedSheet == nil })
        await key(6)
        await expect("undone", { shows("No clashes", w) })

        // The report card, a closed term, a correction
        m.section = .reports
        m.pupilID = ids[0]
        try? await Task.sleep(for: .milliseconds(150))
        await open("Remarks…", w)
        await type("Reads well.", into: "Class teacher", top(w))
        await press("Save", top(w))
        await expect("a remark", { m.document.remark(0, pupil: ids[0], term: m.term!.id) == "Reads well." && w.attachedSheet == nil })
        let t = m.term!.id
        m.termID = t
        await wait { m.document.years[0].terms.contains { $0.id == t } }
        for x in m.document.years[0].terms.sorted(by: { $0.from < $1.from }) where x.from < m.term!.from { m.attempt { try $0.close(x.id, at: 1) } }
        await open("Close \(m.term!.name)…", w)
        await press("Close Term", top(w))
        await expect("the term is closed", { m.term?.isClosed == true && w.attachedSheet == nil })
        guard let closedBook = m.book else { return say("a book", false) }
        m.section = .marks
        await cell("Ayọ̀ Ẹlẹ́yẹlé, Quiz", w)
        await keys("10\r", w)
        await expect("a mark in a closed term asks for a reason first", { w.attachedSheet != nil && shows("is closed", top(w)) && works()[0].marks[ids[0]] == .points(400) })
        await press("Cancel", top(w))
        _ = await closed(w)
        say("without a reason nothing changes", works()[0].marks[ids[0]] == .points(400) && m.book?.overall(ids[0]) == closedBook.overall(ids[0]))
        await cell("Ayọ̀ Ẹlẹ́yẹlé, Quiz", w)
        await keys("10\r", w)
        await wait { w.attachedSheet != nil }
        await type("Added up wrongly", into: "Reason", top(w))
        await enter(top(w))
        await expect("with a reason it is noted", { works()[0].marks[ids[0]] == .points(1000) && m.term!.log.contains { $0.reason == "Added up wrongly" && $0.pupil == ids[0] } && m.book?.result(ids[0], subject: s)?.rounded == 5000 })
        m.section = .reports
        m.pupilID = ids[0]
        let one = await app.files.cards(whole: false), whole = await app.files.cards(whole: true)
        say("report cards as PDF, one and three", PDFDocument(data: one?.data ?? Data())?.pageCount == 1 && PDFDocument(data: whole?.data ?? Data())?.pageCount == 3)
        let text = PDFDocument(data: one?.data ?? Data())?.string ?? ""
        say("the card has the name, the mark, the remark and the correction", ["Ẹlẹ́yẹlé", "50", "Reads well.", "Added up wrongly"].allSatisfy { text.filter { !$0.isWhitespace }.precomposedStringWithCanonicalMapping.contains($0.filter { !$0.isWhitespace }.precomposedStringWithCanonicalMapping) })

        // A list from another program
        m.section = .pupils
        let list = root.appendingPathComponent("list.csv")
        try! Data("Last name;First name;Class;Phone\nNew;Nia;1a;=1+1\nOld;Obi;2b;5\n".utf8).write(to: list)
        app.files.readList(list)
        await wait { w.attachedSheet != nil }
        await expect("the preview shows who comes", { shows("Nia New", top(w)) && m.document.pupils.count == 3 })
        await press("Add 2 Pupils", top(w))
        await expect("two pupils and a new class", { m.document.pupils.count == 5 && m.document.classes.count == 2 && w.attachedSheet == nil })
        // Another class, and nothing is lost
        m.pupilID = ids[1]
        try? await Task.sleep(for: .milliseconds(150))
        await open("Class…", w)
        say("the form is about this pupil", shows("Class of Bola Test", top(w)))
        await choose("2b", top(w))
        await press("Move", top(w))
        await expect("a pupil in another class keeps the marks", { m.document.pupils(of: m.document.classes.first { $0.name == "2b" }!.id, on: m.today).contains { $0.id == ids[1] } && works()[0].marks[ids[1]] == .points(0) })

        // Files
        let tables = root.appendingPathComponent("tables")
        try! FileManager.default.createDirectory(at: tables, withIntermediateDirectories: true)
        app.files.saveTables(in: tables)
        await expect("tables as CSV", { !m.isBusy && (try? FileManager.default.subpathsOfDirectory(atPath: tables.path))?.contains { $0.hasSuffix(".csv") } == true })
        let copy = root.appendingPathComponent("copy.novrinschool"), kept = m.document
        app.files.saveCopy(to: copy)
        await expect("a safe copy", { FileManager.default.fileExists(atPath: copy.path) && !m.isBusy })
        m.attempt { try $0.removeYear(y.id) }
        app.files.openCopy(copy)
        await wait { w.attachedSheet != nil }
        await press("Bring Back", top(w))
        await expect("the copy is back", { m.document.courses == kept.courses && !m.isBusy && w.attachedSheet == nil })
        await key(6)
        await expect("and even that can be undone", { m.document.years.isEmpty })
        await key(6, [.command, .shift])
        await expect("and done again", { m.document.courses == kept.courses && disk(app) == m.document })
        m.pupilID = ids[0]
        try? await Task.sleep(for: .milliseconds(150))
        await open("Remove…", w)
        say("the question names the pupil", shows("Remove Ayọ̀ Ẹlẹ́yẹlé?", top(w)))
        await press("Remove", top(w))
        await expect("a pupil is gone, also the name in the closed term", { m.document.pupils[id: ids[0]]?.isErased != false && w.attachedSheet == nil && !String(decoding: (try? FileFormat.encode(m.document)) ?? Data(), as: UTF8.self).contains("Ẹlẹ́yẹlé") })
        await key(6)
        await expect("and back with everything", { m.document.pupils == kept.pupils && m.document.courses == kept.courses })

        // A password
        m.section = .settings
        await open("Set a Password…", w)
        await secret("short", "New password", top(w)); await secret("short", "Once more", top(w))
        await press("Set Password", top(w))
        await expect("a short password is refused", { w.attachedSheet != nil && !m.isProtected && !m.isBusy && shows("\(Lock.leastLetters) letters", top(w)) })
        await secret(Demo.password, "New password", top(w)); await secret(Demo.password, "Once more", top(w))
        await press("Set Password", top(w))
        await expect("the file is encrypted", 15, { m.isProtected && w.attachedSheet == nil && !m.isBusy && (try? Data(contentsOf: m.keeper.file)).map { $0.range(of: Data("Bola".utf8)) == nil && $0.range(of: Data("pupils".utf8)) == nil } == true })
        await key(37, [.command, .shift])
        await expect("the window is covered", { m.isCovered && !shows("Whose data these are", w) })
        await key(18)
        say("and the menus do nothing", m.section == .settings && !m.isOpen)
        await secret("something else", "Password", w)
        await press("Open", w)
        await expect("a wrong password does not open it", 10, { !m.isBusy && shows("password", w) && m.isCovered })
        await secret(Demo.password, "Password", w)
        await press("Open", w)
        await expect("the right one does", 10, { !m.isCovered && shows("Whose data these are", w) })
        say("no message was left \(m.messages)", m.messages.isEmpty)
    }
    private static func expect(_ what: String, _ s: Double, _ check: () -> Bool) async { say(what, await wait(s, check)) }
    private static func secret(_ text: String, _ field: String, _ w: NSWindow) async {
        func find() -> NSSecureTextField? { views(w.contentView, NSSecureTextField.self).first { $0.accessibilityLabel() == field || $0.placeholderString == field } }
        guard await wait(4, { _ = shows(field, w); return find() != nil }), let f = find() else { return say("there is a field “\(field)”", false) }
        w.makeFirstResponder(f)
        let e = f.currentEditor() as? NSTextView
        e?.selectAll(nil)
        e?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        try? await Task.sleep(for: .milliseconds(80))
    }

    private static func sizes(_ app: AppDelegate) async {
        let m = app.model, w = app.window
        if m.isProtected { try? await m.protect(old: Demo.password, new: nil) }
        m.attempt { try $0.replaceAll(with: Sample.document()) }
        var restless: [String] = []
        m.pupilID = m.document.pupils.first?.id
        for width in [w.contentMinSize.width, 1173, 1180, 1420] {
            w.setContentSize(NSSize(width: width, height: width == 1173 ? 700 : 760))
            for s in Section.allCases {
                m.section = s
                try? await Task.sleep(for: .milliseconds(60))
                // Busy again and again, not only still drawing
                var used = 1.0
                let end = Date.now + 3
                while used > 0.3, .now < end { let b = busy(), t = Date.now; try? await Task.sleep(for: .milliseconds(50)); used = (busy() - b) / Date.now.timeIntervalSince(t) }
                if used > 0.3 { restless.append("\(s.title) at \(Int(width)): busy \(Int(used * 100)) % of the time") }
            }
        }
        say("every page comes to rest in every size \(restless)", restless.isEmpty)
    }
    /// A second app, a crash, a damaged file, a very large school, quitting.
    private static func endure(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window
        // Only without a password can the file be looked into here
        if m.isProtected { try? await m.protect(old: Demo.password, new: nil) }
        m.attempt { try $0.replaceAll(with: Sample.document()) }
        _ = try? m.restore(.init(name: "x", document: m.document))
        let other = root.appendingPathComponent("other"), p = second(other, ["NOVRIN_CRASH": "1"])
        let twin = second(root, [:])
        await expect("a second app on the same data ends at once", { !twin.isRunning && twin.terminationStatus == 0 })
        say("an app is killed two seconds after a change", await wait(10) { !p.isRunning } && p.terminationReason == .uncaughtSignal)
        say("the change is on the disk", (try? FileFormat.decode(Data(contentsOf: other.appendingPathComponent("data/\(m.keeper.file.lastPathComponent)"))))?.pupils.first?.note == "Before the crash")

        // A damaged file
        m.saveNow()
        say("there is an older copy", !m.copies.isEmpty)
        let broken = Data("{\"format\":\"novrin-school-desk\",".utf8)
        try! broken.write(to: m.keeper.file)
        m.load()
        await expect("a damaged file: the app says so", { m.fault != nil && shows(m.fault!.title, w) })
        await key(45)
        say("and does not touch it", !m.isReady && w.attachedSheet == nil && (try? Data(contentsOf: m.keeper.file)) == broken)
        await wait { control(w, prefix: "Use ") != nil }
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { _ = control(w, prefix: "Use ")?.accessibilityPerformPress?() } }
        await expect("an older copy goes on, the damaged one is kept", { m.isReady && !m.document.pupils.isEmpty && disk(app) == m.document && ((try? FileManager.default.contentsOfDirectory(atPath: m.keeper.folder.path)) ?? []).contains { $0.contains("damaged") } })

        // A large school
        m.messages = []
        let many = try! await apart { Sample.document(big: true) }
        m.attempt { try $0.replaceAll(with: many) }
        func time(_ body: () -> Void) async -> Int {
            await Task.yield()
            let s = ContinuousClock.now
            body()
            w.contentView?.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            CATransaction.flush()
            return Int((ContinuousClock.now - s) / .milliseconds(1))
        }
        m.section = .settings
        await wait(15) { m.isSaved }
        let count = m.document.courses.reduce(0) { $0 + $1.works.reduce(0) { $0 + $1.marks.count } }
        say("\(m.document.pupils.count) pupils, \(m.document.classes.count) classes, \(count) marks are saved", m.isSaved && count >= 500_000)
        m.pupilID = m.document.pupils.first!.id
        var slow: [String] = []
        for s in Section.allCases {
            let t = await time { m.section = s }
            slow.append("\(s.title) \(t)")
            if t > 900 { say("\(s.title) opens within 0.9 s", false) }
            try? await Task.sleep(for: .milliseconds(150))
        }
        m.section = .pupils
        try? await Task.sleep(for: .milliseconds(200))
        let find = await time { m.query = "bisi" }
        m.query = ""
        m.section = .attendance
        try? await Task.sleep(for: .milliseconds(200))
        let there = await time { views(w.contentView, BoardBody.self).first(where: \.isCurrent).map { b in w.makeFirstResponder(b); b.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "p", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35)!) } }
        m.section = .marks
        try? await Task.sleep(for: .milliseconds(200))
        let c = m.course!, x = c.works.first { $0.term == m.term?.id } ?? c.works[0], who = m.document.pupils(of: c.klass, on: m.today)[0].id
        let mark = await time { m.attempt { try $0.change("x") { try $0.set(.points(100), pupil: who, work: x.id, course: c.id) } } }
        say("in ms: search \(find), present \(there), a mark \(mark), pages: \(slow.joined(separator: ", "))", find < 500 && there < 600 && mark < 600)

        // The last thing before quitting, also with a question open
        await wait(15) { m.isSaved }
        m.attempt { try $0.change("x") { d in var p = d.pupils.first!; p.note = "The very last"; d.pupils.put(p) } }
        m.sheet = .restore(.init(name: "x", document: Document()))
        await wait { w.attachedSheet != nil }
        try? await Task.sleep(for: .milliseconds(300))
        (mayEnd, asked) = (true, .now)
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        try? await Task.sleep(for: .seconds(12))
    }
}
#endif
