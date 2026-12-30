import NovrinUI
import SchoolCore
import SwiftUI

struct PupilsPage: View {
    @Bindable var model: DeskModel
    let files: Files
    @State private var shown: [Pupil] = []
    @FocusState private var isSearching: Bool
    @Environment(\.skin) private var skin
    private struct Asked: Equatable { var revision: Int, query: String, filter: ID, year: ID }
    var body: some View {
        VStack(spacing: 12) {
            Bar(model: model, title: "Pupils") {
                Button("Read a List…") { files.pickList() }.buttonStyle(.chip)
                Button("New Pupil…") { model.newPupil() }.buttonStyle(MainButton())
            }
            HStack(alignment: .top, spacing: 14) {
                Pane {
                    HStack(spacing: 8) {
                        TextField("Search", text: $model.query, prompt: Text("Name, number, guardian").foregroundStyle(skin.soft)).focused($isSearching).modifier(FieldBox(isFocused: isSearching)).accessibilityLabel("Search for pupils")
                            .onSubmit { if let f = shown.first { model.pupilID = f.id } }
                        Choice("Only the class", [(0, "All classes"), (-1, "In no class")] + model.classes.map { ($0.id, $0.name) }, model.filterID) { model.filterID = $0 }.fixedSize()
                    }
                    Note(shown.count == 1 ? "1 pupil" : "\(shown.count) pupils")
                    ScrollViewReader { r in
                        ScrollView {
                            LazyVStack(spacing: 0) { ForEach(shown) { p in line(p) } }.frame(maxWidth: .infinity)
                        }
                        .onChange(of: model.pupilID) { if let p = model.pupilID { r.scrollTo(p) } }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(minWidth: 360, idealWidth: 430, maxWidth: 470)
                Side { if let p = model.pupilID.flatMap({ model.document.pupils[id: $0] }) { PupilView(model: model, p: p) } else { Pane { Note(shown.isEmpty ? "Nobody is here yet. Add pupils one by one, or read a list from another program." : "Choose a pupil.") } } }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .onChange(of: Asked(revision: model.editor.revision, query: model.query, filter: model.filterID, year: model.year?.id ?? 0), initial: true) { shown = model.shown }
        .onChange(of: model.searches) { isSearching = true }
    }
    private func line(_ p: Pupil) -> some View {
        let isOn = model.pupilID == p.id, name = model.document.name(p), k = model.klassName(p)
        return Button { model.pupilID = p.id } label: {
            HStack { Text(verbatim: name).font(.system(size: 13.5, weight: isOn ? .semibold : .regular)).lineLimit(1); Spacer(minLength: 8); Text(verbatim: k).font(.system(size: 12)).foregroundStyle(skin.soft) }
                .padding(.horizontal, 10).frame(height: 28).background(isOn ? skin.ink.opacity(0.12) : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(k.isEmpty ? name : "\(name), \(k)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PupilView: View {
    let model: DeskModel, p: Pupil
    @Environment(\.skin) private var skin
    var body: some View {
        let d = model.document
        Pane {
            HStack(alignment: .firstTextBaseline) { Text(verbatim: d.name(p)).font(.system(size: 20, weight: .semibold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true); Spacer() }
            if p.isErased { Note("The personal data were removed. Only results of closed terms are left, without a name.") } else {
                if !p.number.isEmpty { Fact("Number", p.number) }
                if let b = p.born { Fact("Birthday", b.long) }
                ForEach(Array(p.guardians.enumerated()), id: \.offset) { _, g in
                    Fact(g.relation.isEmpty ? "Guardian" : g.relation, [g.name, g.phone, g.email].filter { !$0.isEmpty }.joined(separator: "\n"))
                }
                if !p.note.isEmpty { Fact("Note", p.note); Note("The note is never printed on a card.") }
                Flow {
                    Button("Change…") { model.sheet = .pupil(p, klass: 0) }
                    Button("Class…") { model.sheet = .move(p.id) }
                    Button("Remove…") { model.sheet = .erase(p.id) }
                }
                .modifier(PaneButton())
            }
        }
        Pane(title: "Classes") {
            if p.stays.isEmpty { Note("In no class yet.") }
            ForEach(Array(p.stays.enumerated().reversed()), id: \.offset) { _, s in
                Fact(d.classes[id: s.klass].map { k in (d.years[id: k.year].map { "\($0.name), " } ?? "") + k.name } ?? "?", "from \(s.from.short)" + (s.to.map { " to \($0.short)" } ?? ""))
            }
        }
        if let t = model.term, let b = model.book, b.home(p.id) != nil {
            Pane(title: "Results, \(t.name)") {
                let all = b.results(p.id), comma = d.settings.comma
                if all.isEmpty { Note("No subjects.") }
                ForEach(all, id: \.subject) { r in
                    HStack {
                        Text(verbatim: b.frame.subjects[id: r.subject]?.name ?? "?")
                        Spacer()
                        Button(Say.result(r, comma: comma)) { model.sheet = .explain(p.id, subject: r.subject) }.buttonStyle(.plain).fontWeight(.semibold).monospacedDigit().foregroundStyle(skin.accent(.blue)).help("How this comes about").accessibilityLabel("\(b.frame.subjects[id: r.subject]?.name ?? "?"): \(Say.result(r, comma: comma)), how this comes about")
                    }
                    .font(.system(size: 13.5)).frame(minHeight: 24)
                }
                if !all.isEmpty {
                    let m = b.overall(p.id)
                    HStack { Text("Overall").fontWeight(.semibold); Spacer(); Button(Say.mean(m, comma: comma)) { model.sheet = .overall(p.id) }.buttonStyle(.plain).fontWeight(.bold).monospacedDigit().foregroundStyle(skin.accent(.blue)).accessibilityLabel("Overall: \(Say.mean(m, comma: comma)), how this comes about") }.font(.system(size: 13.5)).frame(minHeight: 24)
                    if !m.isFull || all.contains(where: { !$0.isFull }) { Note("* Not everything is there yet. Click a result to see what counts.") }
                }
                let a = b.attendance(p.id)
                Fact("Days", words(a.days)); Fact("Lessons", words(a.lessons))
            }
        }
    }
    private func words(_ t: Totals) -> String { t.taken == 0 ? "no register" : "\(t.present) of \(t.taken) present, \(t.late) late, \(t.excused) excused, \(t.open) not excused" }
}
