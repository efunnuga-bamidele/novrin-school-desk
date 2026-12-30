import AppKit
import SchoolCore
import UniformTypeIdentifiers

/// Everything that leaves or enters the app: only files the user chooses.
@MainActor final class Files {
    let model: DeskModel
    weak var window: NSWindow?
    init(_ m: DeskModel) { model = m; m.printTable = { [weak self] in self?.print($0) } }

    func show(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    private func fail(_ s: String, _ e: any Error) { model.messages.append("\(s): \(e.localizedDescription)") }
    /// Never a folder, a pipe or something larger than allowed.
    private nonisolated static func read(_ u: URL, most: Int) throws -> Data {
        let v = try u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw Refusal("This is not a file.") }
        guard (v.fileSize ?? 0) <= most else { throw Refusal("It is larger than \(most / 1_000_000) MB.") }
        return try Data(contentsOf: u)
    }

    // MARK: In

    /// Any file may be chosen: what cannot be read is explained, instead of being grey.
    private func pick(_ message: String, _ prompt: String, _ go: (URL) -> Void) {
        let p = NSOpenPanel()
        (p.message, p.prompt) = (message, prompt)
        guard p.runModal() == .OK, let u = p.url else { return }
        go(u)
    }
    func pickList() {
        guard model.year != nil else { model.say("Make a school year first."); model.section = .school; return }
        pick("A list of pupils (CSV). The file is only read.", "Read") { readList($0) }
    }
    func pickCopy() { pick("A safe copy of Novrin School Desk", "Open") { openCopy($0) } }
    func pickLogo() { pick("The logo of the school. A smaller copy of it is kept in the app.", "Use") { readLogo($0) } }
    /// A file that was dropped on the window.
    func take(_ u: URL) -> Bool {
        switch u.pathExtension.lowercased() {
        case "csv", "tsv", "txt": guard model.year != nil else { model.say("Make a school year first."); return false }; readList(u); return true
        case Keeper.ending: openCopy(u); return true
        default: model.say("A list of pupils must be a CSV file."); return false
        }
    }
    func readList(_ u: URL) {
        guard let y = model.year else { return }
        let d = model.document, from = model.term.map { max(y.from, min($0.from, model.today)) } ?? y.from
        Task {
            await model.busy {
                do {
                    let (data, list) = try await apart { () -> (Data, PupilList) in let data = try Self.read(u, most: Limits.bytes); return (data, try PupilList(data)) }
                    guard model.sheet == nil, model.isOpen else { return }
                    let j = ListJob(file: u.lastPathComponent, data: data, list: list, document: d, year: y.id, from: from)
                    j.look()
                    model.sheet = .list(j)
                } catch { fail("“\(u.lastPathComponent)” cannot be read", error) }
            }
        }
    }
    func readLogo(_ u: URL) {
        Task {
            await model.busy {
                do {
                    let png = try await apart { try Logo.read(Self.read(u, most: Logo.bytes)) }
                    model.attempt("The logo is in") { try $0.change("Logo") { $0.school.logo = png } }
                } catch { fail("“\(u.lastPathComponent)” cannot be used as a logo", error) }
            }
        }
    }
    func openCopy(_ u: URL) {
        Task {
            await model.busy {
                do {
                    try await model.ask(toRestore: u, name: "“\(u.lastPathComponent)”")
                } catch Trouble.password { model.sheet = .open(u) } catch { fail("“\(u.lastPathComponent)” cannot be brought back", error) }
            }
        }
    }

    // MARK: Out

