import AppKit
import NovrinKit
import Observation
import SchoolCore

enum Section: String, CaseIterable, Sendable {
    case pupils, classes, timetable, attendance, marks, homework, reports, school, settings
    var title: String { switch self { case .reports: "Report Cards"; default: rawValue.capitalized } }
}
/// The clock and the place. Tests bring their own.
struct World {
    var now: () -> Date = { Date() }
    var zone: () -> TimeZone = { TimeZone.autoupdatingCurrent }
}

@MainActor @Observable final class DeskModel {
    /// Why there is nothing to work with. The file stays as it is.
    struct Fault: Equatable { var title, text: String, mayReplace: Bool, isGone = false }
    struct Toast: Identifiable { let id = UUID(); var text: String, button: String?; var run: (@MainActor () -> Void)? }
    /// A change in a closed term, which waits for its reason.
    struct Correct: Identifiable { let id = UUID(); var term: Term, what: String; var body: (inout Document) throws -> Void }
    /// A question with one button that does it.
    struct Ask: Identifiable { let id = UUID(); var title: String, text: String, button: String; var isGrave = true; var go: @MainActor () throws -> String? }
    /// A copy that waits for a yes.
    struct Restore: Identifiable { let id = UUID(); var name: String, document: Document }
    enum Word: String { case set, change, end }
    /// A form. What is typed goes into the document with its button, as one step.
    indirect enum Sheet: Identifiable {
        case pupil(Pupil, klass: SchoolCore.ID), move(SchoolCore.ID), erase(SchoolCore.ID), list(ListJob)
        case klass(Klass), course(Course), without(SchoolCore.ID), promote(SchoolCore.ID)
        case work(Work, SchoolCore.ID), homework(Homework, SchoolCore.ID)
        case year(Year), nextYear(SchoolCore.ID), reopen(SchoolCore.ID), corrections(SchoolCore.ID)
        case subject(Subject), teacher(Teacher), room(Room), reason(Reason), counting(Counting), scale(Scale), card(Card)
        case plan(Plan), lesson(Lesson, SchoolCore.ID), wants(SchoolCore.ID), helper(SchoolCore.ID)
        case explain(SchoolCore.ID, subject: SchoolCore.ID), overall(SchoolCore.ID), remarks(SchoolCore.ID)
        case correct(Correct), ask(Ask), restore(Restore), password(Word), open(URL)
        var id: String {
            switch self {
            case .pupil(let x, _): "pupil \(x.id)"; case .move(let x): "move \(x)"; case .erase(let x): "erase \(x)"; case .list(let x): "list \(x.id)"
            case .klass(let x): "class \(x.id)"; case .course(let x): "course \(x.id)"; case .without(let x): "without \(x)"; case .promote(let x): "promote \(x)"
            case .work(let x, let c): "work \(x.id) \(c)"; case .homework(let x, let c): "homework \(x.id) \(c)"
            case .year(let x): "year \(x.id)"; case .nextYear(let x): "next \(x)"; case .reopen(let x): "reopen \(x)"; case .corrections(let x): "corrections \(x)"
            case .subject(let x): "subject \(x.id)"; case .teacher(let x): "teacher \(x.id)"; case .room(let x): "room \(x.id)"; case .reason(let x): "reason \(x.id)"; case .counting(let x): "counting \(x.id)"; case .scale(let x): "scale \(x.id)"; case .card(let x): "card \(x.id)"
            case .plan(let x): "plan \(x.id)"; case .lesson(let x, _): "lesson \(x.id) \(x.day) \(x.period)"; case .wants(let x): "wants \(x)"; case .helper(let x): "helper \(x)"
            case .explain(let p, let s): "explain \(p) \(s)"; case .overall(let p): "overall \(p)"; case .remarks(let p): "remarks \(p)"
            case .correct(let x): "correct \(x.id)"; case .ask(let x): "ask \(x.id)"; case .restore(let x): "restore \(x.id)"; case .password(let x): "password \(x)"; case .open(let u): "open \(u.path)"
            }
        }
    }

