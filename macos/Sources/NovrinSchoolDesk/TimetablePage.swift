import NovrinUI
import SchoolCore
import SwiftUI

/// Whose timetable is looked at.
enum Side3: String, CaseIterable { case klass, teacher, room
    var title: String { self == .klass ? "Class" : rawValue.capitalized }
}
struct TimetablePage: View {
    @Bindable var model: DeskModel
    @State private var by = Side3.klass
    @State private var teacher: ID = 0
    @State private var room: ID = 0
    @State private var week = 0
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    private var d: Document { model.document }
    var body: some View {
        VStack(spacing: 12) {
            Bar(model: model, title: "Timetable", hasTerm: false) {
                if let p = model.plan {
                    if model.plans.count > 1 { Choice("Timetable", model.plans.map { ($0.id, $0.name) }, p.id) { model.planID = $0 }.frame(maxWidth: 170) }
                    Button("Lesson Times…") { model.sheet = .plan(p) }.buttonStyle(.chip)
                    Button("Wanted Lessons…") { model.sheet = .wants(p.id) }.buttonStyle(.chip)
                    Button("Suggest…") { model.sheet = .helper(p.id) }.buttonStyle(MainButton())
                } else if model.year != nil { Button("New Timetable…") { newPlan() }.buttonStyle(MainButton()) }
            }
            if let p = model.plan { page(p) } else { Nothing(text: "A timetable has its own lesson times and school days, and up to four alternating weeks.") }
        }
    }
    private func newPlan() {
        guard let y = model.year else { return }
        var probe = d
        model.sheet = .plan(Plan(year: y.id, name: "Timetable \(y.name)", from: y.from, periods: Start.periods(&probe).map { var x = $0; x.id = 0; return x }))
    }
    private func page(_ p: Plan) -> some View {
        let clashes = model.clashes(p), bad = Set(clashes.flatMap(\.lessons)), w = min(week, p.weeks - 1)
        return HStack(alignment: .top, spacing: 14) {
            Pane {
                HStack(spacing: 10) {
                    Picker("By", selection: $by) { ForEach(Side3.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("Timetable by")
                    switch by {
                    case .klass: if let k = model.klass { Choice("Class", model.classes.map { ($0.id, $0.name) }, k.id) { model.klassID = $0 }.frame(maxWidth: 180) }
                    case .teacher: if let t = someTeacher { Choice("Teacher", teachers.map { ($0.id, $0.name) }, t) { teacher = $0 }.frame(maxWidth: 220) }
                    case .room: if let r = someRoom { Choice("Room", rooms.map { ($0.id, $0.name) }, r) { room = $0 }.frame(maxWidth: 180) }
                    }
                    if p.weeks > 1 { Picker("Week", selection: Binding { w } set: { week = $0 }) { ForEach(0..<p.weeks, id: \.self) { Text("Week \(Plan.weekName($0))").tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("Week") }
                    Spacer()
                    Button("Print…") { if let q = printed(p, w) { model.printTable?(q) } }.modifier(PaneButton())
                }
                ScrollView(.vertical) { table(p, w, bad).frame(maxWidth: .infinity) }
            }
            .frame(maxHeight: .infinity)
            Side {
                Pane(title: clashes.isEmpty ? "No clashes" : Numbers.count(clashes.count, "clash", "clashes")) {
                    if clashes.isEmpty { Note("No teacher, room or class is needed twice at once.") }
                    Longer(all: clashes.map { Line(id: $0, text: Timetable.text($0, p, d)) }, step: 12) { c in Hint(text: c.text) }
                }
                Pane(title: "Today") {
                    let t = model.today
                    if let h = model.year?.holiday(on: t) { Note(h.name) } else if let l = Timetable.lessons(d, on: t) { Note(t.withWeekday + (l.plan.weeks > 1 ? ", week \(Plan.weekName(l.plan.week(on: t)))" : "") + ". " + Numbers.count(l.lessons.count, "lesson") + " in the school.") } else { Note("No timetable for \(t.long).") }
                    Note("“\(p.name)” begins on \(p.from.long)" + (p.weeks > 1 ? ", with week A." : "."))
                }
                Pane { Button("New Timetable…") { newPlan() }; Button("Remove This One…") { model.ask("Remove “\(p.name)”?", "Its lessons and lesson times go. Registers of its lessons would lose their place, so a timetable with registers stays.", "Remove Timetable") { try model.edit { try $0.change("Remove Timetable") { $0.plans.remove(p.id) } }; return "\(p.name) removed" } } }.modifier(PaneButton())
            }
            .frame(width: 270)
        }
        .padding(.horizontal, 20).padding(.bottom, 20)
    }
    private struct Line: Identifiable { var id: Clash, text: String }
    private var teachers: [Teacher] { d.teachers.sorted { Names.isBefore($0.name, $1.name) } }
    private var rooms: [Room] { d.rooms.sorted { Names.isBefore($0.name, $1.name) } }
    private var someTeacher: ID? { d.teachers[id: teacher]?.id ?? teachers.first?.id }
    private var someRoom: ID? { d.rooms[id: room]?.id ?? rooms.first?.id }
    private func lessons(_ p: Plan, _ w: Int) -> [Lesson] {
        let mine: (Lesson) -> Bool
        switch by {
        case .klass: guard let k = model.klass else { return [] }; let c = Set(d.courses.filter { $0.klass == k.id }.map(\.id)); mine = { c.contains($0.course) }
        case .teacher: guard let t = someTeacher else { return [] }; mine = { $0.teacher == t }
        case .room: guard let r = someRoom else { return [] }; mine = { $0.room == r }
        }
        return p.lessons.filter { $0.weeks >> w & 1 == 1 && mine($0) }
    }
    private func table(_ p: Plan, _ w: Int, _ bad: Set<ID>) -> some View {
        let all = lessons(p, w)
        // A lesson of two periods stands in both
        var at: [[Int]: [Lesson]] = [:]
        for l in all { for n in p.span(l) ?? 0..<0 { at[[l.day, n], default: []].append(l) } }
        return SwiftUI.Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Color.clear.frame(width: 74, height: 1)
                ForEach(p.days, id: \.self) { Text(Day.weekdays[$0 - 1]).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(skin.soft).frame(maxWidth: .infinity) }
            }
            ForEach(Array(p.periods.enumerated()), id: \.element.id) { n, x in
                GridRow {
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: x.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1); Text("\(Numbers.time(x.from))–\(Numbers.time(x.to))").font(.system(size: 10.5)).foregroundStyle(skin.soft).monospacedDigit().fixedSize() }.frame(width: 74, alignment: .leading)
                    if x.isBreak { Rectangle().fill(skin.faint).frame(height: 2).gridCellColumns(p.days.count).accessibilityHidden(true) } else {
                        ForEach(p.days, id: \.self) { day in cell(p, at[[day, n]] ?? [], day, n, w, bad) }
                    }
                }
            }
        }
    }
    private func cell(_ p: Plan, _ here: [Lesson], _ day: Int, _ n: Int, _ w: Int, _ bad: Set<ID>) -> some View {
        VStack(spacing: 3) {
            ForEach(here) { l in
                let c = d.courses[id: l.course], subject = c.flatMap { d.subjects[id: $0.subject] }, klass = c.flatMap { d.classes[id: $0.klass]?.name } ?? "?", t = d.teachers[id: l.teacher]?.brief ?? "", r = d.rooms[id: l.room]?.name ?? "", weeks = p.weeksText(l.weeks)
                let under = [by == .klass ? "" : klass, by == .teacher ? "" : t, by == .room ? "" : r, weeks].filter { !$0.isEmpty }.joined(separator: " · "), isBad = bad.contains(l.id)
                Button { model.sheet = .lesson(l, p.id) } label: {
                    VStack(spacing: 1) { ViewThatFits(in: .horizontal) { ForEach([subject?.name ?? "?", subject?.brief ?? "?"], id: \.self) { Text(verbatim: $0).lineLimit(1).fixedSize() }; Text(verbatim: subject?.brief ?? "?").lineLimit(1) }.font(.system(size: 12.5, weight: .semibold)); Text(verbatim: under).font(.system(size: 10.5)).foregroundStyle(skin.soft).lineLimit(1) }
                        .padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 38)
                        .background(isBad ? skin.alarm.opacity(0.2) : skin.accent(palette).opacity(0.16), in: .rect(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isBad ? skin.alarm : skin.accent(palette).opacity(0.35), lineWidth: isBad ? 2 : 1)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("\(Day.weekdays[day - 1]), \(p.periods[n].name): \(subject?.name ?? "?"), \(under)\(isBad ? ", clash" : "")")
            }
            if here.isEmpty {
                Button { add(p, day, n, w) } label: { RoundedRectangle(cornerRadius: 7).fill(skin.ink.opacity(0.035)).frame(maxWidth: .infinity, minHeight: 38).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("\(Day.weekdays[day - 1]), \(p.periods[n].name): free, add a lesson")
            }
        }
    }
    private func add(_ p: Plan, _ day: Int, _ n: Int, _ w: Int) {
        let ids = Set(model.classes.map(\.id)), all = d.courses.filter { ids.contains($0.klass) }
        let c: Course? = switch by {
        case .klass: model.courses.first
        case .teacher: all.first { $0.teacher == someTeacher } ?? all.first
        case .room: all.first { Helper.room($0, d) == someRoom } ?? all.first
        }
        guard let c else { model.say("Give a class its subjects first."); return }
        model.sheet = .lesson(Lesson(course: c.id, teacher: c.teacher, room: by == .room ? someRoom ?? 0 : Helper.room(c, d), day: day, period: p.periods[n].id, weeks: p.everyWeek), p.id)
    }
    private func printed(_ p: Plan, _ w: Int) -> PrintedTable? {
        let who = switch by { case .klass: model.klass?.name; case .teacher: someTeacher.flatMap { d.teachers[id: $0]?.name }; case .room: someRoom.flatMap { d.rooms[id: $0]?.name } }
        guard let who else { return nil }
        let all = lessons(p, w)
        var rows = [[""] + p.days.map { Day.weekdays[$0 - 1] }]
        for (n, x) in p.periods.enumerated() {
            rows.append(["\(x.name), \(Numbers.time(x.from))–\(Numbers.time(x.to))"] + p.days.map { day in
                all.filter { $0.day == day && p.span($0)?.contains(n) == true }.map { l in
                    let c = d.courses[id: l.course]
                    return [c.flatMap { d.subjects[id: $0.subject]?.name } ?? "?", by == .klass ? "" : c.flatMap { d.classes[id: $0.klass]?.name } ?? "", by == .teacher ? "" : d.teachers[id: l.teacher]?.brief ?? "", by == .room ? "" : d.rooms[id: l.room]?.name ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                }.joined(separator: " / ")
            })
        }
        return PrintedTable(heading: who, sub: [d.school.name, p.name, p.weeks > 1 ? "Week \(Plan.weekName(w))" : ""].filter { !$0.isEmpty }.joined(separator: " · "), rows: rows, isWide: true)
    }
}
struct PrintedTable { var heading: String, sub: String, rows: [[String]], isWide: Bool }
