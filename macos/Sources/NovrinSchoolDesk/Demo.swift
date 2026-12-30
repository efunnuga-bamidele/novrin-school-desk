#if DEBUG
import AppKit
import NovrinKit
import SchoolCore

/// `NOVRIN_DEMO=1`, a picture or the self-test: invented data in a folder of its own. Nothing real is shown or touched.
@MainActor enum Demo {
    private static let e = ProcessInfo.processInfo.environment
    static let folder: AppFolder? = {
        if let own = SelfTest.folder { return AppFolder(url: own.appendingPathComponent("data", isDirectory: true)) }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return nil }
        return AppFolder(url: FileManager.default.temporaryDirectory.appendingPathComponent("novrin-school-desk-demo-\(getpid())", isDirectory: true))
    }()
    /// Only ever the folder made above.
    static func cleanUp() { if SelfTest.folder == nil, let f = folder?.url, f.lastPathComponent.hasPrefix("novrin-school-desk-demo-") { try? FileManager.default.removeItem(at: f) } }
    /// Always the same morning.
    static let world = World(now: { Sample.today.noon(in: .gmt).addingTimeInterval(-3 * 3600) }, zone: { .gmt })
    static let password = "invented words for a trial"
    static func fill(_ own: AppFolder) {
        let scene = e["NOVRIN_SCENE"] ?? "", k = Keeper(folder: own.url)
        try! own.create()
        guard !FileManager.default.fileExists(atPath: k.file.path), scene != "first" else { return }
        let d = Sample.document(big: scene.hasPrefix("big") || e["NOVRIN_BIG"] != nil)
        let data = try! FileFormat.encode(d)
        switch scene {
        case "damaged": try! Data("{\"format\":\"novrin-school-desk\",\"version\":1,\"pupils\":[".utf8).write(to: k.file)
        case "locked": try! Lock(password: password).seal(data).write(to: k.file)
        default: try! data.write(to: k.file)
        }
        if ["damaged", "settings"].contains(scene) {
            try! own.folder("Earlier versions").create()
            for s in ["2027-02-09 08.12.40", "2027-02-08 15.03.09"] { try! data.write(to: k.earlier.appendingPathComponent("school \(s).\(Keeper.ending)")) }
        }
    }
    static let list = "Surname;First name;Class;Date of birth;Parent;Phone\nẸ̀bùn;Ọláṣubọ̀mí;JSS 1A;03/04/2015;Mrs Ẹ̀bùn;0800 000 0101\nCarter;Jo;JSS 9Z;14/09/2014;Sam Carter;=1+1\n;;JSS 1A;;;\n"
}

/// `NOVRIN_SNAPSHOT=out.png` draws the window with invented data into a file and quits, without showing it.
/// `NOVRIN_SCENE` names the page, `NOVRIN_SIZE` is `1200x740` or `smallest`, `NOVRIN_LOOK` is `light` or `dark`, `NOVRIN_SCROLL` how far down.
@MainActor enum Snapshot {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard let path = e["NOVRIN_SNAPSHOT"] else { return false }
        Task {
            let m = app.model, w = app.window
            w.setFrameAutosaveName("")
            let size: [Double] = e["NOVRIN_SIZE"] == "smallest" ? [Double(w.contentMinSize.width), Double(w.contentMinSize.height)] : (e["NOVRIN_SIZE"] ?? "1360x860").split(separator: "x").compactMap { Double($0) }
            w.setContentSize(NSSize(width: size[0], height: size[1]))
            w.alphaValue = 0
            w.ignoresMouseEvents = true
            w.orderFrontRegardless()
            let scene = e["NOVRIN_SCENE"] ?? "pupils", d = m.document
            if let s = Section(rawValue: scene.replacingOccurrences(of: "big", with: "")) { m.section = s }
            let roll = m.klass.map { d.pupils(of: $0.id, on: m.today) } ?? []
            m.pupilID = roll.dropFirst(4).first?.id
            try? await Task.sleep(for: .seconds(0.4))
            @MainActor func on(_ s: Section, _ x: DeskModel.Sheet?) { m.section = s; m.sheet = x }
            switch scene {
            case "newpupil": m.newPupil()
            case "pupil": on(.pupils, .pupil(roll[4], klass: 0))
            case "move": on(.pupils, .move(roll[1].id))
            case "erase": on(.pupils, .erase(roll[1].id))
            case "list": m.section = .pupils; let u = m.keeper.folder.appendingPathComponent("list.csv"); try! Data(Demo.list.utf8).write(to: u); app.files.readList(u)
            case "class": on(.classes, .klass(m.klass!))
            case "course": on(.classes, .course(m.courses[0]))
            case "without": on(.classes, .without(m.courses[0].id))
            case "promote": on(.classes, .promote(m.klass!.id))
            case "lesson": on(.timetable, .lesson(m.plan!.lessons[0], m.plan!.id))
            case "plan": on(.timetable, .plan(m.plan!))
            case "wants": on(.timetable, .wants(m.plan!.id))
            case "helper": on(.timetable, .helper(m.plan!.id))
            case "clash":
                m.section = .timetable
                let planID = m.plan!.id, mine = Set(m.courses.map(\.id))
                m.attempt { try $0.change("x") { d in var p = d.plans[id: planID]!; let a = p.lessons.first { mine.contains($0.course) }!; let b = p.lessons.firstIndex { !mine.contains($0.course) && $0.teacher != 0 }!; (p.lessons[b].day, p.lessons[b].period, p.lessons[b].teacher) = (a.day, a.period, a.teacher); d.plans.put(p) } }
            case "work": on(.marks, .work(m.courses[0].works.last!, m.courses[0].id))
            case "newwork": m.section = .marks; m.newWork()
            case "explain": on(.marks, .explain(roll[1].id, subject: m.courses[0].subject))
            case "overall": on(.reports, .overall(roll[1].id))
            case "closed": m.section = .marks; m.termID = m.year!.terms[0].id
            case "correct": m.section = .marks; m.termID = m.year!.terms[0].id; try? await Task.sleep(for: .seconds(0.3)); let c = m.courses[0], x = c.works[0]; _ = try? m.enter("Mark", in: m.term!, "\(d.name(roll[1])), \(x.title): 9") { try $0.set(.points(900), pupil: roll[1].id, work: x.id, course: c.id) }
            case "newhomework": m.section = .homework; m.newHomework()
            case "homeworkform": on(.homework, .homework(m.courses[0].homework[0], m.courses[0].id))
            case "remarks": on(.reports, .remarks(roll[0].id))
            case "card": on(.reports, .card(m.card!))
            case "reportclosed": m.section = .reports; m.termID = m.year!.terms[0].id
            case "corrections": on(.reports, .corrections(m.year!.terms[0].id))
            case "year": on(.school, .year(m.year!))
            case "counting": on(.school, .counting(d.countings.first!))
            case "scale": on(.school, .scale(d.scales.dropFirst(2).first!))
            case "teacher": on(.school, .teacher(d.teachers.first!))
            case "password": on(.settings, .password(.set))
            default: break
            }
            try? await Task.sleep(for: .seconds(scene.hasPrefix("big") ? 3 : 0.9))
            if let y = e["NOVRIN_SCROLL"].flatMap(Double.init) {
                @MainActor func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                if let s = all((w.attachedSheet ?? w).contentView!).last(where: { ($0.documentView?.frame.height ?? 0) > $0.frame.height + 40 }) { s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView) }
                try? await Task.sleep(for: .seconds(0.4))
            }
            write(w.attachedSheet ?? w, to: path)
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