    let keeper: Keeper
    @ObservationIgnored let world: World
    private(set) var editor = Editor(fresh: false)
    private(set) var fault: Fault?
    /// The file has a password, and it was not given yet: nothing is read.
    private(set) var isLocked = false
    /// The window is covered until the password is given. The data stay as they are behind it.
    private(set) var isCovered = false
    private(set) var isProtected = false
    private(set) var copies: [Keeper.Copy] = []

    var section = Section.pupils { didSet { if section != oldValue { endTyping() } } }
    var query = ""
    /// 0 while the one for today is meant.
    var yearID: ID = 0 { didSet { if yearID != oldValue { endTyping(); (termID, klassID, courseID, planID) = (0, 0, 0, 0) } } }
    var termID: ID = 0 { didSet { if termID != oldValue { endTyping() } } }
    var klassID: ID = 0 { didSet { if klassID != oldValue { endTyping(); courseID = 0 } } }
    var courseID: ID = 0 { didSet { if courseID != oldValue { endTyping() } } }
    var pupilID: ID?
    var planID: ID = 0
    var cardID: ID = 0
    /// Of the page Pupils: 0 all, -1 without a class.
    var filterID: ID = 0
    /// Of the page Attendance.
    var dayChosen: Day? { didSet { if dayChosen != oldValue { endTyping() } } }
    var sheet: Sheet? {
        didSet {
            if oldValue == nil { unreadBehind = unread }
            unread = sheet == nil ? unreadBehind : [:]
            loss = nil
        }
    }
    @ObservationIgnored private var unreadBehind: [UUID: String] = [:]
    var isLight = false
    var messages: [String] = []
    /// The data could not be saved; goes by itself.
    private(set) var saveProblem: String?
    private(set) var toast: Toast?
    /// Fields of the form with something that cannot be read.
    var unread: [UUID: String] = [:]
    /// What the open form would lose, for the question when quitting.
    @ObservationIgnored var loss: String?
    /// Goes up when the search field is wanted.
    private(set) var searches = 0
    func startSearch() { section = .pupils; searches += 1 }
    /// What takes a while just now.
    private(set) var isBusy = false
    /// The table with an entry that is being typed. It takes the entry, or says why not and lets it go.
    @ObservationIgnored weak var typing: BoardBody?
    func endTyping() { typing?.finishTyping() }
    /// Before quitting. False when an entry was refused or waits for a reason: that must be seen first.
    func mayLeave() -> Bool {
        let before = (messages.count, sheet?.id)
        endTyping()
        return messages.count == before.0 && sheet?.id == before.1
    }
    /// What quitting now would lose.
    var lossOnQuit: String? { if let loss { return loss }; if case .correct = sheet { return "The correction is not made yet" }; return nil }
    @ObservationIgnored var printTable: ((PrintedTable) -> Void)?

    @ObservationIgnored private var savedRevision = 0
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    @ObservationIgnored private var unsavedSince: ContinuousClock.Instant?
    @ObservationIgnored private var lastBytes = 0
    @ObservationIgnored private var lastUse = ContinuousClock.now
    @ObservationIgnored private var bookKept: (revision: Int, term: ID, book: Book)?
    @ObservationIgnored private var clashesKept: (revision: Int, plan: ID, all: [Clash])?

    init(keeper: Keeper, world: World = World()) {
        (self.keeper, self.world, today) = (keeper, world, Day(world.now(), in: world.zone()))
        load()
    }
    var document: Document { editor.document }
    var comma: Bool { document.settings.comma }
    /// Kept, so that the pages follow it: an entry always goes to the day that is shown.
    private(set) var today: Day
    /// Midnight has passed. While somebody works, the day does not change under their hands; it does with the first pause, or with `now`. True when it changed.
    @discardableResult func newDay(now: Bool = false) -> Bool {
        let d = Day(world.now(), in: world.zone())
        guard d != today, now || isCovered || ContinuousClock.now - lastUse >= .seconds(60) else { return false }
        endTyping()
        today = d
        if section == .attendance, dayChosen == nil, isOpen { say("It is a new day: \(d.long).") }
        return true
    }
    var moment: Int { Int(world.now().timeIntervalSince1970) }
    func day(at: Int) -> Day { Day(Date(timeIntervalSince1970: Double(at)), in: world.zone()) }

    // MARK: What is chosen

