import AppKit
import NovrinUI
import SchoolCore
import SwiftUI

struct SchoolPage: View {
    let model: DeskModel, files: Files
    var body: some View {
        let d = model.document
        Scroll(title: "School", note: "What everything else is built on.") {
            SchoolPane(model: model, files: files)
            Pane(title: "School years") {
                if d.years.isEmpty { Note("None yet. Everything belongs to a year.") }
                ForEach(d.years.sorted { $0.from > $1.from }) { y in
                    VStack(alignment: .leading, spacing: 8) {
                        Row(name: y.name, edit: { model.sheet = .year(y) }, delete: { remove(y) }) {
                            Text(verbatim: y.name).fontWeight(.semibold)
                            Note("\(y.from.short) to \(y.to.short)" + (y.holidays.isEmpty ? "" : " · \(Numbers.count(y.holidays.count, "holiday"))"))
                            Spacer()
                            if d.years.count > 1, d.classes(of: y.id).isEmpty { Button("Copy Classes…") { model.sheet = .nextYear(y.id) }.modifier(PaneButton()) }
                        }
                        ForEach(y.terms) { t in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack { Image(systemName: t.isClosed ? "lock.fill" : "lock.open").accessibilityLabel(t.isClosed ? "Closed" : "Open"); Text(verbatim: t.name).font(.system(size: 13.5, weight: .medium)); Note("\(t.from.short) to \(t.to.short)"); Spacer() }
                                TermState(model: model, t: t)
                            }
                            .padding(.leading, 14)
                        }
                    }
                    .padding(.bottom, 8)
                }
                Button("New Year…") { model.newYear() }.modifier(PaneButton())
            }
            Pane(title: "Subjects, in the order of the report card") {
                let all = d.subjects.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
                Longer(all: all) { s in
                    let n = all.firstIndex { $0.id == s.id } ?? 0
                    Row(name: s.name, edit: { model.sheet = .subject(s) }, delete: { model.remove("Subject", s.name, usedBy: d.use(ofSubject: s.id)) { $0.subjects.remove(s.id) } }) {
                        Text(verbatim: s.name).lineLimit(1); Note(s.short); Spacer()
                        IconButton("Move \(s.name) up", "chevron.up") { order(all, n, -1) }.disabled(n == 0).opacity(n == 0 ? 0.35 : 1)
                        IconButton("Move \(s.name) down", "chevron.down") { order(all, n, 1) }.disabled(n == all.count - 1).opacity(n == all.count - 1 ? 0.35 : 1)
                    }
                }
                Button("New Subject…") { model.sheet = .subject(Subject(name: "")) }.modifier(PaneButton())
            }
            Pane(title: "Teachers") {
                Longer(all: d.teachers.sorted { Names.isBefore($0.name, $1.name) }) { t in
                    Row(name: t.name, edit: { model.sheet = .teacher(t) }, delete: { model.remove("Teacher", t.name, usedBy: d.use(ofTeacher: t.id)) { $0.teachers.remove(t.id) } }) { Text(verbatim: t.name).lineLimit(1); Note(t.short + (t.off.isEmpty ? "" : " · \(Numbers.count(t.off.count, "time")) not free")); Spacer() }
                }
                Button("New Teacher…") { model.sheet = .teacher(Teacher(name: "")) }.modifier(PaneButton())
            }
            Pane(title: "Rooms") {
                Longer(all: d.rooms.sorted { Names.isBefore($0.name, $1.name) }) { r in
                    Row(name: r.name, edit: { model.sheet = .room(r) }, delete: { model.remove("Room", r.name, usedBy: d.use(ofRoom: r.id)) { $0.rooms.remove(r.id) } }) { Text(verbatim: r.name).lineLimit(1); Spacer() }
                }
                Button("New Room…") { model.sheet = .room(Room(name: "")) }.modifier(PaneButton())
            }
            Pane(title: "How marks count") {
                Note("Schools differ. The ready ones are examples: check them against the rules of your school before you use them.")
                ForEach(d.countings) { c in
                    Row(name: c.name, edit: { model.sheet = .counting(c) }, delete: { model.remove("Counting", c.name, usedBy: d.use(ofCounting: c.id)) { $0.countings.remove(c.id) } }) { VStack(alignment: .leading, spacing: 1) { Text(verbatim: c.name).lineLimit(1); Note(c.parts.map { "\($0.name) \(Numbers.text($0.weight, comma: model.comma))" }.joined(separator: ", ") + (c.missingIsZero ? ". Missing is 0" : ". Missing is left out")).lineLimit(1) }; Spacer() }.frame(minHeight: 38)
                }
                Button("New Way of Counting…") { model.sheet = .counting(Counting(name: "", parts: [Part(name: "", weight: 10_000)])) }.modifier(PaneButton())
            }
            Pane(title: "Scales of grades") {
                ForEach(d.scales) { s in
                    Row(name: s.name, edit: { model.sheet = .scale(s) }, delete: { model.remove("Scale", s.name, usedBy: d.use(ofScale: s.id)) { $0.scales.remove(s.id) } }) { VStack(alignment: .leading, spacing: 1) { Text(verbatim: s.name).lineLimit(1); Note(s.steps.isEmpty ? "Only percent" : s.steps.map { "\($0.grade) from \(Numbers.text($0.from, comma: model.comma))" }.joined(separator: ", ")).lineLimit(1) }; Spacer() }.frame(minHeight: 38)
                }
                Button("New Scale…") { model.sheet = .scale(Scale(name: "", places: 0, steps: [Step(5000, "Pass"), Step(0, "Fail")])) }.modifier(PaneButton())
            }
            Pane(title: "Reasons for being absent") {
                Note("The first nine have the keys 1 to 9 on the page Attendance.")
                ForEach(d.reasons) { r in
                    Row(name: r.name, edit: { model.sheet = .reason(r) }, delete: { model.remove("Reason", r.name, usedBy: d.use(ofReason: r.id)) { $0.reasons.remove(r.id) } }) { Text(verbatim: r.name).lineLimit(1); Note(r.isExcused ? "excused" : "not excused"); Spacer() }
                }
                Button("New Reason…") { model.sheet = .reason(Reason(name: "", isExcused: true)) }.modifier(PaneButton())
            }
            Pane(title: "Report cards") {
                ForEach(d.cards) { c in
                    Row(name: c.name, edit: { model.sheet = .card(c) }, delete: { if d.cards.count > 1 { model.attempt("\(c.name) removed") { try $0.change("Remove Card") { $0.cards.remove(c.id) } } } else { model.say("One card has to stay.") } }) { Text(verbatim: c.name).lineLimit(1); Note(Numbers.count(c.blocks.count, "block")); Spacer() }
                }
                Button("New Card…") { var probe = d; var c = Start.card("Report card \(d.cards.count + 1)", &probe); c.id = 0; for n in c.blocks.indices { c.blocks[n].id = -100 - n }; model.sheet = .card(c) }.modifier(PaneButton())
            }
        }
    }
    private func order(_ all: [Subject], _ n: Int, _ k: Int) {
        var a = all
        a.swap(n, by: k)
        model.attempt { try $0.change("Order of the Subjects") { d in for (r, s) in a.enumerated() where s.rank != r + 1 { var x = s; x.rank = r + 1; d.subjects.put(x) } } }
    }
    private func remove(_ y: Year) {
        let k = model.document.classes(of: y.id).count
        model.ask("Remove \(y.name)?", k == 0 ? "It has no classes." : "\(Numbers.count(k, "class", "classes")) with all marks, registers, homework, remarks and timetables of this year go. Pupils stay. Save a safe copy first if you may need them.", "Remove Year") {
            try model.edit { try $0.removeYear(y.id) }
            return "\(y.name) removed"
        }
    }
}
/// Name, address and logo. Taken over with a button, as one step.
private struct SchoolPane: View {
    let model: DeskModel, files: Files
    @State private var s = School()
    var body: some View {
        let now = model.document.school
        Pane(title: "As it stands on report cards") {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Labelled("Name") { TextLine("Name of the school", $s.name) }
                    Labelled("Address") { TextLine("Address", $s.address, most: Limits.note, lines: 1...4) }
                    Labelled("Telephone, email or a motto") { TextLine("Telephone, email or a motto", $s.contact) }
                    Button("Save These") { model.attempt("Saved") { try $0.change("Change School") { ($0.school.name, $0.school.address, $0.school.contact) = (s.name.tidy, s.address.tidy, s.contact.tidy) } } }
                        .buttonStyle(MainButton()).disabled((s.name.tidy, s.address.tidy, s.contact.tidy) == (now.name, now.address, now.contact) || !model.unread.isEmpty)
                }
                VStack(spacing: 8) {
                    if let l = now.logo, let i = NSImage(data: l) { Image(nsImage: i).resizable().scaledToFit().frame(width: 110, height: 110).accessibilityLabel("Logo of the school") } else { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(dash: [4, 4])).frame(width: 110, height: 110).overlay { Note("No logo") } }
                    Button(now.logo == nil ? "Logo…" : "Other Logo…") { files.pickLogo() }.modifier(PaneButton())
                    if now.logo != nil { Button("Remove") { model.attempt("Logo removed") { try $0.change("Remove Logo") { $0.school.logo = nil } } }.modifier(PaneButton()).accessibilityLabel("Remove the logo") }
                }
            }
        }
        .onChange(of: now, initial: true) { s = now }
    }
}
