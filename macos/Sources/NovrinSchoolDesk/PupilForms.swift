import NovrinUI
import SchoolCore
import SwiftUI

struct PupilForm: View {
    let model: DeskModel, old: Pupil
    @State private var p: Pupil
    @State private var klass: ID
    @State private var from: Day
    @State private var hasDay: Bool
    @State private var born: Day
    init(model: DeskModel, old: Pupil, klass: ID) {
        (self.model, self.old) = (model, old)
        var x = old
        if x.guardians.isEmpty { x.guardians = [Guardian()] }
        _p = State(initialValue: x); _klass = State(initialValue: klass)
        let y = model.year, t = model.today
        _from = State(initialValue: y.map { t < $0.from || t > $0.to ? $0.from : model.term.map { max($0.from, y!.from) } ?? $0.from } ?? t)
        _hasDay = State(initialValue: old.born != nil); _born = State(initialValue: old.born ?? t.adding(days: -365 * 12))
    }
    var body: some View {
        let isNew = old.id == 0
        Form(model: model, title: isNew ? "New pupil" : "Change \(model.document.name(old))", button: isNew ? "Add Pupil" : "Save", width: 560, height: 470, loss: { isNew && !(p.first + p.last).isBlank ? "What you typed about this pupil is not saved" : nil }, isReady: { !(p.first + p.last).isBlank }, go: go) {
            HStack(alignment: .top) { Labelled("First name") { TextLine("First name", $p.first) }; Labelled("Last name") { TextLine("Last name", $p.last) } }
            HStack(alignment: .bottom) {
                Labelled("Number") { TextLine("Number", $p.number) }.frame(width: 170)
                Switch("Birthday", $hasDay).padding(.bottom, 7)
                if hasDay { DayLine("Birthday", $born).padding(.bottom, 4) }
                Spacer()
            }
            if isNew, let y = model.year {
                HStack(alignment: .bottom) {
                    Labelled("Class in \(y.name)") { Choice("Class", [(0, "None yet")] + model.classes.map { ($0.id, $0.name) }, klass) { klass = $0 }.fixedSize() }
                    if klass != 0 { Labelled("From") { DayLine("From", $from) } }
                }
            }
            ForEach(p.guardians.indices, id: \.self) { n in
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(n == 0 ? "Guardian to call first" : "Guardian \(n + 1)").font(.system(size: 13, weight: .semibold)); Spacer(); if n > 0 { IconButton("Remove guardian \(n + 1)", "trash") { p.guardians.remove(at: n) } } }
                    HStack(alignment: .top) { TextLine("Name of guardian \(n + 1)", bind(n, \.name), example: "Name"); TextLine("Relation of guardian \(n + 1)", bind(n, \.relation), example: "Relation, such as mother").frame(width: 190) }
                    HStack(alignment: .top) { TextLine("Telephone of guardian \(n + 1)", bind(n, \.phone), example: "Telephone").frame(width: 190); TextLine("Email of guardian \(n + 1)", bind(n, \.email), example: "Email") }
                }
            }
            if p.guardians.count < 6 { Button("Add a Guardian") { p.guardians.append(Guardian()) }.buttonStyle(PaperButton()) }
            Labelled("Note, only for you") { TextLine("Note", $p.note, example: "Never printed on a card", most: Limits.note, lines: 2...6) }
        }
    }
    /// A line that was just taken away is still asked for once by its fields.
    private func bind(_ n: Int, _ k: WritableKeyPath<Guardian, String>) -> Binding<String> { Binding { p.guardians.indices.contains(n) ? p.guardians[n][keyPath: k] : "" } set: { if p.guardians.indices.contains(n) { p.guardians[n][keyPath: k] = $0 } } }
    private func go() throws -> String? {
        var x = p
        (x.first, x.last, x.number, x.note) = (x.first.tidy, x.last.tidy, x.number.tidy, x.note.tidy)
        x.guardians = x.guardians.map { Guardian(name: $0.name.tidy, relation: $0.relation.tidy, phone: $0.phone.tidy, email: $0.email.tidy) }.filter { !$0.isEmpty }
        x.born = hasDay ? born : nil
        if let b = x.born, b > model.today { throw Refusal("The birthday has not come yet.") }
        var id = x.id
        try model.edit { try $0.change(old.id == 0 ? "New Pupil" : "Change Pupil") { d in
            if x.id == 0 {
                x.id = d.number(); id = x.id
                d.pupils.put(x)
                if klass != 0 { try d.move(x.id, to: klass, from: from) }
            } else {
                // Only what the form shows
                guard var now = d.pupils[id: x.id] else { throw Refusal("This pupil is not there any more.") }
                (now.first, now.last, now.number, now.born, now.guardians, now.note) = (x.first, x.last, x.number, x.born, x.guardians, x.note)
                d.pupils.put(now)
            }
        } }
        if old.id == 0 { model.pupilID = id }
        return old.id == 0 ? "\(model.document.name(x)) added" : "Saved"
    }
}
/// Into another class, or out of the school.
struct MoveForm: View {
    let model: DeskModel, p: Pupil
    @State private var isLeaving = false
    @State private var klass: ID = 0
    @State private var day: Day
    init(model: DeskModel, p: Pupil) {
        (self.model, self.p) = (model, p)
        let t = model.today, y = model.year
        _day = State(initialValue: y.map { min(max(t, $0.from), $0.to) } ?? t)
    }
    var body: some View {
        let d = model.document, now = p.klass(on: day).flatMap { d.classes[id: $0] }, name = d.name(p)
        Form(model: model, title: "Class of \(name)", button: isLeaving ? "Write Down" : "Move", isReady: { isLeaving || klass != 0 }, go: {
            try model.edit { try $0.change(isLeaving ? "Leave the School" : "Change Class") { if isLeaving { try $0.leave(p.id, last: day) } else { try $0.move(p.id, to: klass, from: day) } } }
            return isLeaving ? "\(name) leaves on \(day.short)" : "\(name) is in \(d.classes[id: klass]?.name ?? "the class") from \(day.short)"
        }) {
            Note(now.map { "In \($0.name) on \(day.short)." } ?? "In no class on \(day.short).")
            Picker("What", selection: $isLeaving) { Text("Goes to a class").tag(false); Text("Leaves the school").tag(true) }.pickerStyle(.radioGroup).labelsHidden().accessibilityLabel("What happens")
            HStack(alignment: .bottom) {
                if !isLeaving { Labelled("New class") { Choice("New class", [(0, "Choose")] + model.classes.filter { $0.id != now?.id }.map { ($0.id, $0.name) }, klass) { klass = $0 }.fixedSize() } }
                Labelled(isLeaving ? "Last day" : "First day there") { DayLine(isLeaving ? "Last day" : "First day there", $day) }
            }
            Note(isLeaving ? "Marks and registers stay." : "Marks and registers stay with the pupil. Marks of the old class count in the same subject of the new one, each with its weight and highest points. The report card is that of the class at the end of the term.")
        }
    }
}
struct EraseForm: View {
    let model: DeskModel, p: Pupil
    var body: some View {
        let d = model.document, name = d.name(p), isUsed = d.isUsed(pupil: p.id)
        Form(model: model, title: "Remove \(name)?", button: "Remove", go: {
            var left = false
            try model.edit { left = try $0.erase(p.id) }
            return left ? "Removed. Marks of closed terms stay without a name." : "\(name) removed"
        }) {
            Note(isUsed ? "Name, number, birthday, guardians, note and remarks go, and everything in open terms: marks, registers, homework. Marks of closed terms stay without a name, so that averages of the class do not change." : "Everything about this pupil goes.")
            Note("For somebody who only leaves the school, use Class… and “Leaves the school”: then everything stays.")
            Hint(text: "Undo brings the pupil back until you quit the app. Older versions of the file and your safe copies still have the data; the older versions go by themselves with time.", isBad: false)
        }
    }
}
struct ListForm: View {
    let model: DeskModel
    @Bindable var j: ListJob
    var body: some View {
        let wanted = j.wanted.count, bad = j.lines.count { !$0.problems.isEmpty }
        Form(model: model, title: "Pupils from “\(j.file)”", button: wanted == 1 ? "Add 1 Pupil" : "Add \(wanted) Pupils", width: 860, loss: { nil }, isReady: { wanted > 0 && !j.isLooking && j.problem == nil && !j.list.asksOrder }, go: {
            let lines = j.wanted, year = j.year, from = j.from, makes = j.makes
            try model.edit { try $0.change("Read a List") { try PupilList.add(lines, to: &$0, year: year, from: from, makes: makes) } }
            (model.filterID, model.query) = (0, "")
            model.section = .pupils
            return "\(Numbers.count(lines.count, "pupil")) added"
        }) {
            Flow(gap: 14) {
                Switch("The first line is a heading", Binding { j.list.hasHead } set: { v in j.change { $0.hasHead = v; $0.lookAtDays() } })
                Choice("Letters", [(Letters?.none, "Letters: found by itself")] + Letters.allCases.map { (Letters?.some($0), "Letters: \($0.title)") }, j.letters) { j.letters = $0; j.readAgain() }.fixedSize()
                Choice("Between the columns", [(String?.none, "Between columns: found by itself"), (",", "Comma"), (";", "Semicolon"), ("\t", "Tab"), ("|", "Bar")], j.separator) { j.separator = $0; j.readAgain() }.fixedSize()
                if j.list.asksOrder || j.list.order != nil { Choice("Birthdays", [(PupilList.DayOrder?.none, "Birthdays: choose")] + PupilList.DayOrder.allCases.map { (PupilList.DayOrder?.some($0), $0.title) }, j.list.order) { v in j.change { $0.order = v } }.fixedSize() }
            }
            if j.list.asksOrder { Hint(text: "Say whether birthdays have the day or the month in front: the file can be read in both ways.") }
            if let p = j.problem { Hint(text: p) }
            Text("What each column is").font(.system(size: 13, weight: .semibold))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(j.list.columns.enumerated()), id: \.offset) { n, c in
                        VStack(alignment: .leading, spacing: 3) {
                            Choice("Column \(n + 1)", PupilList.Column.allCases.map { ($0, $0.title) }, c) { v in j.change { if v != .skip, let o = $0.columns.firstIndex(of: v) { $0.columns[o] = .skip }; $0.columns[n] = v; $0.lookAtDays() } }.fixedSize()
                            ForEach(Array(j.list.table.rows.prefix(3).enumerated()), id: \.offset) { _, r in Text(verbatim: r.cells.indices.contains(n) ? String(r.cells[n].prefix(60)) : "").font(.system(size: 11.5)).foregroundStyle(Tone.inkSecondary).lineLimit(1).frame(maxWidth: 170, alignment: .leading) }
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            HStack(alignment: .bottom, spacing: 14) {
                Labelled("In their class from") { DayLine("In their class from", $j.from) }
                Switch("Make classes that are not there yet", $j.makes).padding(.bottom, 3)
                Spacer()
                if j.isLooking { ProgressView().controlSize(.small) }
            }
            Note("\(Numbers.count(j.lines.count, "line")): \(wanted) will be added" + (bad > 0 ? ", \(bad) cannot be read" : "") + (j.lines.count - wanted - bad > 0 ? ", \(j.lines.count - wanted - bad) left out" : "") + ".")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(j.lines) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Toggle("Add \(l.pupil.first) \(l.pupil.last)", isOn: Binding { j.isWanted(l) } set: { _ in j.other.formSymmetricDifference([l.id]) }).labelsHidden().toggleStyle(.checkbox).disabled(!l.problems.isEmpty)
                            Text(verbatim: l.pupil.name(lastFirst: model.document.settings.lastFirst)).lineLimit(1).frame(width: 230, alignment: .leading)
                            Text(verbatim: l.klass).lineLimit(1).frame(width: 90, alignment: .leading)
                            Text(verbatim: l.pupil.born?.short ?? "").lineLimit(1).frame(width: 90, alignment: .leading)
                            Text(verbatim: (l.problems + l.hints).joined(separator: ". ")).font(.system(size: 12)).foregroundStyle(l.problems.isEmpty ? Tone.inkSecondary : Color(hex: 0xA84300)).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 13)).frame(minHeight: 25)
                    }
                }
                .padding(8)
            }
            .frame(height: 210).background(Tone.ink.opacity(0.04), in: .rect(cornerRadius: 8))
        }
    }
}
/// The remarks of one pupil after the other.
struct RemarksForm: View {
    let model: DeskModel, pupil: ID
    @State private var texts: [String]
    private let old: [String]
    init(model: DeskModel, pupil: ID) {
        (self.model, self.pupil) = (model, pupil)
        old = Remark.slots.indices.map { model.document.remark($0, pupil: pupil, term: model.term?.id ?? 0) }
        _texts = State(initialValue: old)
    }
    private var next: ID? {
        guard let b = model.book, let k = model.klass else { return nil }
        let all = b.roll(k.id).map(\.id)
        return all.firstIndex(of: pupil).flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
    }
    var body: some View {
        let d = model.document, name = d.pupils[id: pupil].map(d.name) ?? "?", isClosed = model.term?.isClosed == true
        Form(model: model, title: "Remarks for \(name)", button: "Save", width: 540, loss: { texts == old ? nil : "The remarks for \(name) are not saved" }, go: { try save(); return "Saved" }) {
            if isClosed { Note("\(model.term?.name ?? "The term") is closed: a change is asked for its reason.") }
            ForEach(Remark.slots.indices, id: \.self) { n in Labelled(Remark.slots[n]) { TextLine(Remark.slots[n], $texts[n], most: Limits.note, lines: 2...4) } }
            if let next, !isClosed {
                Button("Save and Go to the Next Pupil") {
                    do { if texts != old { try save() }; model.pupilID = next; model.sheet = .remarks(next) } catch { model.say(error.localizedDescription) }
                }
                .buttonStyle(PaperButton()).disabled(!model.unread.isEmpty).keyboardShortcut(.return, modifiers: .command)
            }
        }
    }
    private func save() throws {
        guard let t = model.term else { return }
        let new = texts, was = old, name = model.document.pupils[id: pupil].map(model.document.name) ?? "?"
        // In a closed term this puts the question for the reason in the place of the form
        if t.isClosed {
            guard new != was else { return }
            model.sheet = nil
        }
        try model.enter("Remarks", in: t, "Remarks for \(name)") { d in for n in new.indices where new[n] != was[n] { d.set(remark: new[n], slot: n, pupil: pupil, term: t.id) } }
    }
}