    var year: Year? {
        let all = document.years, t = today
        return all[id: yearID] ?? all.last { $0.from <= t && t <= $0.to } ?? all.filter { $0.from <= t }.max { $0.to < $1.to } ?? all.first
    }
    var term: Term? {
        guard let y = year else { return nil }
        return y.terms.first { $0.id == termID } ?? y.term(on: today) ?? y.terms.last { $0.from <= today } ?? y.terms.first
    }
    var classes: [Klass] { year.map { document.classes(of: $0.id) } ?? [] }
    var klass: Klass? { let all = classes; return all.first { $0.id == klassID } ?? all.first }
    var courses: [Course] { klass.map { document.courses(of: $0.id) } ?? [] }
    var course: Course? { let all = courses; return all.first { $0.id == courseID } ?? all.first }
    var plans: [Plan] { guard let y = year else { return [] }; return document.plans.filter { $0.year == y.id }.sorted { ($0.from, $0.id) < ($1.from, $1.id) } }
    var plan: Plan? { let all = plans; return all.first { $0.id == planID } ?? all.last { $0.from <= today } ?? all.first }
    var card: Card? { document.cards[id: cardID] ?? document.cards.first }
    /// Of the page Attendance: a day in the chosen term.
    var day: Day {
        guard let t = term else { return today }
        let d = dayChosen ?? today
        return min(max(d, t.from), t.to)
    }
    /// The results of the chosen term. Made anew after every change; it works out only what is asked.
    var book: Book? { term.flatMap { book(of: $0.id) } }
    func book(of term: ID) -> Book? {
        let e = editor
        if let k = bookKept, k.revision == e.revision, k.term == term { return k.book }
        guard let b = Book(e.document, term: term) else { return nil }
        bookKept = (e.revision, term, b)
        return b
    }
    func clashes(_ p: Plan) -> [Clash] {
        let e = editor
        if let k = clashesKept, k.revision == e.revision, k.plan == p.id { return k.all }
        let all = Timetable.clashes(p, e.document, today: today)
        clashesKept = (e.revision, p.id, all)
        return all
    }

    // MARK: Files