    private func save(_ name: String, _ type: UTType, _ go: (URL) -> Void) {
        let p = NSSavePanel()
        (p.allowedContentTypes, p.nameFieldStringValue) = ([type], name)
        guard p.runModal() == .OK, let u = p.url else { return }
        go(u)
    }
    private func isOwn(_ folder: URL) -> Bool {
        let own = model.keeper.folder.resolvingSymlinksInPath().path, there = folder.resolvingSymlinksInPath().path
        guard there == own || there.hasPrefix(own + "/") else { return false }
        model.messages.append("That folder belongs to the app itself. Choose another place.")
        return true
    }
    private func plain(_ s: String) -> String { String(s.map { "/:\\".contains($0) ? "-" : $0 }.prefix(120)) }
    func saveCopy() { save("Novrin School Desk \(model.today.text)", UTType(filenameExtension: Keeper.ending) ?? .data) { saveCopy(to: $0) } }
    func saveCopy(to u: URL) {
        if isOwn(u.deletingLastPathComponent()) { return }
        model.endTyping()
        let d = model.document, k = model.keeper
        Task {
            await model.busy {
                do {
                    try await apart { try Keeper.write(k.pack(d), to: u) }
                    model.say(k.isProtected ? "Safe copy saved. It has the same password." : "Safe copy saved. It is not encrypted.", button: "Show in Finder") { [self] in show(u) }
                } catch { fail("The safe copy could not be saved", error) }
            }
        }
    }
    func saveTables() {
        let p = NSOpenPanel()
        (p.canChooseFiles, p.canChooseDirectories, p.canCreateDirectories) = (false, true, true)
        (p.message, p.prompt) = ("Where shall the folder with the tables go? The tables are not encrypted.", "Save Here")
        guard p.runModal() == .OK, let u = p.url else { return }
        saveTables(in: u)
    }
    /// Always a new folder: nothing that is there is written over.
    func saveTables(in place: URL) {
        if isOwn(place) { return }
        model.endTyping()
        let d = model.document, term = model.term?.id, today = model.today, name = "Novrin School Desk tables \(today.text)"
        Task {
            await model.busy {
                do {
                    let (made, count) = try await apart { () -> (URL, Int) in
                        let all = Export.all(d, term: term, today: today)
                        var u = place.appendingPathComponent(name, isDirectory: true), n = 2
                        while true {
                            do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false); break } catch CocoaError.fileWriteFileExists where n < 1_000 { u = place.appendingPathComponent("\(name) (\(n))", isDirectory: true); n += 1 }
                        }
                        for f in all { try f.data.write(to: u.appendingPathComponent(f.name), options: .withoutOverwriting) }
                        return (u, all.count)
                    }
                    model.say("\(count) tables saved", button: "Show in Finder") { [self] in show(made) }
                } catch { fail("The tables could not be saved", error) }
            }
        }
    }

    // MARK: Paper

    /// The cards of the chosen class, or of the chosen pupil. Drawn beside the window.
    func cards(whole: Bool) async -> (data: Data, name: String)? {
        model.newDay(now: true)
        model.endTyping()
        guard model.sheet == nil, let k = model.klass, let t = model.term, let c = model.card else { return nil }
        let d = model.document, today = model.today, zone = model.world.zone(), one = model.pupilID
        var out: (Data, String)?
        await model.busy {
            do {
                out = try await apart { () -> (Data, String)? in
                    guard let b = Book(d, term: t.id) else { return nil }
                    let roll = b.roll(k.id), who = whole ? roll : [roll.first { $0.id == one } ?? roll.first].compactMap(\.self)
                    let pages = who.compactMap { CardMaker.page(b, $0.id, c, today: today, zone: zone) }
                    guard let first = pages.first else { return nil }
                    let name = "\(whole ? b.frame.classes[id: k.id]?.name ?? k.name : first.name), \(t.name)"
                    return (try Painter.pdf(pages, letter: d.settings.letterPaper, title: name), name)
                }
                if out == nil { model.say("There is no card to make.") }
            } catch { fail("The cards could not be made", error) }
        }
        return out
    }
    func saveCards(whole: Bool) {
        Task {
            guard let f = await cards(whole: whole) else { return }
            save(plain("Report card \(f.name)"), .pdf) { write(f.data, to: $0, "PDF saved") }
        }
    }
    func printCards(whole: Bool) { Task { if let f = await cards(whole: whole) { print(f.data, f.name) } } }
    func write(_ d: Data, to u: URL, _ done: String) {
        if isOwn(u.deletingLastPathComponent()) { return }
        do { try d.write(to: u, options: .atomic); model.say(done, button: "Show in Finder") { [self] in show(u) } } catch { fail("The file could not be written", error) }
    }
    private func print(_ d: Data, _ name: String) {
        guard let w = window, let f = PaperFile(d, name: name) else { return }
        PaperPages(f).operation().runModal(for: w, delegate: nil, didRun: nil, contextInfo: nil)
    }
    func table(_ t: PrintedTable) throws -> Data { try Painter.table(t.heading, t.sub, t.rows, letter: model.document.settings.letterPaper, isWide: t.isWide) }
    private func print(_ t: PrintedTable) { do { print(try table(t), t.heading) } catch { fail("The page could not be made", error) } }

    /// What the page shows, as a table.
    func shownTable() -> PrintedTable? {
        let d = model.document, sub = [d.school.name, model.year?.name ?? "", model.term?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), comma = d.settings.comma
        switch model.section {
        case .marks:
            guard let k = model.klass, let c = model.course, let t = model.term, let b = model.book else { return nil }
            let works = c.works.filter { $0.term == t.id }.sorted { ($0.day.number, $0.id) < ($1.day.number, $1.id) }
            return PrintedTable(heading: "Marks: \(d.title(c))", sub: sub + " · M missing, E excused, – not entered, * not complete", rows: [["Pupil"] + works.map { "\($0.title) (\(Numbers.text($0.highest, comma: comma)))" } + ["Result"]] + d.pupils(of: k.id, t.from, t.to, with: works).map { p in
                [d.name(p)] + works.map { Say.mark($0.marks[p.id], comma: comma) } + [b.result(p.id, subject: c.subject).map { $0.klass == k.id ? Say.result($0, comma: comma) : "" } ?? ""]
            }, isWide: works.count > 5)
        case .attendance:
            guard let k = model.klass, let b = model.book else { return nil }
            func t(_ x: Totals) -> [String] { [x.taken, x.present, x.late, x.excused, x.open].map(String.init) }
            return PrintedTable(heading: "Attendance: \(k.name)", sub: sub, rows: [["Pupil", "Days", "Present", "Late", "Excused", "Not excused", "Lessons", "Present", "Late", "Excused", "Not excused"]] + b.roll(k.id).map { p in let a = b.attendance(p.id); return [p.name(lastFirst: b.frame.lastFirst)] + t(a.days) + t(a.lessons) }, isWide: true)
        case .homework:
            guard let k = model.klass, let c = model.course, let t = model.term else { return nil }
            let every = c.homework.filter { $0.due >= t.from && $0.set <= t.to }.sorted { ($0.due.number, $0.id) < ($1.due.number, $1.id) }, all = every.suffix(12)
            var pupils = d.pupils(of: k.id, t.from, t.to)
            // Whoever left and has an entry is on the paper too
            pupils += Names.sorted(Set(all.flatMap { $0.done.all.map { ID($0.pupil) } }).subtracting(pupils.map(\.id)).compactMap { d.pupils[id: $0] })
            guard !all.isEmpty else { return nil }
            func w(_ h: HandIn?) -> String { switch h { case .yes: "In"; case .late: "Late"; case .no: "Not in"; case .excused: "Excused"; case nil: "–" } }
            return PrintedTable(heading: "Homework: \(d.title(c))", sub: sub + (every.count > all.count ? " · the latest \(all.count) of \(every.count)" : ""), rows: [["Pupil"] + all.map { "\($0.title), \($0.due.short)" }] + pupils.map { p in [d.name(p)] + all.map { w($0.done[p.id]) } }, isWide: all.count > 4)
        case .classes:
            guard let k = model.klass, let y = model.year else { return nil }
            let day = min(max(model.today, y.from), y.to)
            return PrintedTable(heading: k.name, sub: "\(d.school.name.isEmpty ? "" : d.school.name + " · ")\(y.name) · \(day.long)", rows: [["Pupil", "Number", "Birthday", "Guardian", "Telephone"]] + d.pupils(of: k.id, on: day).map { p in [d.name(p), p.number, p.born?.short ?? "", p.guardians.first?.name ?? "", p.guardians.map(\.phone).filter { !$0.isEmpty }.joined(separator: ", ")] }, isWide: true)
        default: return nil
        }
    }
    func printPage() {
        if model.section == .reports { printCards(whole: false) } else if let t = shownTable() { print(t) } else { model.say(model.section == .timetable ? "Use the button Print over the timetable." : "This page has nothing to print. Marks, attendance, homework, classes and report cards can be printed.") }
    }
    func savePage() {
        if model.section == .reports { saveCards(whole: false); return }
        guard let t = shownTable() else { model.say("This page has nothing to save as PDF. Marks, attendance, homework, classes and report cards can be saved."); return }
        do { let d = try table(t); save(plain(t.heading), .pdf) { write(d, to: $0, "PDF saved") } } catch { fail("The page could not be made", error) }
    }
}
