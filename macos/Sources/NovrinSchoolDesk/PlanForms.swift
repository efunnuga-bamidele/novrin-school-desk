import NovrinUI
import SchoolCore
import SwiftUI

/// Lesson times, school days and weeks.
struct PlanForm: View {
    let model: DeskModel, old: Plan
    @State private var p: Plan
    @State private var times: [Line]
    private struct Line: Identifiable { let id = UUID(); var period: Period, from: Int?, to: Int? }
    init(model: DeskModel, old: Plan) { (self.model, self.old) = (model, old); _p = State(initialValue: old); _times = State(initialValue: old.periods.map { Line(period: $0, from: $0.from, to: $0.to) }) }
    var body: some View {
        Form(model: model, title: old.id == 0 ? "New timetable" : "Change “\(old.name)”", button: old.id == 0 ? "Make Timetable" : "Save", width: 600, height: 480, isReady: { !p.name.isBlank && !times.isEmpty && !p.days.isEmpty && times.allSatisfy { $0.from != nil && $0.to != nil && !$0.period.name.isBlank } }, go: save) {
            HStack(alignment: .bottom, spacing: 14) { Labelled("Name") { TextLine("Name", $p.name) }; Labelled("Used from") { DayLine("Used from", $p.from) } }
            Note("A later timetable of the same year takes over on its first day. This one stays, with its registers.")
            Labelled("School days") { Flow(gap: 12) { ForEach(1...7, id: \.self) { d in Switch(String(Day.weekdays[d - 1].prefix(3)), Binding { p.days.contains(d) } set: { v in p.days = (1...7).filter { $0 == d ? v : p.days.contains($0) } }) } } }
            Labelled("Weeks") { Choice("Weeks", [(1, "The same every week"), (2, "Two weeks in turn, A and B"), (3, "Three weeks in turn"), (4, "Four weeks in turn")], p.weeks) { p.weeks = $0 }.fixedSize() }
            Text("Lesson times").font(.system(size: 13, weight: .semibold))
            ForEach($times) { $l in
                let n = times.firstIndex { $0.id == l.id } ?? 0
                HStack(spacing: 8) {
                    TextLine("Name of time \(n + 1)", $l.period.name)
                    ValueLine.time("Time \(n + 1) from", $l.from); Text("to"); ValueLine.time("Time \(n + 1) to", $l.to)
                    Switch("Break", $l.period.isBreak)
                    IconButton("Remove time \(n + 1)", "trash") { times.removeAll { $0.id == l.id } }
                }
            }
            Button("Add a Time") {
                let from = times.last?.to ?? 480, to = min(from + 45, 1440)
                times.append(Line(period: Period(name: "\(times.count { !$0.period.isBreak } + 1)", from: from, to: to), from: from, to: to))
            }
            .buttonStyle(PaperButton())
        }
    }
    private func save() throws -> String? {
        var x = p
        x.name = x.name.tidy
        x.periods = times.map { var q = $0.period; (q.name, q.from, q.to) = (q.name.tidy, $0.from ?? 0, $0.to ?? 0); return q }.sorted { ($0.from, $0.to) < ($1.from, $1.to) }
        try model.edit { try $0.change(old.id == 0 ? "New Timetable" : "Change Timetable") { d in
            if x.id == 0 { x.id = d.number() } else if let now = d.plans[id: x.id] {
                (x.lessons, x.wants) = (now.lessons, now.wants)
                // More weeks: what was every week stays every week
                let was = now.everyWeek
                if x.weeks != now.weeks {
                    func fit(_ m: Int) -> Int { m & was == was ? x.everyWeek : m & x.everyWeek }
                    for n in x.lessons.indices { x.lessons[n].weeks = fit(x.lessons[n].weeks) }
                    for n in x.wants.indices { x.wants[n].weeks = fit(x.wants[n].weeks) }
                }
            }
            for n in x.periods.indices where x.periods[n].id == 0 { x.periods[n].id = d.number() }
            d.plans.put(x)
        } }
        model.planID = x.id
        return old.id == 0 ? "\(x.name) is made" : "Saved"
    }
}
struct WeeksChoice: View {
    let plan: Plan
    @Binding var weeks: Int
    var body: some View { Choice("Weeks", [(plan.everyWeek, "Every week")] + (0..<plan.weeks).map { (1 << $0, "Only week \(Plan.weekName($0))") } + (weeks != plan.everyWeek && weeks.nonzeroBitCount > 1 ? [(weeks, "Weeks \(plan.weeksText(weeks))")] : []), weeks) { weeks = $0 }.fixedSize() }
}
struct LessonForm: View {
    let model: DeskModel, plan: Plan, old: Lesson
    @State private var l: Lesson
    init(model: DeskModel, plan: Plan, old: Lesson) { (self.model, self.plan, self.old) = (model, plan, old); _l = State(initialValue: old) }
    /// The timetable with this lesson in it, to see what it would clash with.
    private var clashes: [String] {
        var p = plan
        var x = l
        if x.id == 0 { x.id = Limits.id }
        p.lessons.removeAll { $0.id == x.id }
        p.lessons.append(x)
        guard p.span(x) != nil else { return ["It would go over a break or the end of the day."] }
        return Timetable.clashes(p, model.document, today: model.today).filter { $0.lessons.contains(x.id) }.map { Timetable.text($0, p, model.document) }
    }
    var body: some View {
        let d = model.document, ids = Set(d.classes.filter { $0.year == plan.year }.map(\.id)), klass = d.courses[id: l.course]?.klass ?? 0
        let mine = d.courses(of: klass), bad = clashes
        Form(model: model, title: old.id == 0 ? "New lesson" : "Lesson", button: old.id == 0 ? "Add Lesson" : "Save", go: {
            try model.edit { try $0.change(old.id == 0 ? "New Lesson" : "Change Lesson") { d in
                guard var p = d.plans[id: plan.id] else { throw Refusal("This timetable is not there any more.") }
                var x = l
                if x.id == 0 { x.id = d.number(); p.lessons.append(x) } else if let n = p.lessons.firstIndex(where: { $0.id == x.id }) { p.lessons[n] = x } else { throw Refusal("This lesson is not there any more.") }
                d.plans.put(p)
            } }
            return old.id == 0 ? "Lesson added" : "Saved"
        }) {
            HStack(spacing: 14) {
                Labelled("Class") { Choice("Class", model.classes.filter { ids.contains($0.id) }.map { ($0.id, $0.name) }, klass) { k in if let c = d.courses(of: k).first { take(c) } else { model.say("This class has no subjects yet.") } }.fixedSize() }
                Labelled("Subject") { Choice("Subject", mine.map { ($0.id, d.subjects[id: $0.subject]?.name ?? "?") }, l.course) { if let c = d.courses[id: $0] { take(c) } }.fixedSize() }
            }
            HStack(spacing: 14) {
                Labelled("Day") { Choice("Day", plan.days.map { ($0, Day.weekdays[$0 - 1]) }, l.day) { l.day = $0 }.fixedSize() }
                Labelled("Begins with") { Choice("Begins with", plan.periods.filter { !$0.isBreak }.map { ($0.id, "\($0.name), \(Numbers.time($0.from))") }, l.period) { l.period = $0 }.fixedSize() }
                Labelled("Length") { Choice("Length", (1...4).map { ($0, Numbers.count($0, "lesson")) }, l.length) { l.length = $0 }.fixedSize() }
                if plan.weeks > 1 { Labelled("Weeks") { WeeksChoice(plan: plan, weeks: $l.weeks) } }
            }
            FindOne(title: "Teacher", all: model.teachers(), id: $l.teacher)
            FindOne(title: "Room", all: model.rooms(), id: $l.room)
            if bad.isEmpty { Note("It goes together with everything else.") } else { ForEach(bad.prefix(4), id: \.self) { Hint(text: $0) } }
            if old.id != 0 {
                Button("Remove This Lesson") {
                    model.attempt("Lesson removed") { try $0.change("Remove Lesson") { d in if var p = d.plans[id: plan.id] { p.lessons.removeAll { $0.id == old.id }; d.plans.put(p) } } }
                    model.sheet = nil
                }
                .buttonStyle(PaperButton())
            }
        }
    }
    private func take(_ c: Course) { (l.course, l.teacher, l.room) = (c.id, c.teacher, Helper.room(c, model.document)) }
}
/// How many lessons a week each subject of a class shall get.
struct WantsForm: View {
    let model: DeskModel, p: Plan
    @State private var klass: ID
    @State private var all: [Line]
    private struct Line: Identifiable { let id = UUID(); var want: Want, count: Int? }
    init(model: DeskModel, p: Plan) {
        (self.model, self.p) = (model, p)
        _klass = State(initialValue: model.klass?.id ?? 0)
        _all = State(initialValue: p.wants.map { Line(want: $0, count: $0.count) })
    }
    var body: some View {
        let d = model.document, courses = d.courses(of: klass), slots = p.days.count * p.periods.count { !$0.isBreak }
        let sum = all.reduce(0) { n, l in d.courses[id: l.want.course]?.klass == klass ? n + (l.count ?? 0) * l.want.length : n }
        Form(model: model, title: "Wanted lessons in “\(p.name)”", button: "Save", width: 640, loss: { all.map(\.want) == p.wants && all.allSatisfy { $0.count == $0.want.count } ? nil : "The wanted lessons are not saved" }, isReady: { all.allSatisfy { $0.count != nil } }, go: {
            try model.edit { try $0.change("Wanted Lessons") { d in
                guard var q = d.plans[id: p.id] else { throw Refusal("This timetable is not there any more.") }
                q.wants = all.map { var w = $0.want; w.count = $0.count ?? 1; if w.id == 0 { w.id = d.number() }; return w }
                d.plans.put(q)
            } }
            return "Saved"
        }) {
            Note("Say how many lessons each subject shall get in a week. “Suggest” then looks for a timetable with all of them.")
            HStack { Labelled("Class") { Choice("Class", model.classes.map { ($0.id, $0.name) }, klass) { klass = $0 }.fixedSize() }; Spacer(); Note("\(sum) of \(slots) lesson times of a week") }
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(courses) { c in
                        let name = d.subjects[id: c.subject]?.name ?? "?"
                        HStack(spacing: 8) {
                            Text(verbatim: name).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                            Note(d.teachers[id: c.teacher]?.brief ?? "no teacher")
                            Spacer()
                            IconButton("Add wanted lessons of \(name)", "plus") { all.append(Line(want: Want(course: c.id, count: 1, weeks: p.everyWeek), count: 1)) }
                        }
                        ForEach($all) { $l in
                            if l.want.course == c.id {
                                HStack(spacing: 8) {
                                    ValueLine("Lessons of \(name)", $l.count, range: 1...Limits.perWeek, width: 54); Text("a week, each").font(.system(size: 13))
                                    Choice("Length of \(name)", (1...6).map { ($0, $0 == 1 ? "single" : $0 == 2 ? "double" : "\($0) together") }, l.want.length) { l.want.length = $0 }.fixedSize()
                                    if p.weeks > 1 { WeeksChoice(plan: p, weeks: $l.want.weeks) }
                                    Spacer()
                                    IconButton("Remove wanted lessons of \(name)", "trash") { let id = l.id; all.removeAll { $0.id == id } }
                                }
                                .padding(.leading, 16)
                            }
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 330)
        }
    }
}
/// Looks for a complete timetable, beside the window, and shows what it found before anything is used.
struct HelperForm: View {
    let model: DeskModel, p: Plan
    @State private var keeps = false
    @State private var seconds = 30
    @State private var helper: Helper?
    @State private var outcome: Helper.Outcome?
    @State private var began = Date.now
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Suggest a timetable").font(.system(size: 18, weight: .semibold)).accessibilityAddTraits(.isHeader)
            let sum = p.wants.reduce(0) { $0 + $1.count }
            Note("\(Numbers.count(sum, "wanted lesson")). No teacher, room or class twice at once, nobody when they cannot teach, no lesson over a break, and the lessons of a subject on different days as far as possible. Each subject keeps its teacher and its room.")
            if helper == nil {
                Picker("Lessons that are there", selection: $keeps) { Text("Begin anew: the \(Numbers.count(p.lessons.count, "lesson")) there now give way").tag(false); Text("Keep them, and add what is still missing").tag(true) }.pickerStyle(.radioGroup).labelsHidden().accessibilityLabel("Lessons that are there").disabled(p.lessons.isEmpty)
                Labelled("Look for at most") { Choice("Look for at most", [(10, "10 seconds"), (30, "30 seconds"), (120, "2 minutes"), (600, "10 minutes")], seconds) { seconds = $0 }.fixedSize() }
            }
            result
            if let problem { Hint(text: problem) }
            HStack {
                Spacer()
                if let helper, outcome == nil { Button("Stop") { helper.stop() }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction) } else {
                    Button(outcome == nil ? "Cancel" : "Close") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction)
                    if outcome != nil { Button("Look Again") { (helper, outcome) = (nil, nil) }.buttonStyle(PaperButton()) }
                    switch outcome {
                    case nil: Button("Look for One", action: go).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(p.wants.isEmpty)
                    case .found(let l)?: Button("Use It") { use(l) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                    case .notFound(let l, _, _)? where !l.isEmpty: Button("Use What Fits") { use(l) }.buttonStyle(MainButton())
                    default: EmptyView()
                    }
                }
            }
        }
        .frame(width: 560)
        // Nothing goes on looking behind a closed form
        .onDisappear { helper?.stop() }
    }
    @ViewBuilder private var result: some View {
        let d = model.document
        switch outcome {
        case nil:
            if p.wants.isEmpty { Hint(text: "First say under “Wanted Lessons…” how many lessons each subject gets.") }
            if let helper {
                TimelineView(.periodic(from: began, by: 0.5)) { t in
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(min(helper.placed, max(1, helper.total))), total: Double(max(1, helper.total)))
                        Note("Looking for \(max(0, Int(t.date.timeIntervalSince(began)))) s. \(helper.placed) of \(helper.total) lessons have a place in the best attempt so far.")
                    }
                }
            }
        case .found(let l)?: Hint(text: "Found: a place for \(l.count == 1 ? "the lesson" : "all \(l.count) lessons"), without a clash.", isBad: false)
        case .impossible(let why)?:
            Hint(text: "There is no such timetable. That is certain, because:")
            ScrollView { VStack(alignment: .leading, spacing: 4) { ForEach(Array(why.prefix(30).enumerated()), id: \.offset) { Note("• " + $0.element) } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 200)
        case .notFound(let best, let left, let way)?:
            Hint(text: "None was found in this time. That does not prove that there is none.")
            Note("The best attempt has a place for \(Numbers.count(best.count, "lesson")). Left over:")
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(left.sorted { $0.key < $1.key }, id: \.key) { w, n in Note("• \(n) × " + (p.wants.first { $0.id == w }.flatMap { d.courses[id: $0.course] }.map(d.title) ?? "?")) }
                    if !way.isEmpty { Note("Most often in the way: " + way.joined(separator: ", ") + ".") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
        case .stopped?: Note("Stopped. Nothing has changed.")
        }
    }
    private func go() {
        let h = Helper(p, model.document, keep: keeps ? p.lessons : [], today: model.today, seconds: Double(seconds))
        (helper, began, problem) = (h, .now, nil)
        Task {
            let r = try? await apart { h.run() }
            guard helper === h else { return }
            outcome = r ?? .stopped
        }
    }
    private func use(_ l: [Lesson]) {
        let keep = keeps ? p.lessons : []
        do {
            try model.finish {
                try model.edit { try $0.change("Suggested Timetable") { d in
                    guard var q = d.plans[id: p.id], q == p else { throw Refusal("The timetable has changed in the meantime. Look again.") }
                    q.lessons = keep + l.map { var x = $0; x.id = d.number(); return x }
                    d.plans.put(q)
                } }
                return "The timetable is in"
            }
        } catch { problem = error.localizedDescription }
    }
}