    private func begin() {
        let l = Locale.current
        editor = Editor(fresh: l.decimalSeparator == ",", letterPaper: ["US", "CA", "MX"].contains(l.region?.identifier ?? ""), revision: editor.revision + 1)
    }
    func load() { take(keeper.load()) }
    private func take(_ l: Keeper.Loaded) {
        (fault, isLocked) = (nil, false)
        switch l {
        case .fresh: begin()
        case .locked: isLocked = true; begin()
        case .document(let d): do throws(Refusal) { editor = try Editor(d, revision: editor.revision + 1) } catch { fault = Fault(title: "Your data could not be opened", text: error.text, mayReplace: true) }
        case .missing: fault = Fault(title: "The file with your data is gone", text: "Novrin School Desk has kept your data here before, but “\(keeper.file.lastPathComponent)” is not there any more. Perhaps it was moved or removed. Put it back and try again, or go on with an older copy.", mayReplace: true, isGone: true)
        case .trouble(let t): fault = Fault(title: "Your data could not be opened", text: t.text + " The file was not touched.", mayReplace: { if case .newer = t { false } else { true } }())
        case .unreadable(let why): fault = Fault(title: "Your data could not be read", text: why + " The file was not touched.", mayReplace: false)
        }
        savedRevision = editor.revision
        isProtected = keeper.isProtected
        copies = keeper.copies()
    }
    /// For the file at the start, or for the covered window. Nil when it was right, otherwise what to say.
    func unlock(_ password: String) async -> String? {
        guard !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        let k = keeper
        if isCovered, !isLocked {
            guard (try? await apart({ k.fits(password) })) == true else { return "This is not the password." }
            newDay(now: true)
            isCovered = false
            used()
            return nil
        }
        guard let l = try? await apart({ k.unlock(password) }) else { return "That did not work." }
        if case .trouble(.password) = l { return "This is not the password." }
        take(l)
        isCovered = false
        used()
        if case .document = l, let left = try? await apart({ k.finishProtecting() }), !left.isEmpty { messages.append("These older copies are still without a password: \(left.joined(separator: ", ")).") }
        return nil
    }
    func cover() {
        guard isProtected, isReady else { return }
        endTyping()
        isCovered = true
        toast = nil
    }
    /// Somebody is at the window.
    func used() { lastUse = .now }
    func tick() {
        newDay()
        let after = document.settings.coverAfter
        if isProtected, !isCovered, after > 0, ContinuousClock.now - lastUse >= .seconds(after * 60) { cover() }
    }
    /// Sets, changes or ends the password. The old one is asked for again when there is one.
    func protect(old: String, new: String?) async throws {
        guard isReady, !isBusy else { throw Refusal("One moment, something else is still being done.") }
        if let new, let why = Lock.problem(new) { throw Refusal(why) }
        isBusy = true
        defer { isBusy = false }
        let k = keeper
        if isProtected { guard try await apart({ k.fits(old) }) else { throw Refusal("The present password is not right.") } }
        endTyping()
        await saving?.value
        var e = editor
        // With a password, the time before is not kept without one
        e.forget()
        let d = e.document, r = e.revision
        let (left, saved) = try await apart { try k.protect(new, d, revision: r) }
        // What was changed in the meantime stays, and is saved soon
        editor.forget()
        take(saved, r)
        isProtected = k.isProtected
        copies = k.copies()
        if !isSaved { saveSoon() }
        if !left.isEmpty { messages.append("These older copies could not be written anew and are as they were: \(left.joined(separator: ", ")).") }
    }
    /// After a damaged file: with an older copy, or with nothing.
    func goOn(with copy: Keeper.Copy?, password: String? = nil) {
        do {
            let new = try copy.map { try Editor(keeper.read($0.url, password: password), revision: editor.revision + 1) }
            let kept = try keeper.setAside()
            if let new { editor = new } else { begin() }
            (fault, isLocked) = (nil, false)
            savedRevision = -1
            isProtected = keeper.isProtected
            if let kept { messages.append("The damaged file is kept as “\(kept.lastPathComponent)”.") }
            saveNow()
        } catch Trouble.password { messages.append("This copy has a password, so it cannot be used here. Start empty, then bring it back under Settings: there you are asked for the password.")
        } catch { messages.append("That did not work: \(error.localizedDescription)") }
    }
    /// Everything is replaced. What is here now stays as an older copy, and the step can be undone.
    func restore(_ r: Restore) throws -> String? {
        guard saveNow() else { throw Refusal("Nothing was brought back, because the present state could not be saved first. \(saveProblem ?? "")") }
        try keeper.keepCopy()
        try edit { try $0.replaceAll(with: r.document) }
        (yearID, termID, klassID, courseID, planID, cardID, filterID, pupilID) = (0, 0, 0, 0, 0, 0, 0, nil)
        saveNow()
        copies = keeper.copies()
        return "The copy is back"
    }
    /// Reads a copy and asks. It asks for the password when it needs one.
    func ask(toRestore u: URL, name: String, password: String? = nil) async throws {
        let k = keeper
        let d = try await apart { try k.read(u, password: password) }
        sheet = .restore(Restore(name: name, document: d))
    }
    func lookForCopies() { copies = keeper.copies() }

