import NovrinUI
import SchoolCore
import SwiftUI

struct ClassesPage: View {
    let model: DeskModel
    @Environment(\.skin) private var skin
    var body: some View {
        let d = model.document, all = model.classes
        let day = min(max(model.today, model.year?.from ?? model.today), model.year?.to ?? model.today)
        let count: [ID: Int] = { var n: [ID: Int] = [:]; d.pupils.forEach { if let k = $0.klass(on: day) { n[k, default: 0] += 1 } }; return n }()
        VStack(spacing: 12) {
            Bar(model: model, title: "Classes", hasTerm: false) { Button("New Class…") { model.newKlass() }.buttonStyle(MainButton()) }
            HStack(alignment: .top, spacing: 14) {
                Side {
                    Pane {
                        if all.isEmpty { Note("No class in this year yet.") }
                        ForEach(all) { k in
                            let isOn = k.id == model.klass?.id
                            Button { model.klassID = k.id } label: {
                                HStack { Text(verbatim: k.name).font(.system(size: 13.5, weight: isOn ? .semibold : .regular)).lineLimit(1); Spacer(); Text(Numbers.count(count[k.id] ?? 0, "pupil")).font(.system(size: 12)).foregroundStyle(skin.soft) }
                                    .padding(.horizontal, 10).frame(height: 28).background(isOn ? skin.ink.opacity(0.12) : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }
                            .buttonStyle(.plain).accessibilityLabel("\(k.name), \(Numbers.count(count[k.id] ?? 0, "pupil"))").accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                }
                .frame(minWidth: 250, idealWidth: 280, maxWidth: 300)
                Side { if let k = model.klass { KlassView(model: model, k: k, day: day) } else { Pane { Note("A class needs a name and a scale of grades. Then add its subjects and pupils.") } } }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
    }
}
private struct KlassView: View {
    let model: DeskModel, k: Klass, day: Day
    var body: some View {
        let d = model.document, courses = d.courses(of: k.id), pupils = d.pupils(of: k.id, on: day)
        Pane {
            Text(verbatim: k.name).font(.system(size: 20, weight: .semibold))
            Fact("Class teacher", d.teachers[id: k.teacher]?.name ?? "–")
            Fact("Room", d.rooms[id: k.room]?.name ?? "–")
            Fact("Grades", d.scales[id: k.scale]?.name ?? "?")
            Flow {
                Button("Change…") { model.sheet = .klass(k) }
                Button("Remove…") { model.ask("Remove \(k.name)?", "Its subjects and lessons go too. A class with marks or registers cannot be removed.", "Remove Class") { try model.edit { try $0.change("Remove Class") { try $0.remove(klass: k.id) } }; return "\(k.name) removed" } }
            }
            .modifier(PaneButton())
        }
        Pane(title: "Subjects") {
            if courses.isEmpty { Note("None yet. A subject says who teaches it, and how its marks count.") }
            ForEach(courses) { c in
                let name = d.subjects[id: c.subject]?.name ?? "?"
                Row(name: name, edit: { model.sheet = .course(c) }, delete: { model.ask("Remove \(name) from \(k.name)?", "Its lessons and homework go too. With marks or registers it cannot be removed.", "Remove Subject") { try model.edit { try $0.change("Remove Subject") { try $0.remove(course: c.id) } }; return "\(name) removed" } }) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: name).fontWeight(.medium).lineLimit(1)
                        Note([d.teachers[id: c.teacher]?.name ?? "no teacher", d.countings[id: c.counting]?.name ?? "?", c.weight == 100 ? "" : "weight \(Numbers.text(c.weight, comma: d.settings.comma))", c.without.isEmpty ? "" : "\(c.without.count) do not take it"].filter { !$0.isEmpty }.joined(separator: " · ")).lineLimit(1)
                    }
                    Spacer()
                    IconButton("Who takes \(name)", "person.2") { model.sheet = .without(c.id) }
                }
                .frame(minHeight: 38)
            }
            Button("Add a Subject…") {
                let there = Set(courses.map(\.subject))
                guard let s = d.subjects.filter({ !there.contains($0.id) }).min(by: { ($0.rank, $0.id) < ($1.rank, $1.id) }) else { model.say(d.subjects.isEmpty ? "Make the subject under School first." : "The class has every subject already. Make another one under School."); return }
                guard let n = courses.last?.counting ?? d.countings.first?.id else { model.say("Make a way of counting under School first."); return }
                model.sheet = .course(Course(klass: k.id, subject: s.id, counting: n))
            }
            .modifier(PaneButton())
        }
        Pane(title: "\(Numbers.count(pupils.count, "pupil")) on \(day.short)") {
            Longer(all: pupils, step: 60) { p in Row(name: d.name(p)) { Button(d.name(p)) { model.pupilID = p.id; model.filterID = 0; model.query = ""; model.section = .pupils }.buttonStyle(.plain).lineLimit(1); Spacer(); Note(p.number) } }
            Flow { Button("New Pupil…") { model.sheet = .pupil(Pupil(first: "", last: ""), klass: k.id) }; Button("Move Pupils…") { model.sheet = .promote(k.id) }.disabled(pupils.isEmpty) }.modifier(PaneButton())
        }
    }
}