    /// Something can be shown and changed.
    var isReady: Bool { fault == nil && !isLocked }
    /// Nothing lies over the window.
    var isOpen: Bool { isReady && !isCovered }
    var isSaved: Bool { !isReady || savedRevision == editor.revision }
    private func take(_ s: Keeper.Saved, _ revision: Int) {
        savedRevision = max(savedRevision, revision)
        saveProblem = nil
        lastBytes = max(s.bytes, 1)
        if let e = s.elsewhere { messages.append("Another program had changed the file with your data. Its version is kept as “\(e.lastPathComponent)”; yours goes on.") }
        if let w = s.warning, !messages.contains(w) { messages.append(w) }
    }
    private func failed(_ e: any Error) {
        saveProblem = "Your last changes are not saved: \(e.localizedDescription) Novrin School Desk goes on trying."
        waiting?.cancel()
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            self?.save()
        }
    }
    private func saveSoon() {
        waiting?.cancel()
        // A large school is not written whole after every mark
        let isBig = lastBytes > 5_000_000
        let now = ContinuousClock.now, since = unsavedSince ?? now, moment = min(now + .milliseconds(isBig ? 1_500 : 500), since + .seconds(isBig ? 8 : 3))
        unsavedSince = since
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(until: moment, clock: .continuous)) != nil else { return }
            self?.save()
        }
    }
    func save() {
        guard saving == nil, !isSaved else { return }
        waiting?.cancel()
        unsavedSince = nil
        let d = document, revision = editor.revision
        saving = Task {
            let result: Swift.Result<Keeper.Saved, any Error>
            do { result = .success(try await apart { [keeper] in try keeper.save(d, revision: revision) }) } catch { result = .failure(error) }
            saving = nil
            switch result {
            case .success(let s): take(s, revision); if !isSaved { save() }
            case .failure(let e): if savedRevision < revision { failed(e) }
            }
        }
    }
    /// Before it returns, everything is on the disk, or `saveProblem` says why not.
    @discardableResult func saveNow() -> Bool {
        endTyping()
        waiting?.cancel()
        unsavedSince = nil
        while !isSaved {
            let revision = editor.revision
            do { take(try keeper.save(document, revision: revision), revision) } catch { failed(error); return false }
        }
        return true
    }

    // MARK: Changes

    @discardableResult func edit<T>(_ body: (inout Editor) throws -> T) rethrows -> T? {
        guard isReady else { return nil }
        let before = editor.revision
        defer { if editor.revision != before { saveSoon() } }
        return try body(&editor)
    }
    /// What the app refuses is said, and nothing has changed then.
    @discardableResult func attempt(_ body: (inout Editor) throws -> Void) -> Bool {
        do { return try edit(body) != nil } catch { say(error.localizedDescription); return false }
    }
    /// With a button to take it back.
    @discardableResult func attempt(_ said: String, _ body: (inout Editor) throws -> Void) -> Bool {
        let before = editor.revision
        guard attempt(body) else { return false }
        if editor.revision != before { sayUndo(said, since: before) }
        return true
    }
    /// A change of a term's entries. When the term is closed, it is asked for a reason first.
    /// Throws what is refused. False when it waits for the reason.
    @discardableResult func enter(_ title: String, in t: Term, _ what: String, _ body: @escaping (inout Document) throws -> Void) throws -> Bool {
        guard t.isClosed else { try edit { try $0.change(title, body) }; return true }
        var probe = document
        try body(&probe)
        guard probe != document else { return true }
        guard sheet == nil else { throw Refusal("\(t.name) is closed: such a change is asked for its reason. Enter it again when no form is open.") }
        sheet = .correct(Correct(term: t, what: what, body: body))
        return false
    }
    /// The button of a form.
    func finish(_ go: () throws -> String?) throws {
        let before = editor.revision, open = sheet?.id, said = try go()
        // A closed term may have put its own question in the place of the form
        if sheet?.id == open { sheet = nil }
        if let said, sheet == nil { sayUndo(said, since: before) }
    }
    func undo() {
        if let t = typing, t.isTyping { t.cancelTyping(); return }
        takeBack()
    }
    private func takeBack() {
        if let t = edit({ $0.undo() }) ?? nil { say("Undone: \(t)") }
    }
    func redo() { endTyping(); if let t = edit({ $0.redo() }) ?? nil { say("Done again: \(t)") } }
    func addExample() {
        let e = Sample.document()
        if attempt("The invented school is here", { try $0.replaceAll(with: e) }) { (yearID, termID, klassID, filterID) = (0, 0, 0, 0) }
    }
    /// One slow thing at a time.
    func busy(_ go: () async -> Void) async {
        guard !isBusy else { say("One moment, something else is still being done."); return }
        isBusy = true
        await go()
        isBusy = false
    }

    // MARK: Messages

    func say(_ text: String, button: String? = nil, run: (@MainActor () -> Void)? = nil) {
        let t = Toast(text: text, button: button, run: run)
        toast = t
        NSAccessibility.post(element: NSApplication.shared.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        fading?.cancel()
        fading = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(button == nil ? 5 : 8))) != nil else { return }
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }
    /// The button takes back this step only, not a later one.
    func sayUndo(_ text: String, since before: Int) {
        let after = editor.revision
        guard after != before else { say(text); return }
        say(text, button: "Undo") { [weak self] in
            guard let self else { return }
            // Something half typed is taken first, and counts as a later step
            endTyping()
            if editor.revision == after { takeBack() } else { say("Something else has changed since. Use Undo in the menu Edit, step by step.") }
        }
    }
    func hideToast() { toast = nil }
}

// MARK: New things, as the forms begin with them

extension DeskModel {
    func newYear() {
        let t = today, y = t.month >= 7 ? t.year : t.year - 1, from = Day(y, 9, 1)!, to = Day(y + 1, 7, 31)!
        var x = Year(name: "\(y)/\(y + 1)", from: from, to: to)
        x.terms = [Term(name: "First Term", from: from, to: Day(y, 12, 18)!), Term(name: "Second Term", from: Day(y + 1, 1, 7)!, to: Day(y + 1, 4, 1)!), Term(name: "Third Term", from: Day(y + 1, 4, 20)!, to: to)]
        sheet = .year(x)
    }
    func newPupil() {
        guard year != nil else { say("Make a school year first."); section = .school; return }
        sheet = .pupil(Pupil(first: "", last: ""), klass: filterID > 0 && section == .pupils ? filterID : section == .classes ? klass?.id ?? 0 : 0)
    }
    func newKlass() {
        guard let y = year else { say("Make a school year first."); section = .school; return }
        guard let s = classes.last?.scale ?? document.scales.first?.id else { say("Make a scale of grades first."); section = .school; return }
        sheet = .klass(Klass(year: y.id, name: "", scale: s))
    }
    func newWork() {
        guard let c = course, let t = term, let p = document.countings[id: c.counting]?.parts.first else { say("Make a class with a subject first."); section = .classes; return }
        if t.isClosed { say("\(t.name) is closed. Choose an open term."); return }
        let last = c.works.last { $0.term == t.id }
        sheet = .work(Work(term: t.id, part: last?.part ?? p.id, title: "", day: min(max(today, t.from), t.to), highest: last?.highest ?? 10_000), c.id)
    }
    func newHomework() {
        guard let c = course, let t = term else { say("Make a class with a subject first."); section = .classes; return }
        let d = min(max(today, t.from), t.to)
        sheet = .homework(Homework(title: "", set: d, due: d.adding(days: 7)), c.id)
    }
    /// The pupils in the list of the page, by name.
    var shown: [Pupil] {
        let d = document, words = Words.fold(query).split(separator: " ").map(String.init), f = filterID, t = today
        let day = year.map { min(max(t, $0.from), $0.to) } ?? t
        var all: [Pupil] = []
        d.pupils.forEach { p in
            if p.isErased { return }
            if f > 0, !p.stays.contains(where: { $0.klass == f }) { return }
            if f == -1, p.klass(on: day) != nil { return }
            if !words.isEmpty { let s = Words.fold(p.first + " " + p.last + " " + p.number + " " + p.guardians.map { $0.name + " " + $0.phone }.joined(separator: " ")); guard words.allSatisfy(s.contains) else { return } }
            all.append(p)
        }
        return Names.sorted(all)
    }
    /// The class of a pupil in the chosen year, now or at its nearest end.
    func klassName(_ p: Pupil) -> String {
        let t = today, day = year.map { min(max(t, $0.from), $0.to) } ?? t
        return p.klass(on: day).flatMap { document.classes[id: $0]?.name } ?? ""
    }
    /// 60 at most, for a field that asks for one.
    func find(_ q: String, in all: [(id: ID, text: String)]) -> (some: [(id: ID, text: String)], count: Int) {
        let words = Words.fold(q).split(separator: " ").map(String.init)
        let fit = words.isEmpty ? all : all.filter { x in let s = Words.fold(x.text); return words.allSatisfy(s.contains) }
        return (Array(fit.prefix(60)), fit.count)
    }
    func ask(_ title: String, _ text: String, _ button: String, isGrave: Bool = true, _ go: @escaping @MainActor () throws -> String?) { sheet = .ask(Ask(title: title, text: text, button: button, isGrave: isGrave, go: go)) }
    /// Takes one away when nothing needs it.
    func remove(_ what: String, _ name: String, usedBy: String?, _ body: @escaping (inout Document) throws -> Void) {
        if let u = usedBy { say("\(name) is still used by \(u)."); return }
        attempt("\(name) removed") { try $0.change("Remove \(what)", body) }
    }
}
